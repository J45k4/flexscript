// Private storage for one model verification. Branches rewind the arena.
// Failure always terminates this verifier invocation without a proof result.
global mv_base=0;
global mv_cursor=0;
global mv_end=0;
global mv_fuel=0;
global mv_label=0;
global mv_line=0;
global mv_deadline=0;
global mv_next_clock=0;

fn mv_len(s) {let i=0;while load8(s+i) {i=i+1;}return i;}
fn mv_same(a,b) {
    if a==b {return 1;}
    let i=0;
    while load8(a+i)==load8(b+i) {if !load8(a+i) {return 1;}i=i+1;}
    return 0;
}
fn mv_print(s) {
    let n=mv_len(s);
    while n {
        let k=syscall(1,1,s,n,0,0,0);
        if k>0 {s=s+k;n=n-k;}
        else if k!= -4 {syscall(60,1,0,0,0,0,0);}
    }
    return 0;
}
// The first 64 bytes never belong to the arena. Diagnostics still work
// when a proof has exhausted its storage or work budget.
fn mv_decimal(n) {
    let s=mv_base+31;store8(s,0);
    if !n {return mv_print("0");}
    while n {s=s-1;store8(s,48+n%10);n=n/10;}
    return mv_print(s);
}
fn mv_fail(message) {
    mv_print("UNPROVED");
    if mv_label {mv_print(" model ");mv_print(mv_label);}
    if mv_base && mv_line {mv_print(" at line ");mv_decimal(mv_line);}
    mv_print(": ");mv_print(message);mv_print("\n");
    syscall(60,1,0,0,0,0,0);return 0;
}
fn mv_now() {
    if syscall(228,1,mv_base+32,0,0,0,0) {return mv_fail("monotonic clock unavailable");}
    return load64(mv_base+32)*1000+load64(mv_base+40)/1000000;
}
fn mv_spend(work) {
    mv_fuel=mv_fuel-work;
    if mv_fuel<0 {mv_fail("model work budget exhausted");}
    if mv_deadline && mv_fuel<=mv_next_clock {
        if mv_now()>=mv_deadline {mv_fail("model timeout");}
        mv_next_clock=mv_fuel-8192;
    }
    return 0;
}
fn mv_take(n) {
    if n<0 || n>mv_end-mv_cursor {return mv_fail("model arena exhausted");}
    let bytes=(n+7)/8*8;
    mv_spend(1+bytes/8);
    let p=mv_cursor;mv_cursor=p+bytes;return p;
}
fn mv_clear(n) {
    let p=mv_take(n);let i=0;
    while i<n {store64(p+i,0);i=i+8;}
    return p;
}
fn mv_init(budget) {
    mv_base=alloc(134217728);
    if mv_base<=0 {mv_base=0;return mv_fail("cannot allocate model arena");}
    mv_cursor=mv_base+64;mv_end=mv_base+134217728;mv_fuel=budget;
    mv_line=0;mv_label=0;mv_deadline=0;
    return 1;
}
fn mv_finish() {
    syscall(11,mv_base,mv_end-mv_base,0,0,0,0);
    mv_base=0;mv_cursor=0;mv_end=0;mv_label=0;mv_deadline=0;return 0;
}
fn mv_copy(s,n) {
    let p=mv_take(n+1);let i=0;
    while i<n {store8(p+i,load8(s+i));i=i+1;}
    store8(p+n,0);return p;
}
fn mv_pair(a,b) {
    let p=mv_take(16);store64(p,a);store64(p+8,b);return p;
}
