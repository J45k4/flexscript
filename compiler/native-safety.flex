// Opt-in Linux x86-64 backend for single-threaded Flexscript. Guest pointers
// are integer handles. Only these private helpers turn them into addresses.
import "native-safety-io.flex";
import "native-safety-init.flex";
import "native-seccomp.flex";

global nm_checked=0;
global nm_literals=0;
global nm_literal_count=0;
global nm_static_at=0;
global nm_static_count=0;
global nm_argv=0;
global nm_span=0;
global nm_publish=0;
global nm_alloc=0;
global nm_syscall=0;
global nm_enter=0;
global nm_leave=0;
global nm_dispatch=0;

// Keep the literal data writable, including its trailing NUL. Each pool
// entry gets its own bounds even when adjacent entries share a page.
fn nm_literal(address,n) {
    let record=nm_static_range(address,n,nx_used,nm_literal_count);
    if !record {fail("invalid checked native literal range");}
    store64(nm_literals+nm_literal_count*8,record);
    nm_literal_count=nm_literal_count+1;
    return nm_handle(nm_literal_count);
}
fn nm_finish_literals() {
    store64(nx_data+nm_static_at,nx_copy(nm_literals,nm_literal_count*8));
    store64(nx_data+nm_static_count,nm_literal_count);
    return 0;
}

// Check the complete syscall number and fd before touching a guest pointer.
// In particular, never let a truncated high word change which rule applies.
fn nm_match(nr) {bm_hex("48 3D");emit32(nr);return jump(133);}
fn nm_descriptor(nr,deny) {
    let n=ns_count(nr);let i=0;
    while i<n {
        nm_fd_case(ns_fd(nr,i),n-i);
        i=i+1;
    }
    return nm_jump(deny);
}
fn nm_io_case(nr,deny) {
    if !ns_count(nr) {return 0;}
    let other=nm_match(nr);
    nm_descriptor(nr,deny);
    if nr==3 {nm_sysret();}
    else if nr==48 {
        bm_hex("48 83 FE 02");nm_branch(135,deny); // shutdown how=0,1,2
        nm_sysret();
    }else {
        if nr==44 || nr==45 {nm_peer_code(nr==44,deny);}
        nm_buffer_call(nm_span);
    }
    patch_jump(other);
    return 0;
}
fn nm_socket_control(deny) {
    if !ns_count(72) {return 0;}
    let other=nm_match(72);
    nm_descriptor(72,deny);
    // The SSH transport sets O_NONBLOCK and FD_CLOEXEC on its socket.
    // No descriptor duplication, flag clearing or lock operations.
    bm_hex("48 83 FE 03");let different=jump(133);
    bm_hex("48 85 D2");nm_branch(133,deny);nm_sysret();
    patch_jump(different);
    bm_hex("48 83 FE 04");different=jump(133);
    bm_hex("48 81 FA");emit32(2050);nm_branch(133,deny);nm_sysret();
    patch_jump(different);
    bm_hex("48 83 FE 02");nm_branch(133,deny);
    bm_hex("48 83 FA 01");nm_branch(133,deny);nm_sysret();
    patch_jump(other);

    other=nm_match(7);
    nm_poll_begin(deny,nm_span);
    nm_descriptor(7,deny);
    nm_poll_end(deny);
    patch_jump(other);
    return 0;
}
fn nm_syscall_code() {
    // Entry uses the Linux register ABI. Unknown calls return -EPERM.
    let start=jump(233);let deny=output_size;immediate(-1);emit(195);
    patch_jump(start);
    let other=nm_match(11);
    bm_hex("48 89 F2 48 89 FE");                  // length -> rdx, handle -> rsi
    nm_call(nm_span);nm_retire_code();
    patch_jump(other);
    other=nm_match(60);bm_hex("0F 05");nm_jump(nx_failure);patch_jump(other);
    other=nm_match(231);bm_hex("0F 05");nm_jump(nx_failure);patch_jump(other);
    nm_io_case(0,deny);nm_io_case(1,deny);nm_io_case(3,deny);
    nm_io_case(44,deny);nm_io_case(45,deny);nm_io_case(48,deny);
    nm_socket_control(deny);
    if ns_count(228) {
        other=nm_match(228);nm_clock_code(deny,nm_span);patch_jump(other);
    }
    if ns_count(318) {
        other=nm_match(318);nm_random_code(deny,nm_span);patch_jump(other);
    }
    nm_jump(deny);
    return 0;
}

