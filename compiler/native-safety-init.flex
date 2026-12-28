// Initial objects are the only mappings that do not originate in alloc.
// Their byte counts are untagged so the checked release path rejects them.
import "native-safety-core.flex";

fn nm_start_directory() {
    emit(190);emit32(nm_metadata_size());nm_mmap();
    emit(72);emit(133);emit(192);nx_abort_if(142); // test rax,rax; jle failure
    emit(72);emit(137);emit(5);nx_ref(nm_directory);
    return 0;
}

// R12 advances through the table or argv, R13 counts remaining entries.
// nm_publish_code preserves these registers and the data base in RBX.
fn nm_next_object(loop) {
    emit(73);emit(131);emit(196);emit(8);          // add r12,8
    emit(73);emit(255);emit(205);nm_branch(133,loop); // dec r13; jne
    return 0;
}
fn nm_start_literals(base,at,count,publish) {
    emit(72);emit(141);emit(29);nx_ref(base);     // lea rbx,[rip+data]
    emit(76);emit(139);emit(37);nx_ref(at);
    emit(73);emit(1);emit(220);                   // add r12,rbx
    emit(76);emit(139);emit(45);nx_ref(count);
    emit(77);emit(133);emit(237);let empty=jump(132);
    let loop=output_size;
    emit(65);emit(139);emit(60);emit(36);          // mov edi,[r12]
    emit(72);emit(1);emit(223);                    // add rdi,rbx
    emit(65);emit(139);emit(116);emit(36);emit(4); // mov esi,[r12+4]
    nm_call(publish);
    nm_next_object(loop);
    patch_jump(empty);
    return 0;
}
fn nm_start_argv(argv,publish) {
    emit(76);emit(139);emit(44);emit(36);          // mov r13,[rsp] (argc)
    emit(76);emit(141);emit(100);emit(36);emit(8); // lea r12,[rsp+8]
    emit(73);emit(129);emit(253);emit32(nm_limit());nx_abort_if(131);
    emit(76);emit(137);emit(231);                  // mov rdi,r12
    emit(74);emit(141);emit(52);emit(237);emit32(8); // lea rsi,[r13*8+8]
    nm_call(publish);
    emit(72);emit(137);emit(5);nx_ref(argv);       // save the vector handle
    emit(77);emit(133);emit(237);let empty=jump(132);
    let loop=output_size;
    emit(73);emit(139);emit(60);emit(36);          // mov rdi,[r12]
    emit(49);emit(246);                            // xor esi,esi
    let scan=output_size;
    emit(72);emit(255);emit(198);                  // inc rsi (include the NUL)
    emit(128);emit(124);emit(55);emit(255);emit(0); // cmp byte [rdi+rsi-1],0
    nm_branch(133,scan);
    nm_call(publish);
    emit(73);emit(137);emit(4);emit(36);           // mov [r12],rax
    nm_next_object(loop);
    patch_jump(empty);
    return 0;
}
