import "program-target.flex";

// Runtime services used by a program target. Direct system calls need no
// extra module. A linked runtime supplies argv and implements syscall as
// an ordinary Flexscript call in both the IR and direct pipelines.
global runtime_module=-1;
global runtime_startup=0;
global runtime_syscall=0;

fn runtime_load() {
    if program_os!=PLATFORM_WINDOWS {return 0;}
    // SDK files take part in normal linking and output alias checks.
    // Never resolve the runtime relative to the application source.
    let file=source_library_file(up_env("FLEXSCRIPT_LIB"),"../platform/windows/runtime.flex");
    if !file {file=source_sdk_file("platform/windows","runtime.flex");}
    if !file {fail("cannot find platform/windows/runtime.flex; set FLEXSCRIPT_LIB to the SDK libs directory");}
    runtime_startup="__win_argv";runtime_syscall="__win_syscall";
    runtime_module=load_module(file);
    select_module(0);
    return 0;
}
fn runtime_entry() {
    let i=find(functions,function_count,runtime_startup,length(runtime_startup));
    if i<0 || load64(functions+i*32+24)!=0 {fail("invalid platform runtime entry");}
    return i;
}
// The startup call comes from machine code outside the source call graph.
fn program_roots(queue) {
    store64(queue,find(functions,function_count,"main",4));
    if !runtime_startup {return 1;}
    store64(queue+8,runtime_entry());return 2;
}
// Applications may override an FFI name. Calls inside the SDK runtime
// itself must still reach the platform imports.
fn runtime_foreign(name,size,count) {
    if runtime_module<0 || tx_module<runtime_module {return 0;}
    let kind=vm_ffi_kind(name,size);
    if !kind {return 0;}
    if count!=ni_arity(17,kind) {fail("wrong runtime FFI argument count");}
    if vm_mode {vm_emit(17,kind);}else {x64_foreign_call(kind);}
    return 1;
}

// VM and portable targets emit words first. Direct machine code needs
// the image prefix and entry point before emitting any application code.
fn initialize_output() {
    if vm_mode {return 0;}
    if program_cpu==CPU_X64 {return x64_initialize();}
    fail("missing direct program emitter");return 0;
}
fn resolve() {
    lowering_validate();
    if ptx_target || sass_target || hip_target || cpu_cxx_target {vm_resolve();return 0;}
    let main_index = find(functions, function_count, "main", 4);
    if main_index < 0 { fail("missing main function"); }
    let entry = functions + main_index * 32;
    let count = load64(entry + 24);
    if count != 0 && count != 2 { fail("main must take zero or two parameters"); }
    if nm_checked && vm_mode {nm_check_imports();}
    if vm_mode {vm_resolve();return 0;}
    if baremetal_target && count != 0 {fail("bare-metal main must take zero parameters");}
    return x64_resolve(entry);
}