// Initialize by walking the compile-time literal descriptors, followed by
// the kernel-supplied argument vector. Replace raw argv pointers in place.
// The vector ends at its terminating null. Environ and auxv stay private.
fn nm_objects() {
    nm_start_directory();
    nm_start_literals(0,nm_static_at,nm_static_count,nm_publish);
    nm_start_argv(nm_argv,nm_publish);
    return 0;
}
fn nm_start() {
    if !nm_literals {
        nm_literals=alloc(nm_limit()*8);
        if nm_literals<=0 {fail("cannot allocate checked native literal table");}
    }
    nm_literal_count=0;
    nm_directory=nx_word(0);nm_next=nx_word(1);nm_depth=nx_word(0);
    nm_static_at=nx_word(0);nm_static_count=nx_word(0);nm_argv=nx_word(0);
    let start=jump(233);
    nm_span=output_size;nm_span_code();
    nm_publish=output_size;nm_publish_code();
    nm_alloc=nm_alloc_code(nm_publish);
    nm_syscall=output_size;nm_syscall_code();
    nm_enter=output_size;nm_shadow_code(0);
    nm_leave=output_size;nm_shadow_code(1);
    patch_jump(start);
    nm_objects();ns_install();
    return 0;
}

// The three emitters agree on the argument stack here. Pointer translation
// clobbers R11, so invalidate the cached binary operand even for a byte load.
fn nm_builtin(kind) {
    native_temp_epoch=native_temp_epoch+1;
    if kind>=1 && kind<=4 {return nm_access_code(kind,nm_span);}
    native_reg_spill(1);
    if kind==5 {emit(94);nm_call(nm_alloc);}
    else if kind==6 {bm_hex("41 59 41 58 41 5A 5A 5E 5F 58");nm_call(nm_syscall);}
    else {fail("unsupported checked native builtin");}
    native_reg_spill(0);
    return 0;
}

// Internal callback references use a positive sentinel beyond the output
// limit. They still participate in reachability and arity validation, and
// their call-table index rewinds naturally during branch and link replay.
fn nm_callback_site() {return 0x40000000;}
// Check the source call table before the IR optimizer drops unused code.
// As on the raw path a local function wins over the corresponding builtin.
fn nm_check_imports() {
    let i=0;
    while i<call_count {
        let site=calls+i*32;
        let name=load64(site);let size=load64(site+8);
        if (equal(name,size,"ffi_open",8) || equal(name,size,"ffi_symbol",10))
            && find(functions,function_count,name,size)<0 {
            locate_name(name);fail("dynamic FFI is unavailable with checked native safety");
        }
        i=i+1;
    }
    return 0;
}
fn nm_callback(name,size) {
    let site=calls+call_count*32;
    store64(site,name);store64(site+8,size);
    store64(site+16,nm_callback_site());store64(site+24,6);
    immediate(nm_token(call_count));call_count=call_count+1;
    return 0;
}
fn nm_callbacks() {
    nm_dispatch=output_size;
    let i=0;
    while i<call_count {
        let site=calls+i*32;
        if load64(site+16)==nm_callback_site() {
            let f=find(functions,function_count,load64(site),load64(site+8));
            if f<0 || load64(functions+f*32+24)!=6 {
                locate_name(load64(site));fail("checked callback requires a six-word Flexscript function");
            }
            nm_callback_case(i,load64(functions+f*32+16));
        }
        i=i+1;
    }
    nm_jump(nx_failure);
    return 0;
}
fn nm_adapter(kind) {
    nx_prologue();nm_call(nm_enter);
    let at=56;
    while at>=16 {bm_hex("FF 75");emit(at);at=at-8;}
    bm_hex("48 8B 45 40");nm_call(nm_dispatch);
    if kind==3 {bm_hex("48 98");}
    if kind==4 {bm_hex("89 C0");}
    nx_check();nm_call(nm_leave);emit(201);emit(195);
    return 0;
}
