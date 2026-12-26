// Native Constrained Baseline encoding on a borrowed gfx1201 HSA queue.
// The caller owns the ordinary video_h264_open (or video_mp4_open) handle.
// These calls return its borrowed packet. Muxing remains the caller's job.
import "avc_encode.flex";
import "rdna/avc.flex";

// 0 encoder, 8/16 MB grid, 24 visible pixels, 32/40 mapped/VRAM bases,
// 48 coefficients, 56 padded input, 64 unfiltered, 72 filtered reference,
// 80 mapped records, 88 pending launches, 96 cached frame index, 104 metadata,
// 112..136 encoder modules, 144 launch words, 208 decoder filter context,
// 336 optional private queue for a recording worker, 344 GPU-only session.
fn video_rdna_encoder_close(g) {
    if g>0 {
        vq_close(load64(g+336));
        hsa_unload_module(load64(g+232));hsa_unload_module(load64(g+224));
        hsa_unload_module(load64(g+136));hsa_unload_module(load64(g+128));
        hsa_unload_module(load64(g+120));hsa_unload_module(load64(g+112));
        hsa_free(load64(g+40));hsa_free(load64(g+32));
        syscall(11,g,352,0,0,0,0);
    }
    return 0;
}
fn vge_quantizers(p,qp) {
    let i=0;
    while i<2 {
        avce_quant_table(p,qp);
        store64(p+56,avc_res_scale(qp,0));store64(p+64,avc_res_scale(qp,1));
        store64(p+72,avc_res_scale(qp,2));p=p+80;qp=avc_chroma_qp(qp);i=i+1;
    }
    return 0;
}
fn video_rdna_encoder_open(dir,e) {
    return vge_open(dir,e,0);
}
// Only the export adapter owns the complete encoder lifetime. It routes
// every input through this device, so the reference can stay in VRAM.
fn vge_open(dir,e,exclusive) {
    if !dir || !load8(dir) || e<=0 || load64(e+112) || !hsa_is_open || hsa_pending_sync ||
       bytes_common_prefix(hsa_device_name(),"gfx1201",8)!=8 {return 0;}
    let b=load64(e+8);let cols=load64(b+48);let rows=load64(b+56);let n=cols*rows;
    if cols<1 || rows<1 || cols>1024 || rows>1024 || n>65536 ||
       load64(b+4048)!=66 || load64(b+3712)!=1 {return 0;}
    let g=alloc(352);if g<=0 {return 0;}
    store64(g+344,exclusive);
    store64(g,e);store64(g+8,cols);store64(g+16,rows);
    store64(g+24,load64(b+32)*load64(b+40));
    let f=g+208;store64(f,cols);store64(f+8,rows);store64(f+48,100);
    store64(g+112,vid_gpu_module(dir,"encode_input.hsaco"));
    if !load64(g+112) {return video_rdna_encoder_close(g);}
    store64(g+120,vid_gpu_module(dir,"encode_motion.hsaco"));
    if !load64(g+120) {return video_rdna_encoder_close(g);}
    store64(g+128,vid_gpu_module(dir,"encode_transform.hsaco"));
    if !load64(g+128) {return video_rdna_encoder_close(g);}
    store64(g+136,vid_gpu_module(dir,"encode_pack.hsaco"));
    if !load64(g+136) {return video_rdna_encoder_close(g);}
    store64(f+16,vid_gpu_module(dir,"avc_strength.hsaco"));
    if !load64(f+16) {return video_rdna_encoder_close(g);}
    store64(f+24,vid_gpu_module(dir,"avc_filter.hsaco"));
    if !load64(f+24) {return video_rdna_encoder_close(g);}

    // One contiguous allocation per memory domain. Stage the read-only
    // VLC, all 52 quantizers and deblocking tables in the mapped input
    // area. Rate control can then select a QP without a driver copy.
    let strength=4096+52*160;let tables=strength+832;
    let bytes=n*776;if bytes<tables {bytes=tables;}
    let host=hsa_alloc_host(bytes);if !host {return video_rdna_encoder_close(g);}
    store64(g+32,host);store64(g+80,host+n*384);
    let gpu=hsa_alloc_gpu(tables+n*3424);if !gpu {return video_rdna_encoder_close(g);}
    store64(g+40,gpu);store64(g+104,gpu+tables);
    bytes_copy(host,e+512,4096);let qp=0;
    while qp<52 {vge_quantizers(host+4096+qp*160,qp);qp=qp+1;}
    store64(f+32,host+strength);avcg_table(f,0,0);
    if hsa_call("hsa_memory_copy",gpu,host,tables,0,0,0) {return video_rdna_encoder_close(g);}
    store64(f+32,gpu+strength);
    let coeff=gpu+tables+n*416;let src=coeff+n*832;let dst=src+n*384;
    let scratch=dst+n*384;store64(f+40,scratch);
    store64(g+48,coeff);store64(g+56,src);store64(g+64,dst);store64(g+72,scratch+n*768);
    return g;
}

