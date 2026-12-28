import "arm64-checked-start.flex";
import "arm64-checked-io.flex";
import "arm64-seccomp.flex";

// Compiler-side state only. The runtime has no interpreter or external FFI.
global am_access_entries=0;
global am_enter=0;
global am_leave=0;
global am_allocate=0;
global am_syscall=0;
global am_targets=0;
global am_dispatch=0;

// Capture lengths while the IR still carries the literal's size and
// offset. Only ordinary word constants reach the guest instruction emitter.
fn am_prepare() {
    am_targets=alloc(function_count);
    if am_targets<=0 {fail("cannot allocate ARM64 callback table");}
    let pc=0;let count=0;
    while pc<a64_ir_size {
        if load64(a64_ir+pc)==28 {count=count+1;}
        pc=pc+16;
    }
    let used=vm_heap_used;let at=0;
    if count {
        at=vm_allocate(count*8);
        if at<0 {fail("checked ARM64 literal table exceeds data limit");}
    }
    pc=0;count=0;
    while pc<a64_ir_size {
        let p=a64_ir+pc;let op=load64(p);let arg=load64(p+8);
        if op==28 {
            let record=nm_static_range(arg&0xffffffff,arg>>32,used,count);
            if !record {fail("invalid checked ARM64 literal range");}
            store64(vm_heap+at+count*8,record);
            count=count+1;store64(p,1);store64(p+8,nm_handle(count));
        }else if op==29 {
            if arg<0 || arg>=function_count || load64(functions+arg*32+24)!=6 {
                fail("checked callback requires a six-word Flexscript function");
            }
            store8(am_targets+arg,1);
            store64(p,1);store64(p+8,nm_token(arg));
        }else if op>=19 && op<=23 {fail("unsupported raw operation in checked ARM64 code");}
        pc=pc+16;
    }
    nm_literal_count=count;
    return at;
}
fn am_syscalls() {
    am_deny=output_size;a64_ins(0x92800000);am_ret();
    let entry=output_size;
    let other=am_case(215);am_retire();a64_patch_cond(other,output_size);
    other=am_case(93);am_svc();a64_failure();a64_patch_cond(other,output_size);
    other=am_case(94);am_svc();a64_failure();a64_patch_cond(other,output_size);
    am_io(63,ns_readers);am_io(64,ns_writers);
    am_io(206,ns_sockets);am_io(207,ns_sockets);
    am_io(210,ns_sockets);am_io(57,ns_sockets);
    if ns_sockets {
        other=am_case(25);am_descriptor(0,ns_sockets);
        am_control(3,0);am_control(4,2050);am_control(2,1);
        a64_ins(arm64_word_branch(am_deny-output_size,0));
        a64_patch_cond(other,output_size);
        other=am_case(73);
        am_ppoll_begin();am_descriptor(9,ns_sockets);am_ppoll_end();
        a64_patch_cond(other,output_size);
    }
    if ns_clock {
        other=am_case(113);
        am_clock_code();
        a64_patch_cond(other,output_size);
    }
    if ns_random {
        other=am_case(278);
        am_random_code();
        a64_patch_cond(other,output_size);
    }
    a64_ins(arm64_word_branch(am_deny-output_size,0));
    return entry;
}

fn am_runtime(failure) {
    am_failure=failure;
    let at=am_prepare();
    let n=am_length(ns_table_count(ns_readers),ns_table_count(ns_writers),ns_table_count(ns_sockets));
    let filter=vm_allocate(n*8);
    if n<=0 || filter<0 || am_filter(vm_heap+filter,ns_readers,ns_writers,ns_sockets,ns_clock,ns_random)!=n {
        fail("invalid checked ARM64 seccomp filter");
    }
    let skip=a64_branch();
    am_access_entries=alloc(32);
    if am_access_entries<=0 {fail("cannot allocate ARM64 access table");}
    let i=1;
    while i<=4 {
        store64(am_access_entries+(i-1)*8,output_size);
        am_access(i);i=i+1;
    }
    let publish=output_size;am_publish();
    am_allocate=am_alloc(publish);
    am_syscall=am_syscalls();
    am_enter=output_size;am_shadow(0);
    am_leave=output_size;am_shadow(1);
    a64_patch_branch(skip,output_size,0);
    am_directory();
    am_literals(0,at,nm_literal_count,publish);
    am_args(publish);
    am_seal(filter,n);
    if output_size-failure>=1048576 {fail("ARM64 checked runtime branch exceeds range");}
    return 0;
}

// A token comparison transfers control only by a linked direct B. X30
// already holds the continuation of the caller's BL to this dispatcher.
fn am_callbacks() {
    am_dispatch=output_size;
    let i=0;
    while i<function_count {
        if load8(am_targets+i) {
            am_callback_case(i);
            a64_fix(load64(functions+i*32+16),0);
        }
        i=i+1;
    }
    a64_failure();
    return 0;
}
fn am_call(to) {
    let site=a64_branch();
    return a64_patch_branch(site,to,1);
}
fn am_builtin(kind) {
    if kind>=1 && kind<=4 {return am_call(load64(am_access_entries+(kind-1)*8));}
    if kind==5 {return am_call(am_allocate);}
    if kind!=6 && (kind<9 || kind>11) {fail("unsupported checked ARM64 builtin");}
    if kind==6 {a64_mov(8,0);}else {a64_mov(16,0);}
    let i=0;while i<6 {a64_mov(i,i+1);i=i+1;}
    if kind==6 {return am_call(am_syscall);}
    am_call(am_dispatch);
    if kind==10 {a64_ins(0x93407c00);}
    if kind==11 {a64_ins(0x2a0003e0);}
    return 0;
}
