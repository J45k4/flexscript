// Exercise all quarter-luma and eighth-chroma phases, mixed directions,
// slice-local indices, explicit weights, implicit B weights and borders.
// Then add sparse residuals and compare the entire coded YUV surface.
import "../../scripts/lib/host.flex";
import "../../libs/video/rdna/avc_motion.flex";

fn am_references(b,bytes) {
    let i=1;
    while i<=2 {
        let slot=avc_slot(b,i);let dst=load64(slot);let j=0;
        while j<bytes {
            store8(dst+j,(j*73+j/5+j*j/311+i*41)&255);j=j+1;
        }
        store64(slot+24,i*8-12);i=i+1;
    }
    // Two entries in each list alias the same DPB picture with different
    // weights. Reversing the other list also tests equal-POC pairs.
    i=0;
    while i<6 {
        let l=i/3;let ref=i%3;
        bytes_copy(b+6144+l*1024+ref*32,avc_slot(b,1+((ref+l)&1)),32);
        i=i+1;
    }
    store64(b+3728,3);store64(b+3912,3);return 1;
}
fn am_weights(b,t) {
    store64(b+4008,t%3);store64(b+4016,t&7);store64(b+4024,7-(t&7));
    store64(b+3904,t%21-10);
    let list=0;
    while list<2 {
        let i=0;
        while i<3 {
            let p=avc_weight_record(b,list,i);let c=0;
            while c<3 {
                let v=t*23+list*61+i*89+c*17;
                store64(p+c*16,(v&255)-128);store64(p+c*16+8,((v*43)&255)-128);
                c=c+1;
            }
            i=i+1;
        }
        list=list+1;
    }
    return 0;
}
fn am_cells(b,t,n) {
    let i=0;
    while i<n*16 {
        let p=load64(b+200)+24*i;
        let x=(i&7)-8*((t+i/64)&1);let y=((i>>3)&7)-8*((t>>1)&1);
        if (i+t)%19==0 {x= -32768+(i&7);y=32767-(i&7);}
        if (i+t)%23==0 {y= -32768+(i&7);x=32767-(i&7);}
        let dir=(i+t)%4;
        let a=0;let d=0;
        if dir!=1 {a=avc_mv_xy(x,y)|avc_mv_info(b,0,(i+t)%3);}
        if dir!=0 {d=avc_mv_xy(y,x)|avc_mv_info(b,1,(i/7+t)%3);}
        store64(p,a|64);store64(p+12,d|64);
        if !(i&15) {store8(load64(b+192)+32*(i/16)+2,(i/16+t)%13==0);}
        i=i+1;
    }
    return 0;
}
// Include small signed levels, clipping, cancellation and products wider
// than 32 bits. A block can have only its DC term or be completely empty.
fn am_levels(p,n,seed) {
    let i=0;
    while i<n {
        let v=((seed*7+i*19+i*i*3)%11)-5;
        if !(seed&7) && (i&3)==1 {v=32767;}
        if !(seed&7) && (i&3)==3 {v= -32768;}
        if (seed&7)==1 && i {v=0;}
        store64(p+8*i,v);i=i+1;
    }
    return 0;
}
fn am_commands(g,b,t,cols,rows,first,end) {
    let n=cols*rows;let frame=load64(b+184);let count=0;let i=first;
    while i<end {
        let seed=t+17*i;let qp=seed%52;
        let m=load64(b+192)+32*i;let intra=load8(m+2);
        let wide=!intra && ((i+t/52)&1);let cbp=(seed&15)+16*((seed/5)%3);
        if intra {cbp=47;}else if !(seed%5) {cbp=0;}
        bytes_fill(m,0,32);store8(m,qp);store8(m+1,avc_chroma_qp(qp+6));
        store8(m+2,intra);store8(m+3,wide);store8(m+28,cbp);
        store8(m+30,4*intra);store8(m+31,avc_chroma_qp(qp-5)<<2);
        if cbp {
            let cmd=load64(g+8)+3464*count;let c=bytes_fill(cmd+8,0,3456);
            let flags=0;
            if intra {flags=(2<<4)|((i%cols)!=0 && i>first)|((i-cols>=first)<<1);}
            store64(cmd,i|(flags<<16));
            let k=0;
            while k<16 {
                if cbp&(1<<(k>>2)) {
                    if wide {am_levels(c+k*128,64,seed+k);}
                    else if (seed+k)%3 {
                        am_levels(c+k*128,16,seed+k);store8(m+4+k,1);
                    }
                }
                k=k+1+3*wide;
            }
            if cbp&32 {
                while k<24 {
                    am_levels(c+k*128,16,seed+k);store64(c+k*128,0);k=k+1;
                }
            }
            if cbp&48 {
                am_levels(c+25*128,4,seed+7);am_levels(c+26*128,4,seed+11);
            }
            let col=i%cols;let row=i/cols;
            let y=frame+row*cols*256+col*16;let u=frame+n*256+row*cols*64+col*8;
            bytes_copy(b+256,c,3456);
            h_assert(avc_reconstruct_mb(b,y,u,u+n*64,cols*16,m,0,b+256,flags),"AVC CPU residual");
            count=count+1;
        }
        i=i+1;
    }
    store64(g+32,count);return 1;
}
fn am_compare(g,b,t,cols,rows,first,end) {
    let n=cols*rows;let bytes=n*384;
    let expected=load64(b+184);let actual=load64(g+16);
    bytes_fill(expected,131,bytes);bytes_fill(actual,131,bytes);
    store64(b+4056,first);am_weights(b,t);am_cells(b,t,n);
    let i=first;
    while i<end {
        if !load8(load64(b+192)+32*i+2) {
            let col=i%cols;let row=i/cols;
            let y=expected+row*cols*256+col*16;
            let u=expected+n*256+row*cols*64+col*8;
            h_assert(avc_inter(b,col,row,cols,rows,y,u,u+n*64),"AVC CPU motion");
        }
        i=i+1;
    }
    // Split a slice mid-row. The next batch must reuse the same tables.
    i=first;
    while i<end {
        let stop=vid_min(end,i+7);
        if t<96 {
            h_assert(vid_avc_motion_run(g,b,i,stop,0,0) && !hsa_pending_sync,"AVC RDNA motion");
        }else {
            am_commands(g,b,t-96,cols,rows,i,stop);
            h_assert(avc_predict_batch(b,g,i,stop) && !hsa_pending_sync && !load64(g+32),
                     "AVC RDNA inter transform and intra replay");
        }
        i=stop;
    }
    i=bytes_common_prefix(expected,actual,bytes);
    if i!=bytes {
        h_print(2,h_cat3("pattern ",h_int(t),h_cat(" byte ",h_int(i))));
        h_print(2,h_cat(" CPU ",h_int(load8(expected+i))));
        h_die(h_cat(" RDNA ",h_int(load8(actual+i))));
    }
    return 0;
}
fn main(argc,argv) {
    h_assert(argc==2,"rdna_avc_motion VIDEO_KERNELS");
    if !hsa_open() {h_die(hsa_error());}
    let cols=5;let rows=4;let n=cols*rows;
    let b=alloc(16384);h_assert(b>0,"AVC state");
    store64(b+48,cols);store64(b+56,rows);store64(b+3712,2);
    bytes_fill(b+15872,16,224);
    h_assert(avc_picture_storage(b),"AVC storage");am_references(b,n*384);
    let g=vid_avc_motion_open(load64(argv+8),b);h_assert(g,"AVC motion context");
    store64(b+176,load64(g+16));let t=0;
    // Keep the 96 original prediction-only cases. The next 104 cover
    // every luma QP for both transform sizes, with and without scaling.
    while t<200 {
        if t==148 {
            // Same geometry, different inter scaling matrices.
            let k=0;while k<224 {store8(b+15872+k,1+(73*k+11)%255);k=k+1;}
        }
        let first=0;let end=n;
        if t&1 {first=t%11;end=first+1+(t*7)%(n-first);}
        am_compare(g,b,t,cols,rows,first,end);
        if t==47 {
            // Simulate replacing a reference with a different picture.
            let ptr=load64(avc_slot(b,2));bytes_fill(ptr,191,n*384);
            store64(avc_copy_tag(b,2),0);
        }
        t=t+1;
    }
    // The pair of launches must also work if they cannot share a fence.
    let slots=hsa_kernarg_slots;hsa_kernarg_slots=1;
    am_compare(g,b,167,cols,rows,0,n);hsa_kernarg_slots=slots;
    store64(b+4056,0);store8(load64(b+192)+2,0);
    store64(g+32,2);
    h_assert(!vid_avc_motion_run(g,b,0,1,0,0),"reject oversized command count");
    store64(g+32,1);store64(load64(g+8),1);
    h_assert(!vid_avc_motion_run(g,b,0,1,0,0),"reject out-of-batch transform");
    store64(g+32,2);store64(load64(g+8)+3464,1);
    h_assert(!vid_avc_motion_run(g,b,0,2,0,0),"reject overlapping transforms");
    store64(g+32,1);store64(load64(g+8),0);store8(load64(b+192),52);
    h_assert(!vid_avc_motion_run(g,b,0,1,0,0),"reject bad transform QP");
    store8(load64(b+192),0);store8(load64(b+192)+31,52<<2);
    h_assert(!vid_avc_motion_run(g,b,0,1,0,0),"reject bad Cr transform QP");
    store8(load64(b+192)+31,0);
    store64(load64(b+200),4);
    h_assert(!vid_avc_motion_run(g,b,0,1,0,0) && !hsa_pending_sync,
             "reject bad reference index after queued transform");
    store64(g+32,0);
    store64(load64(b+200),0);store64(load64(b+200)+12,0);
    h_assert(!vid_avc_motion_run(g,b,0,1,0,0),"reject missing references");
    h_assert(!vid_avc_motion_run(g,b,0,n+1,0,0),"reject bad motion batch");
    vid_avc_motion_close(g);avc_close(b);
    h_print(1,"AVC fractional motion, weighted prediction and inter transforms passed\n");
    return hsa_close();
}
