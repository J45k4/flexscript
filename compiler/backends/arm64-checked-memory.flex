// Linux AArch64 checked ABI. X19 holds the mapping base for the lifetime
// of the process. Slot zero is permanently null. Its second word stores
// two little-endian u32 counters, next at +8 and shadow depth at +12.
// X9-X13 are private helper scratch. No helper touches X18 or X20-X28.
import "../../lib/arm64-code.flex";
import "../native-safety-objects.flex";

global am_failure=0;

fn am_bcond(condition,to) {
    // All such branches are within the bounded runtime prefix. The final
    // prefix length is checked before emitting any application functions.
    return a64_ins(arm64_word_cond(to-output_size,condition));
}
fn am_fault(condition) {return am_bcond(condition,am_failure);}
fn am_compare(left,right) {return a64_ins(arm64_word_cmp(left,right));}
fn am_imm(reg,value) {return a64_ins(arm64_word_movz(reg,value));}
fn am_wide(reg,value) {
    am_imm(reg,value);return a64_ins(arm64_word_movk(reg,value>>16,16));
}
fn am_cmp_imm(reg,value) {return a64_ins(0xf100001f|(value<<10)|(reg<<5));}
fn am_add(dst,base,index,shift) {
    return a64_ins(arm64_word_rr(0x8b000000|(shift<<10),dst,base,index));
}
fn am_xy(store,reg,base,offset) {
    return a64_ins(arm64_word_mem(store,reg,base,offset));
}
fn am_word(store,reg,base,offset) {
    let op=0xb9400000;if store {op=0xb9000000;}
    return a64_ins(op|((offset/4)<<10)|(base<<5)|reg);
}
fn am_ret() {return a64_ins(0xd65f03c0);}
fn am_svc() {return a64_ins(0xd4000001);}

// Replace one handle with its translated address. A caller passes distinct
// low registers for the handle and the unsigned byte width. On success
// X12 names the record, X13 is the mapped base and X11 is the offset.
fn am_span(handle,width) {
    a64_ins(0xd368fc09|(handle<<5));             // LSR x9,handle,#40
    am_word(0,10,19,8);
    am_compare(9,10);am_fault(2);                // unsigned ID >= next
    am_add(12,19,9,4);
    am_xy(0,13,12,0);am_compare(13,31);am_fault(0);
    am_word(0,10,12,8);                         // zero-extended length
    a64_ins(0xd3409c0b|(handle<<5));            // UBFX x11,handle,#0,#40
    a64_ins(0xeb0b014a);am_fault(3);            // SUBS x10,x10,x11; B.LO
    am_compare(10,width);am_fault(3);
    return am_add(handle,13,11,0);
}
fn am_access(kind) {
    if kind==1 || kind==3 {am_imm(2,1);}else {am_imm(2,8);}
    am_span(0,2);
    if kind==1 {a64_ins(0x39400000);}           // LDRB w0,[x0]
    else if kind==2 {am_xy(0,0,0,0);}
    else {
        if kind==3 {a64_ins(0x39000001);}       // STRB w1,[x0]
        else {am_xy(1,1,0,0);}
        a64_ins(arm64_word_mov(0,1));           // preserve full store value
    }
    return am_ret();
}

// Publish X0 = mapped base, X1 = length and kind. Preserve X14-X17, used
// as loop state by the startup code. Never recycle previously issued IDs.
fn am_publish() {
    am_word(0,9,19,8);am_wide(10,nm_limit());
    am_compare(9,10);am_fault(2);
    am_add(12,19,9,4);
    am_xy(1,0,12,0);am_xy(1,1,12,8);
    a64_ins(0xd3585d20);                        // LSL x0,x9,#40
    a64_ins(0x91000529);am_word(1,9,19,8);      // ADD x9,x9,#1
    return am_ret();
}

// X1 is the length. The remaining arguments are exactly the private,
// anonymous, read/write mapping accepted by the kernel filter.
fn am_mmap() {
    am_imm(0,0);am_imm(2,3);am_imm(3,34);
    a64_ins(0x92800004);                         // MOVN x4,0 (-1)
    am_imm(5,0);am_imm(8,222);return am_svc();
}
fn am_alloc(publish) {
    let invalid=output_size;
    a64_ins(0x928002a0);am_ret();                // -EINVAL
    let exhausted=output_size;
    a64_ins(0x92800160);                         // -ENOMEM
    let error=output_size;am_ret();
    let entry=output_size;
    am_compare(0,31);am_bcond(0,invalid);
    a64_ins(0xd360fc09);                         // LSR x9,x0,#32
    am_compare(9,31);am_bcond(1,invalid);
    am_word(0,9,19,8);am_wide(10,nm_limit());am_compare(9,10);am_bcond(2,exhausted);
    a64_ins(arm64_word_mov(1,0));am_mmap();
    am_compare(0,31);am_bcond(11,error);am_fault(0);
    a64_ins(arm64_word_movk(1,1,32));            // bit 32 tags a heap object
    a64_ins(arm64_word_branch(publish-output_size,0));
    return entry;
}
fn am_retire() {
    am_span(0,1);
    am_compare(0,13);am_fault(1);               // must start at the base
    am_xy(0,10,12,8);
    a64_ins(arm64_word_mov(9,1));
    a64_ins(arm64_word_movk(9,1,32));
    am_compare(9,10);am_fault(1);               // original length and heap tag
    am_svc();                                   // X8 still holds munmap (215)
    am_compare(0,31);am_fault(1);
    am_xy(1,31,12,0);return am_ret();            // retire only after success
}

// BL saves the helper's return in X30. The protected return belongs to
// the caller of the guest function, already saved at [X29+8].
fn am_shadow_field(leaving,reg,offset) {
    if leaving {
        am_xy(0,12,10,offset);am_compare(reg,12);am_fault(1);
    }else {am_xy(1,reg,10,offset);}
    return 0;
}
fn am_shadow(leaving) {
    am_word(0,9,19,12);
    if leaving {a64_ins(0xd1000529);}             // SUB x9,x9,#1
    am_wide(10,nm_frames());am_compare(9,10);am_fault(2);
    am_wide(10,nm_limit()*16);
    am_add(10,19,10,0);am_add(10,10,9,5);
    am_shadow_field(leaving,29,0);
    am_xy(0,11,29,0);am_shadow_field(leaving,11,8);
    am_xy(0,11,29,8);am_shadow_field(leaving,11,16);
    if !leaving {a64_ins(0x91000529);}           // ADD x9,x9,#1
    am_word(1,9,19,12);return am_ret();
}
