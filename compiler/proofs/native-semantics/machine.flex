import "decode.flex";

// Only data registers can be operands. RSP is an offset relative to the
// established frame, so neither the stack's absolute address nor the load
// bias can enter the arithmetic. RBP may only be set by entry and LEAVE.
// Uninitialized registers and unused stack words stay arbitrary in proofs.
global ns_rax=0;
global ns_rcx=0;
global ns_rdx=0;
global ns_rbx=0;
global ns_rsi=0;
global ns_rdi=0;
global ns_r8=0;
global ns_r9=0;
global ns_r10=0;
global ns_r11=0;
global ns_r12=0;
global ns_r13=0;
global ns_r14=0;
global ns_r15=0;
global ns_bp=0;
global ns_sp=0;
global ns_floor=0;
global ns_pc=0;
global ns_flags=0;
global ns_guard_checked=0;

fn ns_get(r) {
    if !r {return ns_rax;}if r==1 {return ns_rcx;}
    if r==2 {return ns_rdx;}if r==3 {return ns_rbx;}
    if r==6 {return ns_rsi;}if r==7 {return ns_rdi;}
    if r==8 {return ns_r8;}if r==9 {return ns_r9;}
    if r==10 {return ns_r10;}if r==11 {return ns_r11;}
    if r==12 {return ns_r12;}if r==13 {return ns_r13;}
    if r==14 {return ns_r14;}return ns_r15;
}
fn ns_put(r,v) {
    if !r {ns_rax=v;}else if r==1 {ns_rcx=v;}
    else if r==2 {ns_rdx=v;}else if r==3 {ns_rbx=v;}
    else if r==6 {ns_rsi=v;}else if r==7 {ns_rdi=v;}
    else if r==8 {ns_r8=v;}else if r==9 {ns_r9=v;}
    else if r==10 {ns_r10=v;}else if r==11 {ns_r11=v;}
    else if r==12 {ns_r12=v;}else if r==13 {ns_r13=v;}
    else if r==14 {ns_r14=v;}else {ns_r15=v;}
    return 1;
}

// Keep exactly the six condition bits observable by this decoder. The
// ns_prove_flags root checks each bit against the subtraction's ZF, SF and
// OF for all word pairs. A negative sentinel rejects all other producers.
fn ns_cmp(a,b) {
    return ((a==b)<<4)|((a!=b)<<5)|((a<b)<<12)|((a>=b)<<13)|((a<=b)<<14)|((a>b)<<15);
}
fn ns_condition(cc,flags) {return (flags>>cc)&1;}

fn ns_prologue(code,entry,seal) {
    let p=code+entry;
    return (ns_fetch64(p)&0xffffffffffff)==0x35ffe5894855 && entry+10+ns_i32(ns_fetch64(p+6))==seal;
}

// PUSH RBP, MOV RBP,RSP, PUSH [RIP+disp32], SUB RSP,imm.
// frame+8 is the exact incoming return word. Arguments are stack-passed
// left to right. Reserve [-256,88) in the model, including caller words.
fn ns_enter(code,entry,end,seal,frame,guard,continuation) {
    if entry<4096 || entry>end-14 {return 0;}
    let p=code+entry;
    if !ns_prologue(code,entry,seal) {return 0;}
    let sub=ns_fetch64(p+10)&0xffffff;
    let size=ns_i8(ns_fetch8(p+13));ns_pc=entry+14;
    if sub==0xec8148 {size=ns_i32(ns_fetch64(p+13));ns_pc=entry+17;}
    else if sub!=0xec8348 {return 0;}
    if ns_pc>end || size<0 || size>248 || (size&7) {return 0;}
    store64(frame+8,continuation);store64(frame,ns_bp);
    store64(frame-8,guard);
    ns_bp=0;ns_sp= -8-size;ns_floor=ns_sp;
    ns_flags= -1;ns_guard_checked=0;
    return 1;
}

// The production native_callback trampoline saves RBP and the guard, then
// pushes RDI, RSI, RDX, RCX, R8 and R9 in that order. Bind its actual rel32
// CALL target to the verified span. The callee cannot inspect raw pointers.
fn ns_call(code,bridge,entry,end,seal,frame,guard,continuation) {
    // The driver's short JMP skips the trampoline. Its LEA must produce
    // this same callback's address, independently of the PIE load bias.
    if (ns_fetch64(code+bridge-2)&65535)!=0x2aeb {return 0;}
    if (ns_fetch64(code+bridge+42)&0xffffff)!=0x058d48 ||
        bridge+49+ns_i32(ns_fetch64(code+bridge+45))!=bridge {return 0;}
    if !ns_prologue(code,bridge,seal) {return 0;}
    if ns_fetch64(code+bridge+10)!=0x5141504151525657 || ns_fetch8(code+bridge+18)!=0xe8 {return 0;}
    let next=bridge+23;
    if next+ns_i32(ns_fetch64(code+bridge+19))!=entry {return 0;}
    store64(frame+80,continuation);store64(frame+72,ns_bp);store64(frame+64,guard);
    ns_bp=72;
    store64(frame+56,ns_rdi);store64(frame+48,ns_rsi);store64(frame+40,ns_rdx);
    store64(frame+32,ns_rcx);store64(frame+24,ns_r8);store64(frame+16,ns_r9);
    return ns_enter(code,entry,end,seal,frame,guard,next);
}

