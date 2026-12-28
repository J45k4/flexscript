// Composable register contract for a cached binary expression. Run the
// production emitter, then fetch and execute its actual instructions with the
// same decoder as the final ELF proofs. Each operand is an arbitrary word.
// A caller may retain the left operand in R11. RAX receives the source value.
import "../x86-emission.flex";
import "../word-operations.flex";
import "../../vm/word-operations.flex";
import "native-semantics/memory.flex";
import "native-semantics/checked.flex";

// A callback consumes two records plus one for a nested call.
// The emitted helpers perform the pre-decrement on leave and the
// post-increment on enter in absolute depth coordinates.
requires count==2 || count==3;
requires depth>=0 && depth<=65536-count;
requires level>=0 && level<=count;
requires leaving==0 || leaving==1;
ensures result==1;
fn ns_prove_shadow_step(depth,level,leaving,count) {
    let slot=ns_frame_slot(level,leaving);
    if slot<0 || slot>=count {return (level==0 && leaving) || (level==count && !leaving);}
    let before=depth+level;
    let id=before-leaving;
    assert id==depth+slot && id>=0 && id<65536;
    let offset=67108864+(id<<5);
    assert offset==67108864+(depth<<5)+(slot<<5);
    assert offset>=67108864 && offset+32<=69206016;
    let next=ns_frame_next(slot,leaving);
    assert next>=0 && next<=count;
    if leaving {return depth+next==before-1;}
    return depth+next==before+1;
}

fn ns_match_fetch(p) {return ns_packed8(p)==ns_fetch8(p) && ns_packed64(p)==ns_fetch64(p);}

requires writable_bytes(4096,16);
ensures result==1;
fn ns_prove_fetch(a,b) {
    store64(4096,a);store64(4104,b);
    return ns_match_fetch(4096) && ns_match_fetch(4097) &&
        ns_match_fetch(4098) && ns_match_fetch(4099) &&
        ns_match_fetch(4100) && ns_match_fetch(4101) &&
        ns_match_fetch(4102) && ns_match_fetch(4103);
}

// CMP computes a-b modulo 2^64. SF xor OF recovers signed ordering
// even on overflow. TEST has the same observed bits as CMP (a&b),0.
ensures result==1;
fn ns_prove_flags(a,b) {
    let mask=ns_cmp(a,b);
    let diff=a-b;
    let zero=diff==0;
    let sign=diff<0;
    let overflow=((a^b)&(a^diff))<0;
    let less=sign^overflow;
    let eq=ns_condition(4,mask);assert eq==zero;
    let ne=ns_condition(5,mask);assert ne==!zero;
    let lt=ns_condition(12,mask);assert lt==less;
    let ge=ns_condition(13,mask);assert ge==!less;
    let le=ns_condition(14,mask);assert le==(zero||less);
    let gt=ns_condition(15,mask);assert gt==(!zero&&!less);
    return 1;
}

fn ns_cached(op,x,y) {
    let sp=ns_sp;let bp=ns_bp;
    let bx=ns_rbx;let dx=ns_rdx;let si=ns_rsi;let di=ns_rdi;
    let r8=ns_r8;let r9=ns_r9;let r10=ns_r10;
    let r12=ns_r12;let r13=ns_r13;let r14=ns_r14;let r15=ns_r15;
    output=4096;output_size=0;output_limit=67108864;
    native_binary_cached=1;native_register_frame=1;frontend_language=0;
    native_binary(op);
    if native_binary_cached || output_size>12 {return 0;}
    ns_pc=0;ns_guard_checked=0;ns_flags= -1;
    ns_r11=x;ns_rax=y;
    if ns_step(4096,0,output_size,0,0,0)!=1 {return 0;}
    if ns_step(4096,0,output_size,0,0,0)!=1 {return 0;}
    if ns_pc<output_size && ns_step(4096,0,output_size,0,0,0)!=1 {return 0;}
    if ns_pc<output_size && ns_step(4096,0,output_size,0,0,0)!=1 {return 0;}
    if ns_pc!=output_size || ns_r11!=x || ns_sp!=sp || ns_bp!=bp {return 0;}
    if ns_rbx!=bx || ns_rdx!=dx || ns_rsi!=si || ns_rdi!=di {return 0;}
    if ns_r8!=r8 || ns_r9!=r9 || ns_r10!=r10 {return 0;}
    if ns_r12!=r12 || ns_r13!=r13 || ns_r14!=r14 || ns_r15!=r15 {return 0;}
    // IMUL stores the low product of destination and source. The cached
    // form has the right operand in the destination, unlike the usual
    // local and IR forms. State that product in encoded operand order.
    if op==42 {return ns_rax==word_binary_result(op,y,x) && ns_rax==vm_binary(op,y,x);}
    return ns_rax==word_binary_result(op,x,y) && ns_rax==vm_binary(op,x,y);
}

