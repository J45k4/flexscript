import "../../lib/arm64-code.flex";
import "arm64-layout.flex";

// Abort the entire thread group without using the stack. Trap if exit_group
// itself returns. Keep this inline in epilogues, even beyond B's 128 MiB reach.
fn a64_failure() {
    a64_ins(arm64_word_movz(0,127));a64_ins(arm64_word_movz(8,94));
    a64_ins(0xd4000001);a64_ins(0xd4200000);return 0;
}
fn a64_start() {
    let failure=output_size;a64_failure();
    let entry=output_size;
    a64_static(9,-1);
    a64_ins(arm64_word_mov(0,9));a64_ins(arm64_word_movz(1,8));
    a64_ins(arm64_word_movz(2,0));a64_ins(arm64_word_movz(8,278));
    a64_ins(0xd4000001); // getrandom(guard,8,0)
    a64_ins(0xb100101f); // CMN x0,#4
    a64_ins(arm64_word_cond(entry-output_size,0)); // retry only -EINTR
    a64_ins(0xf100201f); // CMP x0,#8
    a64_ins(arm64_word_cond(failure-output_size,1));
    a64_ins(arm64_word_mem(0,10,9,0));
    a64_ins(arm64_word_cmp(10,31)); // reject a zero guard
    a64_ins(arm64_word_cond(failure-output_size,0));
    a64_ins(arm64_word_mov(0,9));a64_ins(0xd2a00021); // MOV x1,#65536
    a64_ins(arm64_word_movz(2,1));a64_ins(arm64_word_movz(8,226));
    a64_ins(0xd4000001); // mprotect(guard,65536,PROT_READ)
    a64_ins(arm64_word_cmp(0,31));
    a64_ins(arm64_word_cond(failure-output_size,1));
    // Only now expose the untouched kernel argc and argv to main.
    a64_ins(arm64_word_mem(0,0,31,0));a64_ins(0x910023e1); // ADD x1,sp,#8
    return entry;
}

// Frame, argument and word-I/O sizes fit in 32 bits even at the IR limit.
fn a64_stack(bytes,release) {
    if !bytes {return 0;}
    a64_ins(arm64_word_movz(9,bytes));
    if bytes>65535 {a64_ins(arm64_word_movk(9,bytes>>16,16));}
    // ADD/SUB extended register accepts SP, unlike the shifted-register form.
    let op=0xcb2063ff;if release {op=0x8b2063ff;}
    return a64_ins(op|(9<<16));
}
fn a64_load_guard() {
    a64_static(9,-1);
    return a64_ins(arm64_word_mem(0,9,9,0));
}
fn a64_prologue(slots,object) {
    a64_ins(0xa9bf7bfd);a64_ins(0x910003fd); // save FP/LR, MOV x29,sp
    a64_stack(a64_frame_bytes(slots,object),0);
    if !object {
        a64_load_guard();a64_ins(0xf81f83a9); // STUR x9,[x29,#-8]
    }
    return 0;
}
fn a64_return(object) {
    if !object {
        // Compare before restoring either saved register. Only x9/x10 and
        // flags are clobbered along the success path, keeping x0 intact.
        a64_load_guard();a64_ins(0xf85f83aa); // LDUR x10,[x29,#-8]
        a64_ins(arm64_word_cmp(10,9));
        a64_ins(arm64_word_cond(20,0)); // B.EQ past the failure sequence
        a64_failure();
    }
    a64_ins(0x910003bf); // MOV sp,x29
    a64_ins(0xa8c17bfd); // LDP x29,x30,[sp],#16
    a64_ins(0xd65f03c0);return 0;
}
