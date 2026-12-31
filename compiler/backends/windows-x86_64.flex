// Win32 entry point, process exit and allocation for x86-64.
import "windows-image.flex";

global win_argv_call=0;
global win_alloc_address=0;

fn win_api(index) {
    bm_hex("FF 15");nx_ref(pe_iat(index));return 0;
}
fn win_exit() {
    // No return path. Also safe from a guard failure at arbitrary depth.
    bm_hex("48 83 E4 F0 48 83 EC 20");
    win_api(0);bm_hex("0F 0B");return 0;
}
fn win_x64_start() {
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

    return 0;
}
fn win_x64_alloc() {
    emit(232);emit32(nx_disp(output_size,win_alloc_address));native_stack_drop(8);
    return 0;
}
fn win_x64_bind() {
    let entry=load64(functions+runtime_entry()*32+16);
    patch32(win_argv_call,nx_disp(win_argv_call,entry));
    return 0;
}
