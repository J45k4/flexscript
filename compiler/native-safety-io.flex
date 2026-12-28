// Fixed x86-64 instruction sequences shared by the checked syscall wrapper
// and its byte-level proofs. Denials precede pointer translation.
import "native-safety-core.flex";

// Each CMP RDI,imm32 / JE pair occupies 13 bytes. A match skips the
// remaining comparisons and the final five-byte jump to the denial stub.
fn nm_fd_case(fd,left) {
    let success=output_size+13*left+5;
    emit(72);emit(129);emit(255);emit32(fd);
    nm_branch(132,success);
    return 0;
}
fn nm_sysret() {emit(15);emit(5);emit(195);return 0;}

// Always issue zero-length operations with a null buffer. Otherwise the
// caller's exact RDX count must fit before Linux receives the address.
fn nm_buffer_call(span) {
    emit(72);emit(133);emit(210);               // test rdx,rdx
    nm_branch(133,output_size+6+5);             // jne nonempty
    emit(49);emit(246);nm_sysret();             // xor esi,esi; syscall; ret
    nm_call(span);nm_sysret();
    return 0;
}

// A connected descriptor grants no authority to name a peer. Check both
// peer arguments and every bit of the flag word, including its high half.
fn nm_peer_code(sending,deny) {
    emit(77);emit(133);emit(192);nm_branch(133,deny); // test r8,r8
    emit(77);emit(133);emit(201);nm_branch(133,deny); // test r9,r9
    emit(73);emit(247);emit(194);                     // test r10,imm32
    if sending {emit32(~0x4040);} // MSG_DONTWAIT | MSG_NOSIGNAL
    else {emit32(~0x162);}        // MSG_PEEK | MSG_TRUNC | MSG_DONTWAIT | MSG_WAITALL
    nm_branch(133,deny);
    return 0;
}

// Classic BPF cannot dereference a pollfd. The single-threaded wrapper
// checks one 8-byte record, including its descriptor and requested events.
fn nm_poll_begin(deny,span) {
    emit(72);emit(131);emit(254);emit(1);nm_branch(133,deny); // nfds == 1
    emit(72);emit(129);emit(250);emit32(2147483647);nm_branch(135,deny);
    emit(73);emit(137);emit(210);               // r10 = timeout
    emit(72);emit(137);emit(254);               // rsi = pollfd handle
    emit(186);emit32(8);nm_call(span);
    emit(139);emit(62);                         // edi = pollfd.fd
    return 0;
}
fn nm_poll_end(deny) {
    emit(102);emit(247);emit(70);emit(4);emit(250);emit(255); // test word [rsi+4],~5
    nm_branch(133,deny);
    emit(72);emit(137);emit(247);               // rdi = translated pollfd
    emit(190);emit32(1);                        // esi = nfds
    emit(76);emit(137);emit(210);nm_sysret();   // rdx = timeout
    return 0;
}

fn nm_clock_code(deny,span) {
    emit(72);emit(131);emit(255);emit(1);nm_branch(135,deny); // realtime or monotonic
    emit(186);emit32(16);nm_call(span);nm_sysret();
    return 0;
}
fn nm_random_code(deny,span) {
    emit(72);emit(131);emit(250);emit(1);nm_branch(135,deny); // flags 0 or GRND_NONBLOCK
    emit(82);                                   // save flags
    emit(72);emit(137);emit(242);               // rdx = count
    emit(72);emit(137);emit(254);               // rsi = handle
    emit(72);emit(133);emit(210);
    nm_branch(133,output_size+6+7);             // jne nonempty
    emit(49);emit(246);nm_jump(output_size+5+5); // null buffer, skip call
    nm_call(span);
    emit(72);emit(137);emit(247);               // rdi = buffer
    emit(72);emit(137);emit(214);               // rsi = count
    emit(90);nm_sysret();                       // restore flags
    return 0;
}