// The standard HSA dispatch has a queue barrier and copies all launch
// arguments. Drain before reusing a slot, including on long IDR diagonals.
fn vge_submit(g,module,x,y,threads,lds,src,dst,last) {
    let queue=load64(g+336);let sync=0;
    // The private queue tracks slots itself. Keep packing and filtering
    // in the same batch, with one doorbell and one wait per P picture.
    if !queue {
        let n=load64(g+88)+1;
        sync=last || n>=hsa_kernarg_slots || n>=hsa_queue_size;
        if sync {n=0;}
        store64(g+88,n);
    }
    return !vq_dispatch(queue,load64(g+module),x,y,threads,lds,
                        src,dst,x*y*threads,g+144,sync);
}
fn vge_reference(g,b,index,n) {
    if index==load64(g+96) {return 1;}
    if load64(g+344) {return 0;}
    // A CPU picture (or another GPU encoder) advanced this encoder.
    let slot=load64(b+3736);if !slot {return 0;}
    let mapped=load64(g+32);bytes_copy(mapped,load64(slot),n*384);
    return !vq_copy(load64(g+336),load64(g+72),mapped,n*384);
}
fn vge_transform(g,cols,rows,key,qp) {
    let w=g+144;
    store64(w,cols);store64(w+8,rows);store64(w+16,load64(g+72));
    store64(w+24,load64(g+48));store64(w+32,load64(g+104));
    store64(w+40,load64(g+40)+4096+qp*160);store64(w+48,-1);
    let src=load64(g+56);let dst=load64(g+64);
    if !key {
        store64(w+56,load64(g+248));
        return vge_submit(g,128,cols,rows,96,4416,src,dst,0);
    }
    // The top and left of every Intra16 block are in the preceding
    // diagonal. Each barrier publishes their exact reconstructed values.
    let diag=0;
    while diag<cols+rows-1 {
        let start=0;if diag>=cols {start=diag-cols+1;}
        let width=vid_min(diag+1,rows)-start;
        store64(w+48,diag);store64(w+56,start);
        if !vge_submit(g,128,width,1,96,4416,src,dst,0) {return 0;}
        diag=diag+1;
    }
    return 1;
}
fn vge_pack(g,cols,rows,key) {
    let w=g+144;let c=load64(g+48);let out=load64(g+80);
    let meta=load64(g+104);
    store64(w,meta);store64(w+8,load64(g+40));store64(w+16,key);store64(w+24,0);
    if !vge_submit(g,136,cols,rows,32,8192,c,out,0) {return 0;}
    // PCM changes the neighbouring nC values and motion predictor, but
    // affects no other blocks. Repair just those fragments before filtering.
    store64(w+16,2);store64(w+24,load64(g+64));store64(w+32,meta);
    let pixels=load64(g+56);if key {pixels=load64(g+64);}
    store64(w+40,pixels);
    if !vge_submit(g,112,cols,rows,64,0,c,out,0) {return 0;}
    store64(w+16,key);store64(w+24,1);
    return vge_submit(g,136,cols,rows,32,8192,c,out,1);
}

fn vge_run(g,e,b,input,rgba,key,index) {
    let cols=load64(g+8);let rows=load64(g+16);let n=cols*rows;
    let host=load64(g+32);let w=g+144;let qp=load64(e+16);
    if !key && !vge_reference(g,b,index,n) {return 0;}
    if !rgba {bytes_copy(host,input,load64(g+24)*3/2);input=host;}
    let src=load64(g+56);let ref=load64(g+72);
    store64(w,load64(b+32));store64(w+8,load64(b+40));store64(w+16,rgba);
    if !vge_submit(g,112,cols,rows,64,0,input,src,0) {return 0;}
    if !key {
        // The two deblock scratch images are free until reconstruction.
        let half=load64(g+248);store64(w+16,3);
        if !vge_submit(g,112,cols,rows,256,2688,ref,half,0) {return 0;}
        store64(w,ref);store64(w+8,avce_me_lambda(qp));store64(w+16,half);
        if !vge_submit(g,120,cols,rows,128,96,src,load64(g+48),0) {return 0;}
    }
    if !vge_transform(g,cols,rows,key,qp) || !vge_pack(g,cols,rows,key) {return 0;}
    // Reuse the decoder's ordered deblocker on the device-resident motion
    // and coefficient counts. Mirror the reference only when a caller
    // can interleave CPU and GPU encoding on the same packet encoder.
    if !avcg_run_queue(g+208,cols,rows,0,n,0,load64(g+64),ref,0,load64(g+336)) {return 0;}
    if load64(g+344) {return 1;}
    if vq_copy(load64(g+336),host,ref,n*384) {return 0;}
    bytes_copy(load64(b+176),host,n*384);return 1;
}

