// Synchronous HEVC motion compensation. The caller owns the HSA session.
// Each call can borrow a new decoder after a seek.
import "hevc.flex";
import "hevc_transform_host.flex";
import "hevc_rows.flex";

// HSA dispatches are serialized on the shared queue. Assign a unique tag
// when first copying a committed reference. Reusing the slot (even on the
// CPU) clears its decoder tag. POCs and slot addresses alone can both recur.
global vid_hevc_motion_serial=0;

fn vid_hevc_motion_close(g) {
    if g>0 {
        vid_hevc_rows_close(load64(g+56));
        vid_hevc_tx_close(load64(g+48));
        hsa_free(load64(g+24));hsa_free(load64(g+16));
        hsa_unload_module(load64(g+8));
        syscall(11,g,264,0,0,0,0);
    }
    return 0;
}
fn vid_hevc_motion_open(dir,b) {return vid_hevc_motion_create(dir,b,0);}
// A paired filter lends its device scratch to the reconstruction pass.
// In that mode only the filtered picture is copied back for CPU references.
fn vid_hevc_motion_create(dir,b,filter) {
    if !dir || b<=0 || !hsa_is_open || hsa_pending_sync {return 0;}
    let w=hevc_width(b);let h=hevc_height(b);let depth=hevc_depth(b);
    let slots=load64(b+160)+1;
    if w<8 || h<8 || w>16384 || h>16384 || w*h>16777216 || ((w|h)&7) ||
       (depth!=8 && depth!=10) || slots<2 || slots>17 || w*h!=load64(b+528) {return 0;}
    // Callback, module, mapped table/output, device storage, slot count,
    // filter at +40, transforms at +48, optional WPP workers at +56,
    // launch words at +64, 17 tags at +128.
    let g=alloc(264);if g<=0 {return 0;}
    store64(g,native_callback(vid_hevc_motion_run));
    store64(g+8,vid_gpu_module(dir,"hevc_mc.hsaco"));
    if !load64(g) || !load64(g+8) {return vid_hevc_motion_close(g);}
    let n=w*h;
    // Each lane reads its own residual pair before replacing it. The
    // motion map and 4x4 metadata follow the three mapped planes.
    let bytes=4*n+n/2;
    if filter {
        if load64(filter+64)!=w || load64(filter+72)!=h ||
           load64(filter+80)!=depth || load64(filter+104)!=hevc_ctb_log(b) {
            return vid_hevc_motion_close(g);
        }
        bytes=0;store64(g+40,filter);store64(g+48,vid_hevc_tx_open(dir,b));
        if !load64(g+48) {return vid_hevc_motion_close(g);}
        store64(g+56,vid_hevc_rows_open(b));
    }
    store64(g+16,hsa_alloc_host(1088+bytes));
    if !load64(g+16) {return vid_hevc_motion_close(g);}
    // Cache only immutable reference samples in device-local storage.
    store64(g+24,hsa_alloc_gpu(3*n*slots));
    if !load64(g+24) {return vid_hevc_motion_close(g);}
    store64(g+32,slots);
    let a=g+64;
    store64(a,w);store64(a+8,h);store64(a+16,depth);store64(a+24,load64(g+16));
    return g;
}
fn vid_hevc_motion_index(g,b,slot) {
    let off=slot-b-1024;
    if off<0 || (off&31) || (off>>5)>=load64(g+32) || load64(slot)<=0 {return -1;}
    return off>>5;
}
fn vid_hevc_motion_mark(g,b,slot,k) {
    let tag=hevc_copy_tag(b,slot);
    if !load64(tag) {
        vid_hevc_motion_serial=vid_hevc_motion_serial+1;
        store64(tag,vid_hevc_motion_serial);
    }
    store64(g+128+8*k,load64(tag));return 1;
}
fn vid_hevc_motion_list(g,b,list,count,n) {
    let i=0;
    while i<count {
        let slot=load64(hevc_ref(b,list,i));
        let k=vid_hevc_motion_index(g,b,slot);
        if k<0 || slot==load64(b+496) || !load64(slot+16) {return 0;}
        let dst=load64(g+24)+3*n*k;
        let tag=hevc_copy_tag(b,slot);let cache=g+128+8*k;
        if !load64(tag) || load64(tag)!=load64(cache) {
            store64(cache,0);
            // Staging tiny transfers avoids mapping overhead. For larger
            // pictures the direct copy saves a complete CPU read/write.
            let src=load64(slot);
            if n<=262144 && !load64(g+40) {src=bytes_copy(load64(g+16)+1088,src,3*n);}
            if hsa_call("hsa_memory_copy",dst,src,3*n,0,0,0) {return 0;}
            vid_hevc_motion_mark(g,b,slot,k);
        }
        // One 32-byte row per list entry. Keep repeated pictures with
        // distinct weights separate, sharing their device sample storage.
        let row=load64(g+16)+32*(16*list+i);
        store64(row,dst);let c=0;
        while c<3 {
            let weight=1;let offset=0;let shift=14-hevc_depth(b);
            if hevc_weighted(b) {
                shift=shift+hevc_denom(b,c);
                weight=hevc_weight(b,list,i,c);offset=hevc_offset(b,list,i,c);
            }
            // The sum of two per-reference rounding terms is exactly
            // the bi-prediction rounding term, before its extra shift.
            let bias=(offset<<shift)+(1<<(shift-1));
            store64(row+8+8*c,(weight&0xffffffff)|(bias<<32));
            c=c+1;
        }
        i=i+1;
    }
    return 1;
}
fn vid_hevc_motion_run(g,b,unused0,unused1,unused2,unused3) {
    if g<=0 || b<=0 || !hsa_is_open || hsa_pending_sync || hevc_error(b) {return 0;}
    let a=g+64;let w=load64(a);let h=load64(a+8);let n=w*h;
    if w!=hevc_width(b) || h!=hevc_height(b) || n!=load64(b+528) ||
       load64(a+16)!=hevc_depth(b) || load64(g+32)!=load64(b+160)+1 {return 0;}
    let slot=load64(b+496);let k=vid_hevc_motion_index(g,b,slot);
    if k<0 || load64(slot+16) || load64(b+504)<=0 {return 0;}
    let l0=hevc_refs(b,0);let l1=hevc_refs(b,1);
    if l0<1 || l0>15 || l1<0 || l1>15 || hevc_slice_type(b)!=(l1==0) {return 0;}
    let sy=14-hevc_depth(b);let sc=sy;
    if hevc_weighted(b) {
        if hevc_denom(b,0)<0 || hevc_denom(b,0)>7 || hevc_denom(b,1)<0 || hevc_denom(b,1)>7 {return 0;}
        sy=sy+hevc_denom(b,0);sc=sc+hevc_denom(b,1);
    }
    if !vid_hevc_motion_list(g,b,0,l0,n) || !vid_hevc_motion_list(g,b,1,l1,n) {return 0;}
    let pic=load64(slot);let host=load64(g+16);let stage=host+1088;
    let filter=load64(g+40);
    if filter {
        if load64(filter+104)!=hevc_ctb_log(b) ||
           !vid_hevc_gpu_upload(filter,b,pic,4*n,hevc_sao_luma(b) || hevc_sao_chroma(b)) {return 0;}
        stage=load64(filter+24);
        if hevc_transforms(b) && (hevc_transforms(b)!=load64(g+48) ||
            !vid_hevc_tx_dispatch(load64(g+48),stage,0)) {return 0;}
    }else {
        bytes_copy(stage,pic,4*n);
        bytes_copy(stage+4*n,load64(b+504),n/2);
    }
    store64(a+32,l0);store64(a+40,l1);store64(a+48,sy|(sc<<8));
    store64(host+1024,0);
    let gx=(w+15)>>4;let gy=(h+(h>>1)+7)>>3;
    if hsa_dispatch_3d(load64(g+8),gx,gy,1,64,1,1,0,stage+3*n,stage,gx*gy*64,a,1) ||
       load64(host+1024) {return 0;}
    if !filter {bytes_copy(pic,stage,3*n);}
    return 1;
}