fn ns_resume(code,bridge,seal,frame,guard) {
    if ns_pc!=bridge+23 || ns_bp!=72 || ns_sp!=16 {return 0;}
    if ns_decode(code,ns_pc,seal)!=0x3b || ns_next!=bridge+40 {return 0;}
    ns_rcx=load64(frame+64);ns_flags=ns_cmp(ns_rcx,guard);
    if ns_condition(5,ns_flags) {return 0;}
    if ns_decode(code,bridge+40,seal)!=0xc9 {return 0;}
    ns_bp=load64(frame+72);ns_pc=load64(frame+80);ns_sp=88;
    return 1;
}

// Status 0 rejects the trace, 1 continues, 2 returns to the caller.
// 3 is a conditional transfer with both outcomes represented in ns_pc.
fn ns_execute(op,frame,guard) {
    ns_pc=ns_next;
    if op==0xc9 {
        if !ns_guard_checked || ns_sp!=ns_floor {return 0;}
        ns_sp=16;ns_bp=load64(frame);ns_pc=load64(frame+8);
        return 2;
    }
    if op==0x58 {
        if ns_sp>=ns_floor {return 0;}
        let v=load64(frame+ns_sp);ns_sp=ns_sp+8;
        return ns_put(ns_dst,v);
    }
    if ns_guard_checked {return 0;}
    if op==0x3b {
        ns_rcx=load64(frame-8);
        ns_flags=ns_cmp(ns_rcx,guard);
        if ns_condition(5,ns_flags) {ns_pc=4096;return 0;}
        ns_guard_checked=1;return 1;
    }
    if op==0x90 {return 1;}
    if op==0xeb {ns_pc=ns_pc+ns_imm;return 1;}
    if op>=0x70 && op<=0x7f {
        if ns_flags<0 {return 0;}
        if ns_condition(op&15,ns_flags) {ns_pc=ns_pc+ns_imm;}
        return 3;
    }
    let a=ns_get(ns_dst);
    if op==0x50 {
        if ns_sp<= -256 {return 0;}
        ns_sp=ns_sp-8;store64(frame+ns_sp,a);return 1;
    }
    if op==0x8b || op==0x289 {
        // Only aligned locals within the reserved area and incoming
        // arguments are addressable. No stores above the saved guard.
        let local=ns_imm>=ns_floor && ns_imm<= -16 && !(ns_imm&7);
        if op==0x289 {
            if !local {return 0;}
            store64(frame+ns_imm,a);return 1;
        }
        if !local && (ns_imm<16 || ns_imm>56 || (ns_imm&7)) {return 0;}
        return ns_put(ns_dst,load64(frame+ns_imm));
    }
    if op==0x8d {ns_rax=ns_rax+(ns_rcx<<ns_imm);return 1;}
    if op==0x99 {ns_rdx=ns_rax>>63;return 1;}
    if op==0xf7 {
        // IDIV uses the full RDX:RAX dividend. Restrict it to a sign
        // extension and reject both possible divide exceptions before
        // using the word quotient and remainder. Flags are undefined.
        let x=ns_rax;ns_flags= -1;
        if ns_rdx!=(x>>63) || !a || (x==0x8000000000000000 && a== -1) {return 0;}
        ns_rax=x/a;ns_rdx=x%a;return 1;
    }
    if op>=0x94 && op<=0x9f {
        if ns_flags<0 {return 0;}
        return ns_put(ns_dst,(a&-256)|ns_condition(op&15,ns_flags));
    }
    let b=ns_imm;
    if ns_src>=0 {b=ns_get(ns_src);}
    if op==0x89 {return ns_put(ns_dst,b);}
    if op==0x189 {return ns_put(ns_dst,b&0xffffffff);}
    if op==0xb6 {return ns_put(ns_dst,b&255);}
    if op==0x87 {ns_put(ns_src,a);return ns_put(ns_dst,b);}
    if op==0xf2 {return ns_put(ns_dst,~a);}
    if op==57 {ns_flags=ns_cmp(a,b);return 1;}
    if op==0x85 {ns_flags=ns_cmp(a&b,0);return 1;}
    ns_flags= -1;
    if op==1 {return ns_put(ns_dst,a+b);}
    if op==9 {return ns_put(ns_dst,a|b);}
    if op==33 {return ns_put(ns_dst,a&b);}
    if op==41 {return ns_put(ns_dst,a-b);}
    if op==49 {return ns_put(ns_dst,a^b);}
    // IMUL retains the low product. No arithmetic flags are consumed.
    if op==0xaf {return ns_put(ns_dst,a*b);}
    if op==0x69 {return ns_put(ns_dst,b*ns_imm);}
    if op==0xd4 {return ns_put(ns_dst,a<<(b&63));}
    if op==0xd5 {
        let shift=b&63;
        if !shift {return 1;}
        return ns_put(ns_dst,(a>>shift)&((1<<(64-shift))-1));
    }
    if op==0xd7 {return ns_put(ns_dst,a>>(b&63));}
    if op==0xf3 {return ns_put(ns_dst,-a);}
    return 0;
}

fn ns_step(code,first,end,seal,frame,guard) {
    if ns_pc<first || ns_pc>=end {return 0;}
    let op=ns_decode(code,ns_pc,seal);
    if !op || ns_next>end {return 0;}
    return ns_execute(op,frame,guard);
}
