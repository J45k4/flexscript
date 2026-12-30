import "thread";

// Each worker must receive its argument and five zero words. The result is
// deliberately wider than the DWORD returned by a Win32 thread procedure.
fn wt_leaf(value,b,c,d,e,f) {
    if b || c || d || e || f {return -1;}
    return value^0x8123456789abcdef;
}
fn wt_nested(value,b,c,d,e,f) {
    let child=thread_start_with_stack(native_callback(wt_leaf),value,65537);
    if child<0 {return -1;}
    let result=alloc(8);
    if thread_join(child,result) || thread_destroy(child) {return -2;}
    let word=load64(result);syscall(11,result,8,0,0,0,0);return word;
}
fn wt_self(box,b,c,d,e,f) {
    while !atomic_load64(box) {syscall(24,0,0,0,0,0,0);}
    return thread_join(atomic_load64(box),0);
}
fn wt_block(gate,b,c,d,e,f) {
    while !atomic_load32(gate) {
        if syscall(202,gate,128,0,0,0,0)<0 {return -1;}
    }
    return 42;
}
fn wt_joiner(box,b,c,d,e,f) {return thread_join(load64(box),box+8);}
fn wt_handles(count,buffer) {
    if !ffi_call_i32(count,-1,buffer,0,0,0,0) {return -1;}
    return load64(buffer)&0xffffffff;
}
// Force concurrent calls that need private UTF-16 paths and Win32 I/O
// scratch space, alternating a regular file with a directory.
fn wt_metadata(path,b,c,d,e,f) {
    let stat=alloc(144);
    if stat<0 {return 1;}
    let i=0;
    while i<64 {
        if syscall(4,path,stat,0,0,0,0) || (load64(stat+24)&0xf000)!=0x8000 {return 2;}
        if syscall(4,".",stat,0,0,0,0) || (load64(stat+24)&0xf000)!=0x4000 {return 3;}
        let fd=syscall(2,path,0,0,0,0,0);
        if fd<0 || syscall(0,fd,stat,2,0,0,0)!=2 || (load64(stat)&0xffff)!=0x5a4d {return 4;}
        if syscall(3,fd,0,0,0,0,0) {return 5;}
        i=i+1;
    }
    return syscall(11,stat,144,0,0,0,0);
}
fn main(argc,argv) {
    if !thread_windows() || thread_linux() || !thread_supported() {return 1;}
    let p=alloc(64);let output=p+16;let cb=native_callback(wt_leaf);
    if thread_start(0,0)!= -22 || thread_start_with_stack(cb,0,65535)!= -22 {return 2;}
    if thread_join(0,0)!= -22 || thread_destroy(0)!= -22 {return 3;}
    let worker=thread_start(native_callback(wt_nested),123);
    if worker<0 || thread_join(worker,output) || load64(output)!=(123^0x8123456789abcdef) {return 4;}
    if thread_join(worker,output)!= -22 || thread_destroy(worker) {return 5;}

    worker=thread_start(native_callback(wt_self),p);
    if worker<0 {return 6;}
    atomic_exchange64(p,worker);
    if thread_join(worker,output) || load64(output)!= -35 || thread_destroy(worker) {return 7;}

    // Hold one join open until a competing join has observed the busy state.
    let gate=p+24;
    worker=thread_start(native_callback(wt_block),gate);
    if worker<0 {return 8;}
    store64(p,worker);
    let waiter=thread_start(native_callback(wt_joiner),p);
    if waiter<0 {return 9;}
    while !atomic_load32(worker+48) {syscall(24,0,0,0,0,0,0);}
    if thread_join(worker,0)!= -16 || thread_destroy(worker)!= -16 {return 10;}
    atomic_exchange32(gate,1);
    if syscall(202,gate,129,1,0,0,0)<0 {return 11;}
    if thread_join(waiter,output) || load64(output) || load64(p+8)!=42 {return 12;}
    if thread_destroy(waiter) || thread_destroy(worker) {return 13;}

    let lock=mutex_create();
    if lock<=0 || mutex_try_lock(lock) || mutex_try_lock(lock)!= -16 || mutex_destroy(lock)!= -16 {return 14;}
    if mutex_unlock(lock) || mutex_unlock(lock)!= -22 || mutex_destroy(lock) {return 15;}
    let count=ffi_symbol(ffi_open("kernel32.dll"),"GetProcessHandleCount");
    if !count {return 16;}
    let before=wt_handles(count,p+32);let i=0;
    while i<64 {
        worker=thread_start_with_stack(cb,i,65536);
        if worker<0 || thread_join(worker,output) || load64(output)!=(i^0x8123456789abcdef) {return 17;}
        if thread_destroy(worker) {return 18;}
        i=i+1;
    }
    let after=wt_handles(count,p+32);
    if before<0 || after<0 || after>before+2 {return 19;}
    i=0;
    while i<4 {
        let task=thread_start(native_callback(wt_metadata),load64(argv));
        if task<=0 {return 20;}
        store64(p+i*8,task);i=i+1;
    }
    i=0;
    while i<4 {
        let task=load64(p+i*8);
        if thread_join(task,p+32) || load64(p+32) || thread_destroy(task) {return 21;}
        i=i+1;
    }
    syscall(11,p,64,0,0,0,0);return 0;
}