fn vge_assemble(w,records,count,key) {
    let p=records+8*count;let skipped=0;
    while count {
        let bits=load64(records);
        if !bits {skipped=skipped+1;}
        else {
            if !key {avce_ue(w,skipped);skipped=0;}
            if bits==65535 {
                avce_ue(w,30-5*key);avce_put(w,0,(-load64(w+8))&7);
                let pos=load64(w+8);
                if pos+3072>load64(w+16) {return 0;}
                bytes_copy(load64(w)+(pos>>3),p,384);store64(w+8,pos+3072);
            }else {
                if bits<0 || bits>3072 {return 0;}
                let at=p;
                if bits>=32 {
                    // The pending bit count is unchanged by a whole word.
                    // Fold in the previous byte and write four bytes at once.
                    let pos=load64(w+8);if pos+bits>load64(w+16) {return 0;}
                    let dst=load64(w)+(pos>>3);let shift=pos&7;let tail=load64(w+24);
                    while bits>=32 {
                        let v=bytes_load32(at);let s=((tail<<32)|v)>>shift;
                        let x=((s&0x00ff00ff)<<8)|((s>>8)&0x00ff00ff);
                        bytes_store32(dst,(x<<16)|(x>>16));
                        tail=v;at=at+4;dst=dst+4;bits=bits-32;
                    }
                    store64(w+24,tail);store64(w+8,pos+8*(at-p));
                }
                if bits {avce_put(w,bytes_load32(at)>>(32-bits),bits);}
            }
        }
        count=count-1;records=records+8;p=p+384;
    }
    if skipped {avce_ue(w,skipped);}
    return avce_stop(w);
}

// A word with no zero bytes cannot contain or begin an escape. Use the
// byte rule at either side of such a run and for the final partial word.
fn vge_nal(dst,header,src,n) {
    store8(dst,header);let p=dst+1;let end=src+n;let zeros=0;
    while src<end {
        let safe=0;
        if !zeros && end-src>=8 {
            let x=load64(src);let high=0x8080808080808080;
            safe=!((x-0x0101010101010101)&(x^high)&high);
            if safe {store64(p,x);p=p+8;src=src+8;}
        }
        if !safe {
            let v=load8(src);src=src+1;
            if zeros==2 && v<4 {store8(p,3);p=p+1;zeros=0;}
            store8(p,v);p=p+1;
            if v {zeros=0;}else {zeros=zeros+1;}
        }
    }
    return p-dst;
}

fn vge_begin(g,input,rgba) {
    if g<=0 || input<=0 || !hsa_is_open || (!load64(g+336) && hsa_pending_sync) ||
       hsa_kernarg_slots<1 || hsa_queue_size<1 {return 0;}
    let e=load64(g);if load64(e+112) {return 0;}
    store64(e+40,0);store64(e+112,1);
    let b=load64(e+8);let index=load64(e+32);let interval=load64(e+24);
    return vge_run(g,e,b,input,rgba,!(index%interval),index);
}
// Always join a submitted picture, even on a concurrent audio failure.
fn vge_finish(g,ok) {
    if vq_wait(load64(g+336)) || !ok {return 0;}
    let e=load64(g);let b=load64(e+8);let index=load64(e+32);let interval=load64(e+24);
    let num=index%interval;let key=!num;let nal=65+36*key;
    let w=avce_start(e+512,load64(e+64),load64(e+72));
    if !avce_slice_header(w,num,index/interval,load64(e+16)) {return 0;}
    let bytes=vge_assemble(w,load64(g+80),load64(g+8)*load64(g+16),key);
    if !bytes {return 0;}
    let packet=load64(e+80);let n=vge_nal(packet+4,nal,load64(e+64),bytes);
    vid_put32(packet,n);
    if !load64(g+344) {avc_finish_picture(b,nal);}
    store64(g+96,index+1);store64(e+32,index+1);store64(e+40,n+4);
    store64(e+48,key);store64(e+112,0);
    return packet;
}
fn vge_frame(g,input,rgba) {
    if !vge_begin(g,input,rgba) {return 0;}
    return vge_finish(g,1);
}
// Tightly packed, top-down Y, Cb, Cr bytes (4:2:0, limited BT.709).
fn video_rdna_encoder_yuv(g,yuv) {return vge_frame(g,yuv,0);}
// GPU-readable RGBA8 display surface, row pitch = 4*width bytes.
fn video_rdna_encoder_surface(g,texture,bytes) {
    if g<=0 || (texture&3) || bytes<4*load64(g+24) {return 0;}
    return vge_frame(g,texture,1);
}
