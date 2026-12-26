// Wavefront macroblock encoding. Each row needs its left neighbour and the
// three blocks above it. A two-column lead therefore preserves the exact
// predictors and CAVLC neighbour counts of the single-threaded encoder.
// The caller packs one continuous slice and filters after all rows finish.
import "avc_modes.flex";
import "wavefront.flex";
import "../thread.flex";

// A task has a 64-byte header, 18432 bytes of private encoder state,
// 4096 trial bytes and 16384 bytes of decoder/reconstruction scratch.
global AVCE_TASK_BYTES=38976;

fn avce_row(e,b,cols,rows,row,progress) {
    let w=avce_start(e+512,e+18432,4096);let col=0;
    let index=row*cols;let record=load64(e+64)+4096+400*index;
    while col<cols {
        if row && progress && !vid_wpp_wait(progress-64,vid_min(col+2,cols)) {return 0;}
        if !avce_mb(e,b,w,index,cols,rows,record) {return 0;}
        col=col+1;index=index+1;record=record+400;
        if progress {vid_wpp_publish(progress,col);}
    }
    return 1;
}
fn avce_worker(task,a,c,d,f,g) {
    let group=load64(task);let e=task+64;let b=load64(e+8);
    let cols=load64(b+48);let rows=load64(b+56);
    let row=atomic_fetch_add32(group+64,1);let ok=1;
    while row<rows {
        let progress=group+128+64*row;
        if !ok || !avce_row(e,b,cols,rows,row,progress) {
            // Release every dependent row, even on an encoding error.
            vid_wpp_publish(progress,VID_WPP_FAIL);ok=0;
        }
        row=atomic_fetch_add32(group+64,1);
    }
    atomic_exchange32(task+16,2-ok);return 0;
}
fn avce_workers_close(group) {
    if group>0 {syscall(11,group,load64(group),0,0,0,0);}
    return 0;
}
fn avce_workers_open(cols,rows,limit) {
    if !thread_supported() || cols*rows<96 || limit==1 {return 0;}
    let n=vid_wpp_threads(cols,rows);if limit {n=vid_min(n,limit);}
    if n<2 {return 0;}
    let callback=native_callback(avce_worker);if !callback {return 0;}
    let size=128+64*rows+n*AVCE_TASK_BYTES;let group=alloc(size);
    if group<=0 {return 0;}
    store64(group,size);store64(group+8,n);store64(group+16,callback);
    return group;
}
fn avce_join(task) {
    let thread=load64(task+8);
    if thread_join(thread,0)<0 {
        // A system that refuses the futex wait can still run the worker.
        // Never reuse its state until its last access has been published.
        while !atomic_load32(task+16) {syscall(24,0,0,0,0,0,0);}
        if thread_join(thread,0)<0 {return 0;}
    }
    return !thread_destroy(thread) && atomic_load32(task+16)==1;
}
fn avce_rows(e,b,cols,rows) {
    let group=load64(e+88);
    if !group {
        let row=0;
        while row<rows {
            if !avce_row(e,b,cols,rows,row,0) {return 0;}
            row=row+1;
        }
        return 1;
    }
    atomic_exchange32(group+64,0);
    let i=0;
    while i<rows {atomic_exchange32(group+128+64*i,0);i=i+1;}
    let first=group+128+64*rows;let task=first;
    let end=first+load64(group+8)*AVCE_TASK_BYTES;
    // The full-size pictures, metadata and record buffer are shared.
    // Neighbours become readable only after the release above.
    while task<end {
        store64(task,group);atomic_exchange32(task+16,0);
        let local=task+64;bytes_copy(local,e,4608);
        bytes_copy(local+22528,b,16384);store64(local+8,local+22528);
        task=task+AVCE_TASK_BYTES;
    }
    task=first+AVCE_TASK_BYTES;
    while task<end {
        let thread=thread_start_with_stack(load64(group+16),task,131072);
        if thread>0 {store64(task+8,thread);task=task+AVCE_TASK_BYTES;}
        else {end=task;} // the caller and any started workers finish the frame
    }
    avce_worker(first,0,0,0,0,0);
    let ok=atomic_load32(first+16)==1;
    task=first+AVCE_TASK_BYTES;
    while task<end {
        if !avce_join(task) {ok=0;}
        task=task+AVCE_TASK_BYTES;
    }
    return ok;
}

// Merge in raster order. No syntax escapes a row boundary except a skip
// run and the bit cursor needed for PCM alignment. Each committed block
// consumes less than 400 bytes, so the RBSP cannot overtake unread records.
fn avce_assemble(w,record,count,key) {
    let skipped=0;
    while count {
        let n=bytes_load32(record);let p=record+4;
        if !n {skipped=skipped+1;}
        else {
            if !key {avce_ue(w,skipped);skipped=0;}
            if n==65535 {
                avce_ue(w,30-5*key);avce_put(w,0,(-load64(w+8))&7);
                let pos=load64(w+8);
                if pos+3072>load64(w+16) {return 0;}
                bytes_copy(load64(w)+(pos>>3),p,384);store64(w+8,pos+3072);
            }else {
                while n>=32 {avce_put(w,vid_u32(p),32);p=p+4;n=n-32;}
                while n>=8 {avce_put(w,load8(p),8);p=p+1;n=n-8;}
                if n {avce_put(w,load8(p)>>(8-n),n);}
            }
        }
        count=count-1;record=record+400;
    }
    if skipped {avce_ue(w,skipped);}
    return avce_stop(w);
}
