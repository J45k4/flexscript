// Optional synchronous deblocking stage for the caller's HSA queue.
// The context owns two modules, staging and device memory. The decoder
// and its rotating picture and motion slots are borrowed for one call.
import "queue.flex";
import "../avc.flex";

fn vid_avc_gpu_close(g) {
    if g>0 {
        hsa_free(load64(g+40));hsa_free(load64(g+32));
        hsa_unload_module(load64(g+24));hsa_unload_module(load64(g+16));
        syscall(11,g,128,0,0,0,0);
    }
    return 0;
}
fn vid_avc_gpu_open(dir,b) {
    if !dir || b<=0 || !hsa_is_open || hsa_pending_sync {return 0;}
    let cols=load64(b+48);let rows=load64(b+56);
    if cols<1 || rows<1 || cols>1024 || rows>1024 || cols*rows>65536 {return 0;}
    let g=alloc(128);if g<=0 {return 0;}
    store64(g,cols);store64(g+8,rows);store64(g+48,100);
    store64(g+16,vid_gpu_module(dir,"avc_strength.hsaco"));
    if !load64(g+16) {return vid_avc_gpu_close(g);}
    store64(g+24,vid_gpu_module(dir,"avc_filter.hsaco"));
    if !load64(g+24) {return vid_avc_gpu_close(g);}
    // Mapped input holds 52 QPs x 4 strengths x 4 bytes, then 32 metadata,
    // 384 motion and 384 YUV bytes per block. Device memory holds three
    // images (two scratch, one result) and 32 eight-byte descriptors.
    let n=cols*rows;
    store64(g+32,hsa_alloc_host(832+n*800));
    if !load64(g+32) {return vid_avc_gpu_close(g);}
    store64(g+40,hsa_alloc_gpu(n*1408));
    if !load64(g+40) {return vid_avc_gpu_close(g);}
    return g;
}

// Each 20-bit field encodes alpha, beta, tc0 and the strong-filter flag.
// Zero means the segment is disabled. Share the CPU's normative tables.
fn avcg_table(g,alpha,beta) {
    if load64(g+48)==alpha && load64(g+56)==beta {return 0;}
    let p=load64(g+32);let qp=0;
    while qp<52 {
        let a=vid_min(qp+alpha,51);let b=vid_min(qp+beta,51);
        let bs=1;
        while bs<=4 {
            let v=0;
            if a>=16 && b>=16 {
                v=avc_db_alpha(a)|(avc_db_beta(b)<<8);
                if bs==4 {v=v|(1<<18);}
                else {v=v|(avc_db_tc(a,bs)<<13);}
            }
            bytes_store32(p,v);p=p+4;bs=bs+1;
        }
        qp=qp+1;
    }
    store64(g+48,alpha);store64(g+56,beta);
    return 1;
}

// Queue barriers order the strength pass, seven sample passes and the
// copy back to mapped memory. See avc_filter.flex for strip dependencies.
fn avcg_run(g,cols,rows,first,end,cut,staging,result,readback) {
    return avcg_run_queue(g,cols,rows,first,end,cut,staging,result,readback,0);
}
// The recording worker's private queue leaves the final batch in flight
// until vq_wait. The decoder always uses the synchronous default queue.
fn avcg_run_queue(g,cols,rows,first,end,cut,staging,result,readback,queue) {
    let n=cols*rows;let a=load64(g+40);
    let b=a+n*768;let params=b+n*384;
    if result {b=result;}
    let w=g+64;
    store64(w,first);store64(w+8,end);store64(w+16,cut);store64(w+24,a);
    store64(w+32,staging);store64(w+40,b);
    let limit=vid_min(hsa_kernarg_slots,hsa_queue_size);
    if limit<1 {return 0;}
    if vq_dispatch(queue,load64(g+16),cols,rows,32,0,load64(g+32),params,n*32,w,limit==1) {return 0;}
    store64(w+8,b);
    let pass=0;
    while pass<7 {
        if pass==4 {a=a+n*384;} // restart from the unfiltered image
        store64(w+16,pass);
        let sync=(pass+2)%limit==0 || (!readback && pass==6);
        if queue && !readback && pass==6 {sync=2;}
        if vq_dispatch(queue,load64(g+24),cols,rows,32,0,params,a,n*32,w,sync) {return 0;}
        pass=pass+1;
    }
    if !readback {return 1;}
    store64(w+16,7);
    let words=n*48;
    return !vq_dispatch(queue,load64(g+24),(words+255)>>8,1,256,0,b,staging,words,w,1);
}

// Copy complete coded rows, including the preceding row only when this
// slice can change it. Cropping belongs to presentation, after filtering.
fn avcg_planes(frame,total,origin,n,p,download) {
    if n==total {
        if download {bytes_copy(frame,p,n*384);}
        else {bytes_copy(p,frame,n*384);}
        return 0;
    }
    let y=frame+origin*256;let u=frame+total*256+origin*64;let v=u+total*64;
    if download {
        bytes_copy(y,p,n*256);bytes_copy(u,p+n*256,n*64);bytes_copy(v,p+n*320,n*64);
    }else {
        bytes_copy(p,y,n*256);bytes_copy(p+n*256,u,n*64);bytes_copy(p+n*320,v,n*64);
    }
    return 0;
}
fn vid_avc_gpu_filter(g,b,first,end) {
    return vid_avc_gpu_filter_to(g,b,first,end,0,1);
}
// With a mapped single-slice input the result can be written straight
// into the next reference's VRAM. A partial slice uses the row scratch.
fn vid_avc_gpu_filter_to(g,b,first,end,result,readback) {
    if g<=0 || b<=0 || !hsa_is_open || hsa_pending_sync {return 0;}
    let cols=load64(g);let rows=load64(g+8);let total=cols*rows;
    if cols!=load64(b+48) || rows!=load64(b+56) || first<0 || first>=end || end>total {return 0;}
    let idc=load64(b+232);if idc==1 {return 1;}
    if idc!=0 && idc!=2 {return 0;}
    let top=first/cols;if !idc && top {top=top-1;}
    let origin=top*cols;let height=(end+cols-1)/cols-top;let n=height*cols;
    let cut=0;if idc==2 {cut=first-origin;}
    let host=load64(g+32);let frame=load64(b+176);
    if frame<=0 || load64(b+192)<=0 || load64(b+200)<=0 {return 0;}
    avcg_table(g,load64(b+240),load64(b+248));
    bytes_copy(host+832,load64(b+192)+origin*32,n*32);
    bytes_copy(host+832+n*32,load64(b+200)+origin*384,n*384);
    let p=host+832+n*416;
    if result {
        if first || end!=total {return 0;}
        p=frame;
    }else {avcg_planes(frame,total,origin,n,p,0);}
    if !avcg_run(g,cols,height,first-origin,end-origin,cut,p,result,readback) {return 0;}
    if !result {avcg_planes(frame,total,origin,n,p,1);}
    return 1;
}
