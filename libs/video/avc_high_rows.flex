// Only prediction, reconstruction and mode decisions are parallel.
// The slice arithmetic encoder visits the retained syntax in raster order.
import "avc_high_modes.flex";
import "avc_rows.flex";

fn avch_row(e,b,cols,rows,row,progress) {
    // Copy the same initial probability model into every row. Each
    // trial copies its own range and contexts from the row's winner.
    bytes_copy(e+1152,e+3536,472);
    store64(e+2112+480,e+800);store64(e+2112+488,0);
    let index=row*cols;let record=load64(e+64)+1024*index;let col=0;
    while col<cols {
        if row && progress && !vid_wpp_wait(progress-64,vid_min(col+2,cols)) {return 0;}
        if !avch_mb(e,b,index,cols,rows,record) {return 0;}
        col=col+1;index=index+1;record=record+1024;
        if progress {vid_wpp_publish(progress,col);}
    }
    return 1;
}
fn avch_worker(task,a,c,d,f,g) {
    let group=load64(task);let e=task+64;let b=load64(e+8);
    let cols=load64(b+48);let rows=load64(b+56);
    let row=atomic_fetch_add32(group+64,1);let ok=1;
    while row<rows {
        let progress=group+128+64*row;
        if !ok || !avch_row(e,b,cols,rows,row,progress) {
            vid_wpp_publish(progress,VID_WPP_FAIL);ok=0;
        }
        row=atomic_fetch_add32(group+64,1);
    }
    atomic_exchange32(task+16,2-ok);return 0;
}
fn avch_workers_open(cols,rows,limit) {
    let callback=native_callback(avch_worker);if !callback {return 0;}
    // Reuse the Baseline worker allocation, join protocol and thread
    // ceiling. The two encoders need the same private reconstruction area.
    let group=avce_workers_open(cols,rows,limit);
    if group {store64(group+16,callback);}
    return group;
}
fn avch_rows(e,b,cols,rows) {
    let c=avch_cab_init(e+2112,e+800,load64(e+48),load64(e+16),0,0);
    bytes_copy(e+3536,c,472);
    let group=load64(e+88);
    if !group {
        let row=0;
        while row<rows {
            if !avch_row(e,b,cols,rows,row,0) {return 0;}
            row=row+1;
        }
        return 1;
    }
    atomic_exchange32(group+64,0);
    let i=0;
    while i<rows {atomic_exchange32(group+128+64*i,0);i=i+1;}
    let first=group+128+64*rows;let task=first;
    let end=first+load64(group+8)*AVCE_TASK_BYTES;
    while task<end {
        store64(task,group);atomic_exchange32(task+16,0);
        let local=task+64;bytes_copy(local,e,1120);bytes_copy(local+3536,e+3536,472);
        bytes_copy(local+22528,b,16384);store64(local+8,local+22528);
        task=task+AVCE_TASK_BYTES;
    }
    task=first+AVCE_TASK_BYTES;
    while task<end {
        let thread=thread_start_with_stack(load64(group+16),task,131072);
        if thread>0 {store64(task+8,thread);task=task+AVCE_TASK_BYTES;}
        else {end=task;}
    }
    avch_worker(first,0,0,0,0,0);
    let ok=atomic_load32(first+16)==1;
    task=first+AVCE_TASK_BYTES;
    while task<end {
        if !avce_join(task) {ok=0;}
        task=task+AVCE_TASK_BYTES;
    }
    return ok;
}

fn avch_assemble(e,b,cols,count,header) {
    let start=load64(e+80);let kind=load64(e+48);
    let c=avch_cab_init(e+2112,e+800,kind,load64(e+16),start+header,start+load64(e+72));
    let record=load64(e+64);let m=load64(b+192);let p=load64(b+208);let i=0;
    while i<count {
        let t=load8(record)-1;
        if t>=0 && t!=48 {avch_load_levels(b+256,record,t,load8(m+28));}
        if !avch_syntax(c,b,m,p,i%cols,i/cols,cols,kind,t,record+8,b+256) {return 0;}
        if t==48 && !avch_cab_pcm(c,record+4) {return 0;}
        i=i+1;m=m+32;p=p+16;record=record+1024;
        if i<count {avch_continue(c);}
        if load64(c+528) {return 0;}
    }
    if !avch_terminate(c) {return 0;}
    return load64(c+488)-start;
}

// H.264 7.4.2.10.3: each 8-bit 4:2:0 macroblock contributes
// RawMbBits/32 = 96 to the bin limit. Count escaped VCL bytes including
// the NAL header. A cabac_zero_word takes three bytes after escaping.
fn avch_pad(nal,n,limit,bins,count) {
    let excess=3*(bins-96*count)-32*n;
    while excess>0 {
        if n+3>limit {return 0;}
        vid_put16(nal+n,0);store8(nal+n+2,3);
        n=n+3;excess=excess-96;
    }
    return n;
}
