// Feed the production word encoder into the linked-image decoder. X1 holds
// the left operand, X0 the right. Every ordinary operation must advance the
// PC to the exact end of the emission and agree with both language engines.
import "../../backends/arm64-operations.flex";
import "../arm64-instructions.flex";
import "../../word-operations.flex";
import "../../../vm/word-operations.flex";
import "machine.flex";

fn ae_word(p) {return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);}

fn ae_emit_operation(op,x,y) {
    output_size=4096;
    let error=a64_binary(op);
    if error || output_size<=4096 || output_size>4160 {return -1;}
    ae_x1=x;ae_x0=y;ae_pc=4096;
    vm_error=0;
    return ae_step(0,4096,output_size,0,0,0,0);
}
fn ae_operation(op,x,y) {
    let status=ae_emit_operation(op,x,y);
    if status!=1 || ae_pc!=output_size || ae_x1!=x {return 0;}
    let folded=word_binary_result(op,x,y);
    let interpreted=vm_binary(op,x,y);
    return ae_x0==folded && !vm_error && interpreted==folded && word_binary_can_fold(op,x,y);
}
fn ae_trap(op,x,y) {
    let status=ae_emit_operation(op,x,y);
    if status || ae_pc!=4160 || output_size!=4160 {return 0;}
    // An unknown instruction must not count as a division trap.
    let decoded=ae_decode(0,4096,output_size,0);
    let allowed=word_binary_can_fold(op,x,y);
    let interpreted=vm_binary(op,x,y);
    return decoded==op && !allowed && !interpreted && vm_error==2;
}

requires writable_bytes(4096,64);
ensures result && ae_x0==x+y;
fn ae_binary_add(x,y) {return ae_operation(43,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==x-y;
fn ae_binary_subtract(x,y) {return ae_operation(45,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==x*y;
fn ae_binary_multiply(x,y) {return ae_operation(42,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x&y);
fn ae_binary_and(x,y) {return ae_operation(38,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x|y);
fn ae_binary_or(x,y) {return ae_operation(124,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x^y);
fn ae_binary_xor(x,y) {return ae_operation(94,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x<<(y&63));
fn ae_binary_shl(x,y) {return ae_operation(265,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x>>(y&63));
fn ae_binary_sar(x,y) {return ae_operation(266,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x==y);
fn ae_binary_eq(x,y) {return ae_operation(259,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x!=y);
fn ae_binary_ne(x,y) {return ae_operation(260,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x<y);
fn ae_binary_lt(x,y) {return ae_operation(60,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x>y);
fn ae_binary_gt(x,y) {return ae_operation(62,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x<=y);
fn ae_binary_le(x,y) {return ae_operation(261,x,y);}

requires writable_bytes(4096,64);
ensures result && ae_x0==(x>=y);
fn ae_binary_ge(x,y) {return ae_operation(262,x,y);}

requires y!=0 && !(x==0x8000000000000000 && y== -1);
requires writable_bytes(4096,64);
ensures result && ae_x0==x/y;
fn ae_binary_divide(x,y) {
    let status=ae_emit_operation(47,x,y);
    assert status==1 && ae_pc==4160 && ae_x1==x;
    let folded=word_binary_result(47,x,y);assert ae_x0==folded;
    let interpreted=vm_binary(47,x,y);assert !vm_error && interpreted==folded;
    return word_binary_can_fold(47,x,y);
}

requires y!=0 && !(x==0x8000000000000000 && y== -1);
requires writable_bytes(4096,64);
ensures result && ae_x0==x%y;
fn ae_binary_remainder(x,y) {
    let status=ae_emit_operation(37,x,y);
    assert status==1 && ae_pc==4160 && ae_x1==x;
    let folded=word_binary_result(37,x,y);assert ae_x0==folded;
    let interpreted=vm_binary(37,x,y);assert !vm_error && interpreted==folded;
    return word_binary_can_fold(37,x,y);
}

requires writable_bytes(4096,64);
requires !y || (x==0x8000000000000000 && y== -1);
ensures result && vm_error==2 && ae_pc==4160;
fn ae_binary_traps(x,y) {
    let ok=ae_trap(47,x,y);assert ok;
    return ae_trap(37,x,y);
}

// MOVZ writes a new low halfword. The emitter omits a MOVK for each
// higher zero halfword. The decoder must reconstruct all 64 bits.
fn ae_read_immediate() {
    let op=ae_move(ae_word(ae_pc));
    if !op {return 0;}
    ae_x0=ae_immediate(op);ae_pc=ae_pc+4;
    return 1;
}
requires writable_bytes(4096,16);
ensures result==word && ae_pc==output_size;
fn ae_prove_constant(word) {
    output_size=4096;a64_const(0,word);
    assert output_size>=4100 && output_size<=4112;
    ae_pc=4096;
    let ok=ae_read_immediate();assert ok;
    if ae_pc<output_size {ok=ae_read_immediate();assert ok;}
    if ae_pc<output_size {ok=ae_read_immediate();assert ok;}
    if ae_pc<output_size {ok=ae_read_immediate();assert ok;}
    return ae_x0;
}
