// HEVC wavefront parallel processing (WPP). The second CTU in each row
// transfers its 161 context models to the next row. Each row has its own
// arithmetic registers, byte-aligned substream, and termination. A lead of
// two CTUs makes every upper-right predictor available before it is read.
import "wavefront.flex";
import "../thread.flex";

// Group header (128 bytes), 256 bytes per row, then one private encoder
// and reconstruction workspace for each worker other than the caller.
// The picture, its motion map and the reference slots remain shared.
global HEVCE_LOCAL_BYTES=49152;
fn hevce_task_bytes() {return 64+HEVCE_LOCAL_BYTES+HEVC_STATE_BYTES;}
fn hevce_row(e,b,r,row) {
    let y=row*32;let cols=load64(b+536);let rows=load64(b+544);
    let stride=4*hevc_width(b);let p=load64(e+64)+stride*y;
    let c=hevce_cabac(b,p,stride*vid_min(32,hevc_height(b)-y));
    if !c {return 0;}
    let col=0;
    while col<cols {
        if row {
            if !vid_wpp_wait(r-256,vid_min(col+2,cols)) {return 0;}
            if !col {bytes_copy(c+64,r-256+64,161);}
        }
        if !hevce_tree(e,b,c,col*32,y,5) {return 0;}
        if col==1 {bytes_copy(r+64,c+64,161);}
        col=col+1;
        if col<cols || row+1<rows {
            if !hevce_terminate(c,0) {return 0;}
        }
        if col<cols {vid_wpp_publish(r,col);}
    }
    let bytes=hevce_terminate(c,1);if !bytes {return 0;}
    store64(r+8,bytes);store64(r+16,load64(c+48));
    vid_wpp_publish(r,cols);return 1;
}
fn hevce_work(e,b,group) {
    let row=atomic_fetch_add32(group+64,1);let ok=1;
    while row<load64(b+544) {
        let r=group+128+256*row;
        if !ok || !hevce_row(e,b,r,row) {
            vid_wpp_publish(r,VID_WPP_FAIL);ok=0;
        }
        row=atomic_fetch_add32(group+64,1);
    }
    return ok;
}
fn hevce_worker(task,a,d,f,g,h) {
    let e=task+64;
    let ok=hevce_work(e,load64(e+8),load64(task));
    atomic_exchange32(task+16,2-ok);
    return 0;
}
fn hevce_group_close(group) {
    if group>0 {syscall(11,group,load64(group),0,0,0,0);}
    return 0;
}
fn hevce_group_open(b,limit) {
    let rows=load64(b+544);let threads=1;let callback=0;
    if limit!=1 && thread_supported() {
        threads=vid_wpp_threads(load64(b+536),rows);
        if limit {threads=vid_min(threads,limit);}
        if threads>1 {callback=native_callback(hevce_worker);}
        if !callback {threads=1;}
    }
    let base=128+256*rows;let bytes=base+(threads-1)*hevce_task_bytes();
    let group=alloc(bytes);
    if group<=0 && threads>1 {threads=1;bytes=base;group=alloc(bytes);}
    if group<=0 {return 0;}
    store64(group,bytes);store64(group+8,threads);store64(group+16,callback);
    return group;
}
fn hevce_join(task) {
    let thread=load64(task+8);
    if thread_join(thread,0)<0 {
        // If futex waits are unavailable, protect the shared workspaces
        // until the worker has published its last access and exited.
        while !atomic_load32(task+16) {syscall(24,0,0,0,0,0,0);}
        if thread_join(thread,0)<0 {return 0;}
    }
    return !thread_destroy(thread) && atomic_load32(task+16)==1;
}
fn hevce_rows(e,b,group) {
    let rows=load64(b+544);let i=0;
    atomic_exchange32(group+64,0);
    while i<rows {atomic_exchange32(group+128+256*i,0);i=i+1;}
    let first=group+128+256*rows;let task=first;
    let stride=hevce_task_bytes();let end=first+(load64(group+8)-1)*stride;
    while task<end {
        let local=task+64;let state=local+HEVCE_LOCAL_BYTES;
        bytes_copy(local,e,128);bytes_copy(state,b,4096);store64(local+8,state);
        let p=hevc_res_scratch(state);
        if !load64(p+18432) {hevc_res_init(p+16896,p+18432);}
        store64(task,group);atomic_exchange32(task+16,0);
        let thread=thread_start_with_stack(load64(group+16),task,131072);
        if thread>0 {store64(task+8,thread);task=task+stride;}
        else {end=task;} // the remaining workers and caller drain the queue
    }
    let ok=hevce_work(e,b,group);
    task=first;
    while task<end {
        if !hevce_join(task) {ok=0;}
        task=task+stride;
    }
    return ok;
}

// Count emulation prevention bytes in the entry-point offsets. Each
// preceding row ends with a nonzero byte, so rows can be escaped separately.
// Leave a header gap in the output until all sizes are known.
fn hevce_wpp(e,b,poc,kind) {
    let group=load64(e+768);
    if !hevce_rows(e,b,group) {return 0;}
    let rows=load64(b+544);let offsets=b+26624;let src=load64(e+64);
    let packet=load64(e+80);let limit=load64(e+88)-4;
    let total=0;let bins=0;let i=0;
    while i<rows {
        let r=group+128+256*i;
        let size=hevce_escape(packet+4096+total,limit-total,src,load64(r+8));
        if !size {return 0;}
        store64(offsets+8*i,size);
        total=total+size;bins=bins+load64(r+16);
        src=src+128*hevc_width(b);i=i+1;
    }
    store64(hevc_cabac_mem(b)+48,bins);
    let p=load64(e+64);
    let hdr=hevce_slice(e+384,p,4096,poc,load64(e+16),rows-1,offsets);
    let n=hevce_nal(packet+4,4092,kind,p,hdr);
    if !n || total+n>limit {return 0;}
    bytes_copy(packet+4+n,packet+4096,total);
    return n+total;
}
