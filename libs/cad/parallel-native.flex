// Parallel host work for native CAD. The owner is the only thread allowed
// to allocate arena data, touch global CAD state or submit a GPU command.
// Threads execute the same integer kernels as the portable caller.
import "thread/atomic.flex";
import "batch.flex";
import "clock-native.flex";

global ch_team=0;
global ch_limit=10;
global ch_create=0;
global ch_join=0;

// Pool header: generation, state (idle, busy, retiring), number of
// ranges, job, context, element count, stamped queue, reserved, number
// of unfinished ranges, waiting owner, live lanes, reserved, relative
// timespec. Each slot at 128 holds a pool pointer, lane, thread handle
// and initial generation. Idle teams retire even if a caller omits close.
//
// A range belongs to its index, not to a particular pthread. Busy or
// descheduled workers may miss entire jobs. Claim before accessing any
// job fields, and retire the claim only after the last arena access.
// A single CAS couples the generation to the remaining range count so
// a late wakeup cannot take work using stale pointers.
fn ch_team_range(g,worker,gen) {
    let queue=atomic_load64(g+48);
    while (queue>>32)==gen && (queue&4294967295) {
        let cur=atomic_compare_exchange64(g+48,queue,queue-1);
        if cur==queue {
            let parts=load64(g+16);let task=load64(g+24);let ctx=load64(g+32);let n=load64(g+40);
            let id=parts-(queue&4294967295);
            if task==cp_section_job {
                cs_trace(ctx,n*(id+1)/parts,worker,1,n*id/parts);
            }else if task==cp_sweep_job {
                cp_sweep(ctx,id,id+1,worker);
            }else {cp_range(task,ctx,n,id,parts);}
            if atomic_fetch_add32(g+64,-1)==1 {
                if atomic_load32(g+72) {syscall(202,g+64,129,1,0,0,0);}
                return 0;
            }
            cur=atomic_load64(g+48);
        }
        queue=cur;
    }
    return 0;
}
fn ch_team_publish(g,task,ctx,n) {
    let parts=cp_width;
    if task==cp_section_job {
        if n<128 {parts=3*parts;}else {parts=8*parts;}
        if parts>n {parts=n;}
    }else if task==cp_sweep_job {parts=n;}
    let gen=(atomic_load32(g)+1)&2147483647;
    store64(g+16,parts);store64(g+24,task);store64(g+32,ctx);store64(g+40,n);
    atomic_exchange32(g+64,parts);
    atomic_exchange64(g+48,(gen<<32)|parts);
    atomic_exchange32(g,gen);
    return gen;
}
fn ch_team_worker(slot,b,c,d,e,f) {
    let g=load64(slot);let worker=load64(slot+8);let gen=load64(slot+24);
    while 1 {
        let cur=atomic_load32(g);
        if cur==gen {
            let rc=syscall(202,g,128,cur,g+96,0,0);
            if rc== -110 && atomic_compare_exchange32(g+8,0,2)==0 {
                atomic_fetch_add32(g,1);syscall(202,g,129,64,0,0,0);
            }
        }else {
            if atomic_load32(g+8)==2 {return 0;}
            gen=cur;
            ch_team_range(g,worker,gen);
        }
    }
    return 0;
}
fn ch_team_close() {
    let g=ch_team;ch_team=0;
    if g<=0 {return 0;}
    atomic_exchange32(g+8,2);atomic_fetch_add32(g,1);syscall(202,g,129,64,0,0,0);
    let at=1;
    while at<load64(g+80) {
        let slot=g+128+at*32;
        ffi_call_i32(ch_join,load64(slot+16),0,0,0,0,0);at=at+1;
    }
    syscall(11,g,4096,0,0,0,0);return 0;
}
// Respect taskset and the caller's cpuset. No workers or
// thread handles are needed when only one CPU is available.
fn ch_team_width(g) {
    if !thread_supported() {return 1;}
    let bytes=syscall(204,0,2048,g+2048,0,0,0);
    let cores=0;let at=0;
    while at<bytes {
        let mask=load8(g+2048+at);
        while mask {cores=cores+1;mask=mask&(mask-1);}
        at=at+1;
    }
    if cores>ch_limit {cores=ch_limit;}
    if cores>32 {cores=32;}
    if cores<2 {return 1;}
    return cores;
}
fn ch_team_start(task,ctx,n) {
    if !thread_supported() || ch_limit<2 {return -1;}
    let g=alloc(4096);
    if g<=0 {return -1;}
    let cores=cp_width;
    if cores>1 && !ch_create {
        if ch_libc {
            ch_create=ffi_symbol(ch_libc,"pthread_create");
            ch_join=ffi_symbol(ch_libc,"pthread_join");
        }
    }
    let entry=native_callback(ch_team_worker);
    if cores<2 || !entry || !ch_create || !ch_join {syscall(11,g,4096,0,0,0,0);return -1;}
    store64(g+96,2);
    // Existing ranges can already be claimed during thread startup.
    atomic_exchange32(g+8,1);
    ch_team_publish(g,task,ctx,n);
    let i=1;
    while i<cores {
        let slot=g+128+i*32;
        store64(slot,g);store64(slot+8,i);
        if ffi_call_i32(ch_create,slot+16,0,entry,slot,0,0) {cores=i;}
        else {i=i+1;}
        if !(atomic_load64(g+48)&4294967295) {cores=i;}
    }
    if i<2 {syscall(11,g,4096,0,0,0,0);return -1;}
    store64(g+80,i);
    return g;
}
fn ch_team_run(task,ctx,n,a,b,c) {
    let g=ch_team;
    if g>0 && atomic_compare_exchange32(g+8,0,1)!=0 {ch_team_close();g=0;}
    let gen=1;
    if !g {
        g=ch_team_start(task,ctx,n);ch_team=g;
    }else if g>0 {
        let lanes=load64(g+80);let target=cp_width;
        // A short stack drains faster on the existing team than a
        // new thread can start. Later batches can still grow the pool.
        if task==cp_section_job && n<128 {target=lanes;}
        gen=ch_team_publish(g,task,ctx,n);
        syscall(202,g,129,lanes,0,0,0);
        while lanes<target && (atomic_load64(g+48)&4294967295) {
            let slot=g+128+lanes*32;
            store64(slot,g);store64(slot+8,lanes);store64(slot+24,gen-1);
            if ffi_call_i32(ch_create,slot+16,0,native_callback(ch_team_worker),slot,0,0) {target=lanes;}
            else {lanes=lanes+1;}
        }
        store64(g+80,lanes);
    }
    if g<0 {return 0;}
    ch_team_range(g,0,gen);
    let spins=0;
    while atomic_load32(g+64) && spins<1000 {spins=spins+1;}
    if atomic_load32(g+64) {
        atomic_exchange32(g+72,1);
        let pending=atomic_load32(g+64);
        while pending {
            syscall(202,g+64,128,pending,0,0,0);
            pending=atomic_load32(g+64);
        }
        atomic_exchange32(g+72,0);
    }
    // Workers never retain context or access a completed job.
    store64(g+32,0);atomic_exchange32(g+8,0);return load64(g+16);
}
