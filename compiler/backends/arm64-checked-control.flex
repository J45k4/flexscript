// Full-word checks shared with the ARM64 control-flow proofs.
import "arm64-checked-memory.flex";

global am_deny=0;
fn am_reject(condition) {return am_bcond(condition,am_deny);}

fn am_fd_case(reg,fd,left) {
    // Two MOVs, CMP and B.EQ. Jump past the remaining fixed-width entries
    // and the denial branch on a full-word match.
    am_wide(15,fd);am_compare(reg,15);
    return am_bcond(0,output_size+(left-1)*16+8);
}
fn am_peer(sending) {
    am_compare(4,31);am_reject(1);
    am_compare(5,31);am_reject(1);
    if sending {am_imm(9,0x4040);}else {am_imm(9,0x162);}
    a64_ins(0x8a290069);                        // BIC x9,x3,x9
    am_compare(9,31);return am_reject(1);
}
// The only allowed successors are the following direct B and the next
// comparison. X16 is an integer token and never an indirect branch operand.
fn am_callback_case(i) {
    am_wide(9,nm_token(i));am_compare(16,9);
    return a64_ins(arm64_word_cond(8,1));
}
