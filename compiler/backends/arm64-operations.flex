// Word operations used by both Linux ABIs and Android. The verifier
// executes these same emitters with the bounded AArch64 instruction writer.
import "../../lib/arm64-code.flex";

fn a64_mov(dst,src) {return a64_ins(arm64_word_mov(dst,src));}
fn a64_part(reg,value,shift) {
    let part=(value>>shift)&65535;
    if part {a64_ins(arm64_word_movk(reg,part,shift));}
    return 0;
}
fn a64_const(reg,value) {
    a64_ins(arm64_word_movz(reg,value));
    a64_part(reg,value,16);a64_part(reg,value,32);a64_part(reg,value,48);
    return 0;
}
fn a64_rr(op,dst,left,right) {return a64_ins(arm64_word_rr(op,dst,left,right));}
fn a64_cmp(left,right) {return a64_ins(arm64_word_cmp(left,right));}
fn a64_cset(dst,condition) {return a64_ins(arm64_word_cset(dst,condition));}
fn a64_guard(condition) {
    // Skip BRK if the condition holds. AArch64 SDIV itself does not trap.
    a64_ins(0x54000040|condition);a64_ins(0xd4200000);return 0;
}

fn a64_binary(op) {
    // Left operand x1, right operand x0; all values are signed 64-bit words.
    if op==43 {a64_rr(0x8b000000,0,1,0);}
    else if op==45 {a64_rr(0xcb000000,0,1,0);}
    else if op==42 {a64_rr(0x9b007c00,0,1,0);}
    else if op==47 || op==37 {
        a64_cmp(0,31);a64_guard(1);
        a64_const(9,-1);a64_cmp(0,9);let ordinary=a64_cond(1);
        a64_const(9,-9223372036854775807-1);a64_cmp(1,9);a64_guard(1);
        a64_patch_cond(ordinary,output_size);
        a64_rr(0x9ac00c00,9,1,0); // SDIV x9,x1,x0
        if op==37 {a64_ins(0x9b008000|(0<<16)|(1<<10)|(9<<5));} // MSUB x0,x9,x0,x1
        else {a64_mov(0,9);}
    }else if op==38 {a64_rr(0x8a000000,0,1,0);}
    else if op==124 {a64_rr(0xaa000000,0,1,0);}
    else if op==94 {a64_rr(0xca000000,0,1,0);}
    else if op==265 {a64_rr(0x9ac02000,0,1,0);}
    else if op==266 {a64_rr(0x9ac02800,0,1,0);}
    else {
        let condition=0;
        if op==259 {condition=0;}else if op==260 {condition=1;}
        else if op==60 {condition=11;}else if op==62 {condition=12;}
        else if op==261 {condition=13;}else if op==262 {condition=10;}
        else {return -1;}
        a64_cmp(1,0);a64_cset(0,condition);
    }return 0;
}
