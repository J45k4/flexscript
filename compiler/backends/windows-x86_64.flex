// Native Windows x64 console programs. Internal Flexscript calls keep the
// word stack ABI. Only imports and callbacks cross the Win64 boundary.
import "windows-image.flex";
import "../../lib/platform/host.flex";

global win_target=0;
global win_host=0;
global win_runtime_module=-1;
global win_argv_call=0;
global win_alloc_address=0;
global win_words_address=0;

fn win_absolute(path) {
    let c=load8(path)|32;
    return c>=97 && c<=122 && load8(path+1)==58 && (load8(path+2)==47 || load8(path+2)==92);
}
fn win_slashes(path) {
    let i=0;
    while load8(path+i) {
        if load8(path+i)==92 {store8(path+i,47);}
        i=i+1;
    }
    return path;
}
fn win_detect_host() {
    win_host=platform_windows();
    return win_host;
}
fn win_load_runtime() {
    // Use the SDK, never a path relative to the program being compiled.
    // The runtime participates in normal linking and output alias checks.
    let file=source_library_file(up_env("FLEXSCRIPT_LIB"),"../platform/windows/runtime.flex");
    if !file {file=source_sdk_file("platform/windows","runtime.flex");}
    if !file {fail("cannot find platform/windows/runtime.flex; set FLEXSCRIPT_LIB to the SDK libs directory");}
    win_runtime_module=load_module(file);
    select_module(0);
    return 0;
}
fn win_argv_index() {
    let i=find(functions,function_count,"__win_argv",10);
    if i<0 || load64(functions+i*32+24)!=0 {fail("invalid Windows runtime entry");}
    return i;
}
fn win_api(index) {
    bm_hex("FF 15");nx_ref(pe_iat(index));return 0;
}
fn win_exit() {
    // No return path. Also safe from a guard failure at arbitrary depth.
    bm_hex("48 83 E4 F0 48 83 EC 20");
    win_api(0);bm_hex("0F 0B");return 0;
}
fn win_initialize() {
    nx_begin();pe_imports();
    nx_failure=output_size;
    emit(185);emit32(127);win_exit();
    nx_entry=output_size;
    // Align and reserve home space, plus an old-protection DWORD.
    bm_hex("48 83 E4 F0 48 83 EC 30");
    // BCryptGenRandom(NULL, &guard, 8, BCRYPT_USE_SYSTEM_PREFERRED_RNG).
    bm_hex("31 C9 48 8D 15");nx_ref(-1);
    bm_hex("41 B8 08 00 00 00 41 B9 02 00 00 00");win_api(5);
    bm_hex("85 C0");nx_abort_if(133);
    bm_hex("48 8D 0D");nx_ref(-1);
    bm_hex("48 83 39 00");nx_abort_if(132);
    // VirtualProtect(&guard, 4096, PAGE_READONLY, &old).
    bm_hex("BA 00 10 00 00 41 B8 02 00 00 00 4C 8D 4C 24 20");win_api(4);
    bm_hex("85 C0");nx_abort_if(132);
    bm_hex("C7 44 24 20 80 1F 00 00 0F AE 54 24 20"); // MXCSR
    emit(232);win_argv_call=output_size;emit32(0);
    test_rax();nx_abort_if(142);
    bm_hex("FF 30 48 83 C0 08 50"); // push argc, argv
    emit(232);native_main_call=output_size;emit32(0);
    bm_hex("89 C1");win_exit();

    // alloc(n) returns zero-filled bytes or a negative error, never NULL.
    win_alloc_address=output_size;
    nx_prologue();
    bm_hex("48 8B 55 10 48 85 D2");let invalid=jump(142);
    bm_hex("48 83 E4 F0 48 83 EC 20 31 C9");
    bm_hex("41 B8 00 30 00 00 41 B9 04 00 00 00");win_api(3);
    test_rax();let ok=jump(133);
    immediate(-12);nx_return();
    patch_jump(invalid);immediate(-22);patch_jump(ok);nx_return();

    // The runtime must still be able to call Win32 when an application
    // defines its own function named ffi_open, ffi_call, etc.
    let kind=0;
    while kind<5 {
        store64(ffi_entries+kind*8,output_size);
        win_ffi(kind);kind=kind+1;
    }
    // The SDK's long-call adapter takes a descriptor via native_call1.
    // Place it in the RX section instead of generating code at run time.
    win_words_address=output_size;
    bm_hex("49 89 CA 48 83 EC 68"); // r10=rcx, align and reserve 32+64 bytes
    let i=4;
    while i<12 {
        bm_hex("49 8B 42");emit(8+i*8);  // rax = descriptor[i+1]
        bm_hex("48 89 44 24");emit(i*8); // stack slots after shadow space
        i=i+1;
    }
    bm_hex("49 8B 4A 08 49 8B 52 10 4D 8B 42 18 4D 8B 4A 20");
    bm_hex("41 FF 12 48 83 C4 68 C3");
    return 0;
}
fn win_foreign_call(kind) {
    let target=load64(ffi_entries+(kind-7)*8);
    native_temp_epoch=native_temp_epoch+1;native_reg_spill(1);
    emit(232);emit32(nx_disp(output_size,target));
    native_stack_drop(ni_arity(17,kind)*8);native_reg_spill(0);
    return 0;
}
fn win_finish() {
    let entry=load64(functions+win_argv_index()*32+16);
    patch32(win_argv_call,nx_disp(win_argv_call,entry));
    return pe_finish();
}
fn win_probe(bytes) {
    // Touch every intervening stack page before a large frame can jump
    // over the Windows guard page. The final replay knows the exact size.
    let distance=4096;
    while distance<=bytes {
        bm_hex("F6 84 24");emit32(-distance);emit(0);
        distance=distance+4096;
    }
    return 0;
}
fn win_ffi(kind) {
    nx_prologue();
    bm_hex("48 83 E4 F0 48 83 EC 40");
    if kind==0 {ffi_argument(1,16);win_api(1);} // LoadLibraryA
    else if kind==1 {ffi_argument(1,24);ffi_argument(2,16);win_api(2);} // GetProcAddress
    else {
        // RCX, RDX, R8, R9, then two words above the 32-byte home area.
        // Zero optional tail arguments for CreateFileW and WideCharToMultiByte.
        ffi_argument(1,56);ffi_argument(2,48);ffi_argument(8,40);ffi_argument(9,32);
        bm_hex("48 8B 45 18 48 89 44 24 20 48 8B 45 10 48 89 44 24 28");
        bm_hex("31 C0 48 89 44 24 30 48 89 44 24 38 FF 55 40");
        if kind==3 {bm_hex("48 98");}
        if kind==4 {bm_hex("89 C0");}
    }
    nx_return();return 0;
}