requires writable_bytes(4096,32);
ensures result && ns_rax==x+y;
fn ns_cached_add(x,y) {return ns_cached(43,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==x-y;
fn ns_cached_subtract(x,y) {return ns_cached(45,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==y*x;
fn ns_cached_multiply(x,y) {return ns_cached(42,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x&y);
fn ns_cached_and(x,y) {return ns_cached(38,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x|y);
fn ns_cached_or(x,y) {return ns_cached(124,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x^y);
fn ns_cached_xor(x,y) {return ns_cached(94,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x<<y);
fn ns_cached_shl(x,y) {return ns_cached(265,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x>>y);
fn ns_cached_sar(x,y) {return ns_cached(266,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x==y);
fn ns_cached_eq(x,y) {return ns_cached(259,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x!=y);
fn ns_cached_ne(x,y) {return ns_cached(260,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x<y);
fn ns_cached_lt(x,y) {return ns_cached(60,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x>=y);
fn ns_cached_ge(x,y) {return ns_cached(262,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x<=y);
fn ns_cached_le(x,y) {return ns_cached(261,x,y);}

requires writable_bytes(4096,32);
ensures result && ns_rax==(x>y);
fn ns_cached_gt(x,y) {return ns_cached(62,x,y);}

// Division uses RDX for the high word and RDI for the divisor. A
// preparation failure (-1) is distinct from rejection at IDIV (0).
// Thus the two trap cases cannot pass by failing earlier in the trace.
fn ns_emit_idiv(op,x,y) {
    output=4096;output_size=0;output_limit=67108864;
    native_binary_cached=1;native_register_frame=1;frontend_language=0;
    native_binary(op);
    if native_binary_cached || output_size!=14+3*(op==37) {return -1;}
    ns_pc=0;ns_guard_checked=0;ns_flags= -1;
    ns_r11=x;ns_rax=y;
    if ns_step(4096,0,output_size,0,0,0)!=1 {return -1;}
    if ns_step(4096,0,output_size,0,0,0)!=1 {return -1;}
    if ns_step(4096,0,output_size,0,0,0)!=1 {return -1;}
    if ns_step(4096,0,output_size,0,0,0)!=1 {return -1;}
    if ns_pc!=11 || ns_rax!=x || ns_rdx!=(x>>63) || ns_rdi!=y {return -1;}
    let divide=ns_decode(4096,ns_pc,0);
    if divide!=0xf7 || ns_dst!=7 || ns_next!=14 {return -1;}
    return ns_step(4096,0,output_size,0,0,0);
}

requires y!=0 && !(x==0x8000000000000000 && y== -1);
requires writable_bytes(4096,32);
ensures ns_r11==x && ns_rcx==x && ns_rdi==y && ns_sp==old(ns_sp) && ns_bp==old(ns_bp);
ensures ns_rbx==old(ns_rbx) && ns_r12==old(ns_r12) && ns_r13==old(ns_r13);
ensures ns_r14==old(ns_r14) && ns_r15==old(ns_r15) && ns_rsi==old(ns_rsi);
ensures ns_r8==old(ns_r8) && ns_r9==old(ns_r9) && ns_r10==old(ns_r10);
ensures result==x/y && ns_rax==result && ns_pc==output_size && ns_rdx==x%y;
fn ns_cached_divide(x,y) {
    let ok=ns_emit_idiv(47,x,y);assert ok==1;
    let interpreted=vm_binary(47,x,y);
    let folded=word_binary_result(47,x,y);
    let allowed=word_binary_can_fold(47,x,y);
    assert allowed && interpreted==folded;
    assert ns_rax==folded;
    return ns_rax;
}

requires y!=0 && !(x==0x8000000000000000 && y== -1);
requires writable_bytes(4096,32);
ensures ns_r11==x && ns_rcx==x && ns_rdi==y && ns_sp==old(ns_sp) && ns_bp==old(ns_bp);
ensures ns_rbx==old(ns_rbx) && ns_r12==old(ns_r12) && ns_r13==old(ns_r13);
ensures ns_r14==old(ns_r14) && ns_r15==old(ns_r15) && ns_rsi==old(ns_rsi);
ensures ns_r8==old(ns_r8) && ns_r9==old(ns_r9) && ns_r10==old(ns_r10);
ensures result==x%y && ns_rax==result && ns_pc==output_size && ns_rdx==x%y;
fn ns_cached_remainder(x,y) {
    let ok=ns_emit_idiv(37,x,y);assert ok==1;
    let interpreted=vm_binary(37,x,y);
    let folded=word_binary_result(37,x,y);
    let allowed=word_binary_can_fold(37,x,y);
    assert allowed && interpreted==folded;
    ok=ns_step(4096,0,output_size,0,0,0);assert ok==1;
    assert ns_rax==folded;
    return ns_rax;
}

requires writable_bytes(4096,32);
requires !y || (x==0x8000000000000000 && y== -1);
ensures result && vm_error==2 && ns_pc==14;
fn ns_cached_traps(x,y) {
    let ok=ns_emit_idiv(47,x,y);assert !ok && ns_pc==14;
    let allowed=word_binary_can_fold(47,x,y);assert !allowed;
    vm_error=0;
    let interpreted=vm_binary(47,x,y);
    assert !interpreted && vm_error==2;
    vm_error=0;
    ok=ns_emit_idiv(37,x,y);assert !ok;
    allowed=word_binary_can_fold(37,x,y);assert !allowed;
    return !vm_binary(37,x,y);
}

// Two consecutive uncached emissions. Consume y and then x while an
// arbitrary third stack word and all callee-saved registers remain live.
fn ns_stack_step() {return ns_step(4096,0,output_size,0,8216,0);}

requires writable_bytes(4096,40);
requires writable_bytes(8192,16);
requires readable_bytes(8208,8);
ensures result==(x<(y-z)) && ns_pc==17 && ns_sp== -8;
ensures ns_bp==old(ns_bp) && ns_rbx==old(ns_rbx) && ns_r11==old(ns_r11);
ensures ns_r12==old(ns_r12) && ns_r13==old(ns_r13);
ensures ns_r14==old(ns_r14) && ns_r15==old(ns_r15);
ensures load64(8208)==old(load64(8208));
fn ns_stack_composed(x,y,z) {
    output=4096;output_size=0;output_limit=67108864;
    native_binary_cached=0;native_register_frame=1;frontend_language=0;
    native_binary(45);native_binary(60);
    assert output_size==17 && native_boolean_start==11 && native_boolean_end==17;
    assert native_boolean_cc==156;
    ns_pc=0;ns_guard_checked=0;ns_flags= -1;
    ns_floor=0;ns_sp= -24;ns_rax=z;
    store64(8192,y);store64(8200,x);
    let ok=ns_stack_step();assert ok==1;
    ok=ns_stack_step();assert ok==1;
    ok=ns_stack_step();assert ok==1;
    assert ns_pc==7 && ns_sp== -16 && ns_rax==y-z;
    ok=ns_stack_step();assert ok==1;
    ok=ns_stack_step();assert ok==1;
    ok=ns_stack_step();assert ok==1;
    ok=ns_stack_step();assert ok==1;
    return ns_rax;
}
