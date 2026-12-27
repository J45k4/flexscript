import "probe.flex";

fn main(argc,argv) {
    // Snapshot the three GLOB_DAT slots before the first user FFI call.
    // The runner independently checks their relocation records on disk.
    let phdr=probe_aux(argc,argv,3);
    h_assert(phdr>64 && probe_aux(argc,argv,5)==8,"missing PIE program headers");
    let got=phdr-64+load64(phdr+5*56+16)+256;
    let open=load64(got);
    let sym=load64(got+8);
    let start=load64(got+16);
    h_assert(open && sym && start,"unresolved GOT slot at main");

    let libc=ffi_open("libc.so.6");
    h_assert(libc,"ffi_open failed");
    let pid=ffi_symbol(libc,"getpid");
    h_assert(pid && ffi_call_i32(pid,0,0,0,0,0,0)==syscall(39,0,0,0,0,0,0),"FFI getpid mismatch");
    h_assert(open==ffi_symbol(libc,"dlopen") && sym==ffi_symbol(libc,"dlsym") &&
        start==ffi_symbol(libc,"__libc_start_main"),"unexpected eager GOT bindings");
    h_assert(open==load64(got) && sym==load64(got+8) && start==load64(got+16),"GOT changed during FFI");
    return probe(argc,argv);
}
