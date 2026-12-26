// One queue per HEVC transform size. Descriptors are written directly
// into mapped memory while the CPU decodes the coefficient groups.
import "module.flex";
import "../hevc.flex";

// Generate each column from the scalar inverse transform of a unit
// vector. This keeps the normative integer weights in one place.
fn vid_hevc_tx_matrix(p,table,n) {
    bytes_fill(p,0,8*n*n);
    let k=0;
    while k<n {
        store64(p+8*n*k,1);
        hevc_res_dct(p,p+8192,n,p+18432,(n-1)*8*n);
        store64(p+8*n*k,0);
        let j=0;
        while j<n {
            store8(table+j*n+k,load64(p+8192+8*j)+128);j=j+1;
        }
        k=k+1;
    }
    return 1;
}
fn vid_hevc_tx_close(q) {
    if q>0 {
        hsa_free(load64(q+112));hsa_free(load64(q+104));
        hsa_unload_module(load64(q+96));syscall(11,q,184,0,0,0,0);
    }
    return 0;
}
fn vid_hevc_tx_open(dir,b) {
    if !dir || b<=0 || !hsa_is_open || hsa_pending_sync {return 0;}
    let w=hevc_width(b);let h=hevc_height(b);let depth=hevc_depth(b);
    if w<8 || h<8 || w>16384 || h>16384 || ((w|h)&7) || w*h>16777216 ||
       (depth!=8 && depth!=10) {return 0;}
    // Four {count, capacity, jobs} triples, module, mapped descriptors,
    // device matrices and eight launch words. Jobs never overlap in a plane.
    let q=alloc(184);if q<=0 {return 0;}
    store64(q+96,vid_gpu_module(dir,"hevc_transform.hsaco"));
    if !load64(q+96) {return vid_hevc_tx_close(q);}
    let samples=w*h*3/2;let lg=2;let bytes=0;
    while lg<=5 {
        let jobs=q+24*(lg-2);let cap=samples>>(2*lg);
        store64(jobs+8,cap);store64(jobs+16,bytes);
        bytes=bytes+4*cap;lg=lg+1;
    }
    let host=hsa_alloc_host(bytes+1360);store64(q+104,host);
    if !host {return vid_hevc_tx_close(q);}
    let matrix=hsa_alloc_gpu(1360);store64(q+112,matrix);
    if !matrix {return vid_hevc_tx_close(q);}
    let p=hevc_res_scratch(b);
    if !load64(p+18432) {hevc_res_init(p+16896,p+18432);}
    let table=host+bytes;lg=2;
    while lg<=5 {
        let jobs=q+24*(lg-2);
        store64(jobs+16,host+load64(jobs+16));
        vid_hevc_tx_matrix(p,table,1<<lg);table=table+(1<<(2*lg));lg=lg+1;
    }
    if hsa_call("hsa_memory_copy",matrix,host+bytes,1360,0,0,0) {return vid_hevc_tx_close(q);}
    store64(q+120,w);store64(q+128,h);store64(q+136,depth);
    return q;
}
fn vid_hevc_tx_begin(q,b) {
    if !q || hevc_width(b)!=load64(q+120) || hevc_height(b)!=load64(q+128) ||
       hevc_depth(b)!=load64(q+136) {return 0;}
    store64(q,0);store64(q+24,0);store64(q+48,0);store64(q+72,0);
    store64(b+992,q);return 1;
}
// The motion dispatch immediately following these jobs publishes the
// batch. A standalone caller can request synchronous dispatch instead.
fn vid_hevc_tx_dispatch(q,planes,sync) {
    if !q || !planes || !hsa_is_open || hsa_pending_sync {return 0;}
    let a=q+120;let matrix=load64(q+112);let lg=2;
    store64(a+40,planes+4*load64(a)*load64(a+8));
    sync=sync || hsa_kernarg_slots<5 || hsa_queue_size<5;
    while lg<=5 {
        let jobs=q+24*(lg-2);let count=load64(jobs);let area=1<<(2*lg);
        if count {
            let lanes=hevc_clip(area>>1,32,256);
            store64(a+24,lg);store64(a+32,matrix);
            if hsa_dispatch_3d(load64(q+96),count,1,1,lanes,1,1,16*area,
                               load64(jobs+16),planes,count*lanes,a,sync) {return 0;}
        }
        matrix=matrix+area;lg=lg+1;
    }
    return 1;
}
