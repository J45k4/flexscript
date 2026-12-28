import "arm64-checked-memory.flex";

// The runtime lives before all guest code. All internal calls here are to
// already emitted leaves inside the checked runtime prefix.
fn am_link(to) {return a64_ins(arm64_word_branch(to-output_size,1));}
fn am_directory() {
    am_wide(1,nm_metadata_size());am_mmap();
    am_compare(0,31);am_fault(13);                // nonpositive mapping
    a64_ins(arm64_word_mov(19,0));
    am_imm(9,1);am_word(1,9,19,8);               // next = 1, depth initially 0
    return 0;
}
fn am_advance(loop) {
    a64_ins(0x910021ef);                         // ADD x15,x15,#8
    a64_ins(0xf1000610);                         // SUBS x16,x16,#1
    return am_bcond(1,loop);
}
fn am_literals(base,at,count,publish) {
    if !count {return 0;}
    a64_static(10,base);a64_ins(arm64_word_mov(14,10));
    a64_static(10,at);a64_ins(arm64_word_mov(15,10));
    am_wide(16,count);
    let loop=output_size;
    am_word(0,0,15,0);am_add(0,14,0,0);
    am_word(0,1,15,4);
    am_link(publish);
    return am_advance(loop);
}
fn am_args(publish) {
    am_xy(0,16,31,0);                            // argc
    a64_ins(0x910023ef);                         // ADD x15,sp,#8
    am_wide(9,nm_limit());am_compare(16,9);am_fault(2);
    a64_ins(arm64_word_mov(0,15));
    am_imm(1,8);am_add(1,1,16,3);                // vector and null sentinel
    am_link(publish);
    a64_ins(arm64_word_mov(17,0));               // retain the vector handle
    am_compare(16,31);
    am_bcond(0,output_size+4+11*4);
    let loop=output_size;
    am_xy(0,0,15,0);am_imm(1,0);
    let scan=output_size;
    a64_ins(0x38616809);                         // LDRB w9,[x0,x1]
    a64_ins(0x91000421);                         // ADD x1,x1,#1
    am_compare(9,31);am_bcond(1,scan);
    am_link(publish);
    am_xy(1,0,15,0);                             // replace argv[i] in place
    return am_advance(loop);
}
fn am_seal(filter,n) {
    // PR_SET_NO_NEW_PRIVS, followed by SECCOMP_SET_MODE_FILTER.
    am_imm(0,38);am_imm(1,1);am_imm(2,0);am_imm(3,0);am_imm(4,0);
    am_imm(8,167);am_svc();am_compare(0,31);am_fault(1);
    a64_static(10,filter);
    a64_ins(0xd10043ff);                         // SUB sp,sp,#16
    am_imm(9,n);am_xy(1,9,31,0);am_xy(1,10,31,8);
    am_imm(0,1);am_imm(1,0);a64_ins(0x910003e2); // MOV x2,sp
    am_imm(8,277);am_svc();
    a64_ins(0x910043ff);                         // ADD sp,sp,#16
    am_compare(0,31);am_fault(1);
    // Give main the original argc and only the checked argv handle.
    am_xy(0,0,31,0);a64_ins(arm64_word_mov(1,17));
    return 0;
}
