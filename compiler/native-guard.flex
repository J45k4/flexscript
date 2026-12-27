// The Linux entry and frame sequences are shared with the byte-level
// proof profiles. Only byte emission and relocation storage are external.
import "native-layout.flex";

// Every Linux frame keeps a guard at rbp-8, above locals and spills.
// The frame pointer, return address and incoming argument ABI stay intact.
fn nx_prologue() {
    emit(85);emit(72);emit(137);emit(229); // push rbp; mov rbp,rsp
    if !baremetal_target {emit(255);emit(53);nx_ref(-1);} // push [rip+guard]
    return 0;
}
fn nx_abort_if(op) {
    // The target precedes every function and is outside branch relaxation.
    emit(15);emit(op);emit32(nx_disp(output_size,nx_failure));
    return 0;
}
fn nx_check() {
    if !baremetal_target {
        // rcx is caller-saved. Leave the return word in rax unchanged.
        emit(0x48);emit(0x8B);emit(0x4D);emit(0xF8);
        emit(0x48);emit(0x3B);emit(0x0D);nx_ref(-1);nx_abort_if(133);
    }
    return 0;
}
fn nx_return() {nx_check();emit(201);emit(195);return 0;}

fn nx_start() {
    // Do not call into Flexscript or libc on the failure path. Terminate
    // the whole thread group. UD2 also fails closed if exit_group returns.
    nx_failure=output_size;
    emit(191);emit32(127);emit(184);emit32(231);
    emit(0x0F);emit(0x05);emit(0x0F);emit(0x0B);
    nx_entry=output_size;
    emit(82); // save the dynamic loader's rtld_fini in rdx
    emit(0x48);emit(0x8D);emit(0x3D);nx_ref(-1); // lea rdi,[rip+guard]
    emit(190);emit32(8);emit(0x31);emit(0xD2);
    let retry=output_size;
    emit(184);emit32(318);emit(0x0F);emit(0x05); // getrandom(guard,8,0)
    emit(0x48);emit(0x83);emit(0xF8);emit(0xFC);
    emit(0x0F);emit(0x84);emit32(nx_disp(output_size,retry)); // EINTR
    emit(0x48);emit(0x83);emit(0xF8);emit(0x08);nx_abort_if(133);
    emit(0x48);emit(0x83);emit(0x3F);emit(0x00);nx_abort_if(132); // never use an empty guard
    emit(190);emit32(4096);emit(186);emit32(1);
    emit(184);emit32(10);emit(0x0F);emit(0x05); // mprotect(guard,4096,PROT_READ)
    emit(0x48);emit(0x85);emit(0xC0);nx_abort_if(133);emit(90); // test rax,rax; restore rdx
    return 0;
}
