// In-loop HEVC acceleration. The caller owns HSA. A filter context owns
// two programs, mapped host staging, a device copy and eight launch words.
// No decoder pointers survive a call, so seeks can replace the whole DPB.
import "module.flex";
import "../hevc.flex";

fn vid_hevc_gpu_close(g) {
    if g>0 {
        hsa_unload_module(load64(g));hsa_unload_module(load64(g+8));
        hsa_free(load64(g+16));hsa_free(load64(g+24));
        syscall(11,g,128,0,0,0,0);
    }
    return 0;
}
fn vid_hevc_gpu_open(dir,b) {
    if !hsa_is_open || hsa_pending_sync || !dir || b<=0 {return 0;}
    let w=hevc_width(b);let h=hevc_height(b);let depth=hevc_depth(b);
    let log=hevc_ctb_log(b);
    if w<8 || h<8 || w>16384 || h>16384 || w*h>16777216 || ((w|h)&7)
        || (depth!=8 && depth!=10) || log<4 || log>6 {return 0;}
    let g=alloc(128);if g<=0 {return 0;}
    store64(g,vid_gpu_module(dir,"hevc_deblock.hsaco"));
    if !load64(g) {return vid_hevc_gpu_close(g);}
    store64(g+8,vid_gpu_module(dir,"hevc_sao.hsaco"));
    if !load64(g+8) {return vid_hevc_gpu_close(g);}
    let size=1<<log;let cols=(w+size-1)>>log;let rows=(h+size-1)>>log;
    let n=w*h;let sao=256*cols*rows;
    // On gfx1201 one combined transfer wins for small pictures. For HD
    // and larger, copy directly from the DPB and pin only the result and
    // the 512-byte threshold table, avoiding a second CPU read and write.
    let bytes=4*n+n/2+sao;let staged=n<=262144;
    let host=3*n;if staged {host=bytes;}
    store64(g+16,hsa_alloc_host(512+host));
    if !load64(g+16) {return vid_hevc_gpu_close(g);}
    store64(g+24,hsa_alloc_gpu(bytes));
    if !load64(g+24) {return vid_hevc_gpu_close(g);}
    store64(g+32,sao);
    store64(g+40,staged);
    let a=g+64;
    store64(a,w);store64(a+8,h);store64(a+16,depth);
    store64(a+40,log);store64(a+48,cols);
    return g;
}

// Each QpY+12 row holds beta (16 bits), tC for strengths 1 and 2, then
// the two chroma thresholds. The signed slice offsets may change per frame.
fn vid_hevc_gpu_thresholds(g,b,table) {
    let shift=hevc_depth(b)-8;let min=0-6*shift;
    let tc=hevc_tc(b);let beta=hevc_beta(b);
    let key=16+tc+((16+beta)<<8)+((16+hevc_pps_offset(b,1))<<16)+((16+hevc_pps_offset(b,2))<<24);
    if key==load64(g+48) {return 0;}
    store64(g+48,key);
    let qp= -12;
    while qp<=51 {
        let cb=hevc_chroma_qp(hevc_clip(qp+hevc_pps_offset(b,1),min,57));
        let cr=hevc_chroma_qp(hevc_clip(qp+hevc_pps_offset(b,2),min,57));
        let row=hevc_db_beta(qp+beta)|(hevc_db_tc(qp+tc)<<16)|(hevc_db_tc(qp+2+tc)<<24)
            |(hevc_db_tc(cb+2+tc)<<32)|(hevc_db_tc(cr+2+tc)<<40);
        store64(table+8*(qp+12),row<<shift);qp=qp+1;
    }
    return 0;
}
fn vid_hevc_gpu_upload(g,b,slot,pic,sao) {
    let meta=load64(b+504);let map=load64(b+528)/2;
    let records=0;if sao {records=load64(g+32);}
    let gpu=load64(g+24);
    if load64(g+40) {
        let stage=load64(g+16)+512;
        bytes_copy(stage,slot,pic);bytes_copy(stage+pic,meta,map);
        if records {bytes_copy(stage+pic+map,load64(b+512),records);}
        return !hsa_call("hsa_memory_copy",gpu,stage,pic+map+records,0,0,0);
    }
    if hsa_call("hsa_memory_copy",gpu,slot,pic,0,0,0) {return 0;}
    // hevc_open places SAO immediately after the 4x4 map.
    if records && load64(b+512)!=meta+map {
        if hsa_call("hsa_memory_copy",gpu+pic+map,load64(b+512),records,0,0,0) {return 0;}
        records=0;
    }
    return !hsa_call("hsa_memory_copy",gpu+pic,meta,map+records,0,0,0);
}
fn vid_hevc_gpu_pass(mod,cols,rows,src,dst,args,last) {
    let gx=(cols+63)>>6;
    let sync=last || hsa_kernarg_slots<3 || hsa_queue_size<3;
    return !hsa_dispatch_3d(mod,gx,rows,1,64,1,1,0,src,dst,gx*64*rows,args,sync);
}
fn vid_hevc_gpu_filter(g,b) {
    return vid_hevc_gpu_filter_to(g,b,0,0,1);
}
// In the combined path the motion kernel has already reconstructed the
// inter picture in planes. The final pass can also populate a VRAM slot.
fn vid_hevc_gpu_filter_to(g,b,resident,result,readback) {
    if g<=0 || b<=0 || !hsa_is_open || hsa_pending_sync || hevc_error(b) || !load64(b+496) {return 0;}
    let a=g+64;let w=load64(a);let h=load64(a+8);let n=w*h;
    if w!=hevc_width(b) || h!=hevc_height(b) || n!=load64(b+528) || load64(a+16)!=hevc_depth(b)
        || load64(a+40)!=hevc_ctb_log(b) {return 0;}
    let db=hevc_deblock(b);let sao=hevc_sao_luma(b)|(hevc_sao_chroma(b)<<1);
    if !result && (!readback || resident) {return 0;}
    if !db && !sao && !result {return 1;}
    let slot=load64(load64(b+496));
    let host=load64(g+16);let planes=load64(g+24);
    // The slot already holds Y/Cb/Cr followed by motion records. Intra
    // or SAO-only pictures have no need to transfer the motion records.
    let pic=3*n;if resident || (db && hevc_slice_type(b)!=2) {pic=4*n;}
    if db {vid_hevc_gpu_thresholds(g,b,host);}
    if !resident && !vid_hevc_gpu_upload(g,b,slot,pic,sao) {return 0;}
    store64(a+24,planes+pic);store64(a+32,planes+pic+n/2);
    // The shared queue orders both edge directions and the SAO snapshot.
    // Publish and wait for the whole batch with a single completion signal.
    if db {
        store64(a+56,0);
        if !vid_hevc_gpu_pass(load64(g),w/8,h/4,host,planes,a,0) {return 0;}
        store64(a+56,1);
        if !vid_hevc_gpu_pass(load64(g),w/4,h/8,host,planes,a,!sao && !result) {return 0;}
    }
    if sao || result {
        store64(a+56,result|sao);
        let dst=host+512;if !readback {dst=0;}
        if !vid_hevc_gpu_pass(load64(g+8),w/2,h+h/2,planes,dst,a,1) {return 0;}
    }else if hsa_call("hsa_memory_copy",host+512,planes,3*n,0,0,0) {return 0;}
    // Commit nothing on failure. Motion and other DPB slots stay untouched.
    if readback {bytes_copy(slot,host+512,3*n);}
    return 1;
}
