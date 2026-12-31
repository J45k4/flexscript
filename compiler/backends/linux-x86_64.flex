// Linux process entry, exit and system services for x86-64.
fn linux_x64_start() {
    nx_start();
    if nm_checked {nm_start();}
    // Establish round-to-nearest, gradual underflow and masked FP exceptions.
    emit(104);emit32(8064);emit(15);emit(174);emit(20);emit(36);emit(72);emit(131);emit(196);emit(8);
    emit(233);nx_dispatch=output_size;emit32(0); // dynamic startup replaces fall-through
    emit(72); emit(139); emit(4); emit(36); emit(80);
    if nm_checked {emit(255);emit(53);nx_ref(nm_argv);}
    else {emit(72); emit(141); emit(68); emit(36); emit(16); emit(80);}
    emit(232); native_main_call=output_size; emit32(0);
    emit(72); emit(131); emit(196); emit(16);
    word_io_exit();
    emit(72); emit(137); emit(199);
    emit(184); emit32(60); emit(15); emit(5);
    return 0;
}

fn linux_x64_alloc() {
    emit(94); // size -> rsi
    emit(49); emit(255); // rdi = 0
    emit(186); emit32(3); // rdx = PROT_READ | PROT_WRITE
    emit(65); emit(186); emit32(34); // r10 = MAP_PRIVATE | MAP_ANONYMOUS
    emit(73); emit(184); emit64(-1); // r8 = fd
    emit(69); emit(49); emit(201); // r9 = 0
    emit(184); emit32(9);
    emit(15); emit(5);
    return 0;
}
fn linux_x64_syscall() {
    emit(65); emit(89); emit(65); emit(88); emit(65); emit(90);
    emit(90); emit(94); emit(95); emit(88);
    emit(15); emit(5);
    return 0;
}
fn ffi_finish(main_address) {
    // C runtime startup initializes environ, TLS and libc before calling our
    // stack-ABI main, and returns through libc for orderly library cleanup.
    let main_bridge=output_size;
    nx_prologue();emit(87);emit(86);
    emit(232);emit32(nx_disp(output_size,main_address));
    word_io_exit();
    nx_return();
    patch32(nx_dispatch,nx_disp(nx_dispatch,output_size));
    emit(49);emit(237);emit(73);emit(137);emit(209); // rbp=0, r9=rtld_fini
    emit(94);emit(72);emit(137);emit(226); // argc -> rsi, argv -> rdx
    emit(72);emit(131);emit(228);emit(240);emit(80);emit(84);
    emit(69);emit(49);emit(192);emit(49);emit(201);
    emit(72);emit(141);emit(61);emit32(nx_disp(output_size,main_bridge));
    ffi_indirect(2);emit(244);
    return 0;
}
