import "module.flex";
import "../avc.flex";

// First five words are shared with avc_predict_batch. The remaining fields
// own the kernel, mapped and device arguments, reference storage, picture
// size, macroblock dimensions, reference capacity, eight launch words and
// one cache tag per DPB slot. Serials are unique across seeks and readers
// sharing the serialized HSA queue, even when their addresses are reused.
// 304 transform module, 312 device scale table, 320..431 inter lists.
global vid_avc_motion_serial=0;
fn vid_avc_motion_close(g) {
    if g>0 {
        hsa_free(load64(g+8));hsa_unload_module(load64(g+304));
        hsa_free(load64(g+16));hsa_unload_module(load64(g+40));
        hsa_free(load64(g+48));hsa_free(load64(g+56));hsa_free(load64(g+64));
        syscall(11,g,432,0,0,0,0);
    }
    return 0;
}
// Fold the scaling lists and QP shifts into four tables per QP. Reuse
// motion staging for the upload. The device copy follows the largest
// possible batch of motion metadata, outside the range copied per batch.
fn vid_avc_motion_scales(g,b) {
    let p=load64(g+48);let qp=0;
    while qp<52 {
        let factors=avc_res_factors(qp);let shift=qp/6;let i=0;
        while i<48 {
            store64(p+8*i,avc_tx_scale4(factors,shift,b+15920,i));i=i+1;
        }
        factors=av8_factors(qp);i=0;
        while i<64 {
            store64(p+384+8*i,av8_scale(factors,shift,b+16032,i));i=i+1;
        }
        p=p+896;qp=qp+1;
    }
    if hsa_call("hsa_memory_copy",load64(g+312),load64(g+48),52*896,0,0,0) {return 0;}
    bytes_copy(g+320,b+15920,48);bytes_copy(g+368,b+16032,64);
    return 1;
}
fn vid_avc_motion_open(dir,b) {
    if !dir || b<=0 || !hsa_is_open || hsa_pending_sync {return 0;}
    let cols=load64(b+48);let rows=load64(b+56);let n=cols*rows;
    let refs=load64(b+3712);
    if cols<1 || cols>1024 || rows<1 || rows>1024 || n>65536 || refs<1 || refs>16 {return 0;}
    let g=alloc(432);if g<=0 {return 0;}
    let cap=vid_min(n,4096);let bytes=n*384;
    store64(g,native_callback(vid_avc_motion_run));store64(g+24,cap);
    store64(g+40,vid_gpu_module(dir,"avc_mc.hsaco"));
    if !load64(g+40) || !load64(g) {return vid_avc_motion_close(g);}
    store64(g+304,vid_gpu_module(dir,"avc_transform.hsaco"));
    if !load64(g+304) {return vid_avc_motion_close(g);}
    // Commands are bounded even for 16-megapixel pictures. Only blocks
    // with an intra predictor or coded residuals occupy command records.
    store64(g+8,hsa_alloc_host(3464*cap));
    store64(g+16,hsa_alloc_host(bytes+16*cap));
    let tables=5120+cap*416;let staging=tables;
    if staging<52*896 {staging=52*896;}
    store64(g+48,hsa_alloc_host(staging));
    store64(g+56,hsa_alloc_gpu(tables+52*896));
    store64(g+64,hsa_alloc_gpu(bytes*(refs+1)));
    if load64(g+8)<=0 || !load64(g+16) || !load64(g+48) || !load64(g+56) || !load64(g+64) {
        return vid_avc_motion_close(g);
    }
    store64(g+72,bytes);store64(g+80,cols);store64(g+88,rows);store64(g+96,refs);
    store64(g+312,load64(g+56)+tables);
    if !vid_avc_motion_scales(g,b) {return vid_avc_motion_close(g);}
    return g;
}

