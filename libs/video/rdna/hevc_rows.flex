// Feed the GPU from HEVC wavefront substreams. Each worker has its own
// CABAC, QP and transform scratch. Reference lists and compressed bytes are
// read-only. Only the calling thread enters ROCr or publishes GPU work.
import "../wavefront.flex";
import "module.flex";
import "../hevc.flex";

// A row record has a progress word, compressed payload and length,
// four private descriptor lists at +24 and a CABAC snapshot at +128.
fn vid_wpp_row(b,r,row) {
    let lg=hevc_ctb_log(b);let cols=load64(b+536);let rows=load64(b+544);
    let p=load64(r+8);let bytes=load64(r+16);
    if !hevc_cabac_start(b,p,bytes) {return 0;}
    store64(b+752,load64(b+584));store64(b+992,r+24);
    let col=0;let c=hevc_cabac_mem(b)+64;
    let lead=2+(lg<6 && hevc_deferred(b));
    while col<cols {
        // In a 64-wide CTU a prediction border can reach only the
        // first half of the next CTU, leaving its far half to the
        // worker above. A smaller CTU needs one more column of lead
        // when both rows can finish deferred inter transforms.
        if row {
            if !vid_wpp_wait(r-320,vid_min(col+lead,cols)) {return 0;}
            if !col {bytes_copy(c,r-320+128,161);}
        }
        let last=col==cols-1 && row==rows-1;
        if !hevc_ctu(b,col<<lg,row<<lg,lg,last) {return 0;}
        if col==1 {bytes_copy(r+128,c,161);}
        col=col+1;
        if col<cols {vid_wpp_publish(r,col);}
    }
    if row<rows-1 && (!hevc_terminate(b) || !load8(p+bytes-1)) {return 0;}
    return hevc_cabac_end(b);
}
fn vid_wpp_worker(task,unused1,unused2,unused3,unused4,unused5) {
    let g=load64(task);let b=task+64;
    let ok=hevc_cabac_init(b,load64(b+728),load64(b+584));
    let row=atomic_fetch_add32(g+64,1);
    while row<load64(g+48) {
        let r=g+128+320*row;
        if ok && vid_wpp_row(b,r,row) {vid_wpp_publish(r,load64(b+536));}
        // Even a damaged substream must release its successor. Drain
        // all claimed rows before allowing a seek to replace the DPB.
        else {ok=0;vid_wpp_publish(r,VID_WPP_FAIL);}
        row=atomic_fetch_add32(g+64,1);
    }
    atomic_exchange32(task+16,1);
    return 0;
}
fn vid_hevc_rows_close(g) {
    if g>0 {syscall(11,g,load64(g+40),0,0,0,0);}
    return 0;
}
// The header contains the slice and system callbacks, worker limit,
// mapping size, row count and task base. The row cursor at +64 has its
// own cache line. Each 64-byte task header precedes its decoder scratch.
fn vid_hevc_rows_open(b) {
    let cols=load64(b+536);let rows=load64(b+544);
    if !load64(b+400) || cols<10 || rows<4 || hevc_ctb_log(b)<5 ||
       load64(b+528)<262144 || !thread_supported() {return 0;}
    // Use the system thread entry points already loaded with ROCr, so
    // worker TLS and signal handling agree with the driver. If unavailable
    // the same Flexscript decoder runs on the calling thread.
    let start=ffi_symbol(hsa_library,"pthread_create");
    let join=ffi_symbol(hsa_library,"pthread_join");
    let worker=native_callback(vid_wpp_worker);let decode=native_callback(vid_wpp_decode);
    if !start || !join || !worker || !decode {return 0;}
    let n=vid_wpp_threads(cols,rows);if n<2 {return 0;}
    let bytes=128+320*rows+n*(64+HEVC_STATE_BYTES);
    let g=alloc(bytes);if g<=0 {return 0;}
    store64(g,decode);store64(g+8,start);store64(g+16,join);store64(g+24,worker);
    store64(g+32,n);store64(g+40,bytes);store64(g+48,rows);
    let t=g+128+320*rows;store64(g+56,t);let i=0;
    while i<n {
        store64(t,g);let p=hevc_res_scratch(t+64);
        hevc_res_init(p+16896,p+18432);t=t+64+HEVC_STATE_BYTES;i=i+1;
    }
    return g;
}

// Partition the mapped transform descriptors by CTU row. A transform
// cannot cross the boundary, so each list fits in the row's sample area.
fn vid_wpp_partition(b,g,p) {
    let q=hevc_transforms(b);let w=hevc_width(b);let h=hevc_height(b);
    let lg=hevc_ctb_log(b);let row=0;
    while row<load64(g+48) {
        let r=g+128+320*row;let len=load64(b+26624+8*row);
        atomic_exchange32(r,0);store64(r+8,p);store64(r+16,len);p=p+len;
        let begin=(row<<lg)*w*3/2;let end=vid_min((row+1)<<lg,h)*w*3/2;
        let k=0;
        while k<4 {
            let jobs=r+24+k*24;let shift=4+k*2;
            let offset=begin>>shift;let count=(end>>shift)-offset;
            store64(jobs,0);store64(jobs+8,count);
            store64(jobs+16,load64(q+24*k+16)+4*offset);k=k+1;
        }
        row=row+1;
    }
    return 1;
}
fn vid_wpp_compact(b,g) {
    let q=hevc_transforms(b);let row=0;
    while row<load64(g+48) {
        let r=g+128+320*row;if atomic_load32(r)!=load64(b+536) {return 0;}
        let k=0;
        while k<96 {
            let jobs=r+24+k;let n=load64(jobs);let total=load64(q+k);
            if n {
                let dst=load64(q+k+16)+total*4;let src=load64(jobs+16);
                if n>load64(jobs+8) || dst>src || total+n>load64(q+k+8) {return 0;}
                // Forward copy is safe even if the two ranges overlap.
                if dst!=src {bytes_copy(dst,src,4*n);}
                store64(q+k,total+n);
            }
            k=k+24;
        }
        row=row+1;
    }
    return 1;
}
fn vid_wpp_decode(g,b,p,unused1,unused2,unused3) {
    if !load64(b+400) || !hevc_transforms(b) || load64(b+544)!=load64(g+48) {return 0;}
    vid_wpp_partition(b,g,p);
    atomic_exchange32(g+64,0);
    let first=load64(g+56);let stride=64+HEVC_STATE_BYTES;let i=0;let count=load64(g+32);
    while i<count {
        let t=first+i*stride;bytes_copy(t+64,b,4096);atomic_exchange32(t+16,0);
        if i && ffi_call_i32(load64(g+8),t+8,0,load64(g+24),t,0,0) {count=i;}else {i=i+1;}
    }
    // The calling thread drains remaining rows, even if thread creation
    // was denied. Join every worker before reusing its scratch or job list.
    vid_wpp_worker(first,0,0,0,0,0);
    let ok=1;
    while i>1 {
        i=i-1;let t=first+i*stride;
        if ffi_call_i32(load64(g+16),load64(t+8),0,0,0,0,0) {
            while !atomic_load32(t+16) {syscall(24,0,0,0,0,0,0);}
            ok=0;
        }
    }
    return ok && vid_wpp_compact(b,g);
}
