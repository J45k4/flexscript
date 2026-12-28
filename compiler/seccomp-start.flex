// Linux x86-64 startup. Only integer zero from each syscall is success.
// The kernel copies the filter. Restore RSP before testing its result.
fn ns_start(symbol,count) {
    // prctl(PR_SET_NO_NEW_PRIVS,1,0,0,0)
    emit(191);emit32(38);emit(190);emit32(1);
    emit(49);emit(210);                   // xor edx,edx
    emit(69);emit(49);emit(210);          // xor r10d,r10d
    emit(69);emit(49);emit(192);          // xor r8d,r8d
    emit(184);emit32(157);emit(15);emit(5);
    emit(72);emit(133);emit(192);nx_abort_if(133);

    // Form struct sock_fprog { u16 len, padding, *filter } on the stack.
    emit(72);emit(141);emit(21);nx_ref(symbol); // lea rdx,[rip+filter]
    emit(82);emit(104);emit32(count);
    emit(72);emit(137);emit(226);         // mov rdx,rsp
    emit(191);emit32(1);emit(49);emit(246);
    emit(184);emit32(317);emit(15);emit(5); // seccomp(SET_MODE_FILTER,0,rdx)
    emit(72);emit(131);emit(196);emit(16); // add rsp,16
    emit(72);emit(133);emit(192);nx_abort_if(133);
    return 0;
}