fn vid_avc_motion_mark(g,b,slot) {
    let tag=avc_copy_tag(b,slot);
    if !load64(tag) {
        vid_avc_motion_serial=vid_avc_motion_serial+1;
        store64(tag,vid_avc_motion_serial);
    }
    store64(g+168+slot*8,load64(tag));return 1;
}
// Ref indices are local to each slice and can alias one DPB picture.
// Upload each distinct source once, even when it occurs in both lists.
fn vid_avc_motion_refs(g,b,table) {
    let list=0;let bytes=load64(g+72);
    let n=load64(b+3728);let m=load64(b+3912);
    if n<1 || n>32 || m<0 || m>32 {return 0;}
    while list<2 {
        let i=0;let count=n;if list {count=m;}
        while i<count {
            let ref=b+6144+list*1024+i*32;let slot=load64(ref+16)-1;
            if slot<0 || slot>load64(g+96) || !load64(ref) {return 0;}
            let ptr=load64(g+64)+slot*bytes;
            let tag=avc_copy_tag(b,slot);let cache=g+168+slot*8;
            if !load64(tag) || load64(tag)!=load64(cache) {
                store64(cache,0);
                if hsa_call("hsa_memory_copy",ptr,load64(ref),bytes,0,0,0) {return 0;}
                vid_avc_motion_mark(g,b,slot);
            }
            let p=table+2048*list+64*i;store64(p,ptr);
            if load64(b+4008)==1 {bytes_copy(p+8,avc_weight_record(b,list,i),48);}
            if load64(b+4008)==2 && !list {
                let j=0;
                while j<m {
                    let k=avc_mc_implicit(b,load64(ref+24),load64(b+7168+32*j+24));
                    store8(table+4096+32*i+j,k+64);j=j+1;
                }
            }
            i=i+1;
        }
        list=list+1;
    }
    return 1;
}
fn vid_avc_motion_run(g,b,first,end,e,f) {
    if g<=0 || b<=0 || !hsa_is_open || hsa_pending_sync {return 0;}
    let cols=load64(g+80);let rows=load64(g+88);let n=end-first;
    if first<0 || n<1 || n>load64(g+24) || end>cols*rows ||
       cols!=load64(b+48) || rows!=load64(b+56) || load64(g+16)!=load64(b+176) {return 0;}
    // Strictly increasing indices give each transform group exclusive
    // ownership of its samples. Bound the metadata and scale lookups.
    let commands=load64(g+32);if commands<0 || commands>n {return 0;}
    let prev=first-1;let i=0;
    while i<commands {
        let mb=load64(load64(g+8)+3464*i)&65535;
        if mb<=prev || mb>=end {return 0;}
        let m=load64(b+192)+32*mb;
        if load8(m)>51 || load8(m+1)>51 || (load8(m+31)>>2)>51 {return 0;}
        prev=mb;i=i+1;
    }
    let table=load64(g+48);let gpu=load64(g+56);let dst=load64(g+16);
    if first==load64(b+4056) {
        if bytes_common_prefix(g+320,b+15920,48)!=48 || bytes_common_prefix(g+368,b+16032,64)!=64 {
            if !vid_avc_motion_scales(g,b) {return 0;}
        }
        if !vid_avc_motion_refs(g,b,table) {return 0;}
    }
    bytes_copy(table+5120,load64(b+200)+first*384,n*384);
    bytes_copy(table+5120+n*384,load64(b+192)+first*32,n*32);
    if hsa_call("hsa_memory_copy",gpu,table,5120+n*416,0,0,0) {return 0;}
    let args=g+104;let y=first/cols;let height=(end+cols-1)/cols-y;
    store64(args,cols*16);store64(args+8,rows*16);store64(args+16,first);
    store64(args+24,n);store64(args+32,load64(b+3728)|(load64(b+3912)<<8));
    store64(args+40,y);store64(args+48,load64(b+4008));
    store64(args+56,load64(b+4016)|(load64(b+4024)<<8));
    // Guards are per 4x4 cell. Only its first Y lane writes a failure.
    let errors=dst+load64(g+72);bytes_fill(errors,0,n*16);
    // The second packet's queue barrier orders prediction before addition.
    // Use one fence for the pair unless there is only one available slot.
    let sync=!commands || hsa_kernarg_slots<2 || hsa_queue_size<2;
    if hsa_dispatch_3d(load64(g+40),cols,height,1,384,1,1,0,gpu,dst,
                      cols*height*384,args,sync) {return 0;}
    if commands {
        store64(args+32,gpu+5120+n*384);store64(args+40,load64(g+312));
        store64(args+48,(4294967296+cols-1)/cols);
        if hsa_dispatch_3d(load64(g+304),commands,1,1,96,1,1,3072,
                           load64(g+8),dst,commands*96,args,1) {return 0;}
    }
    i=0;
    while i<n*16 {
        if load64(errors+i) || load64(errors+i+8) {return 0;}i=i+16;
    }
    return 1;
}
