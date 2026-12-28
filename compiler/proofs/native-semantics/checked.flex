import "machine.flex";

// Optional --native-safety checked ABI. Check the linked helpers, including
// their private directory/depth references and all exit_group(127) edges.
// Consecutive rows start at the incoming depth. The callback and the
// subject use two rows. A nested call can consume a third.
global ns_height=0;
global ns_incoming=0;
global ns_level=0;
global ns_depth_ok=0;
global ns_rows=0;
global ns_leave_pc=0;
global ns_bias=0;

// ns_prove_shadow_step relates these relative slots to the actual
// depth and byte address for every legal entry depth and transition.
fn ns_frame_slot(level,leaving) {return level-leaving;}
fn ns_frame_next(slot,leaving) {return slot+1-leaving;}

fn ns_rel(code,p) {return p+4+ns_i32(ns_fetch64(code+p));}
fn ns_token(code,site) {
    if ns_fetch8(code+site)!=184 {return -1;} // MOV EAX,imm32
    return ns_fetch64(code+site+1)&0xffffffff;
}
fn ns_abort(code,p,cc) {
    return ns_fetch8(code+p)==15 && ns_fetch8(code+p+1)==cc && ns_rel(code,p+2)==4096;
}
fn ns_shadow_bytes(code,pc,data,leaving) {
    if (ns_fetch64(code+pc)&0xffffff)!=0x0d8b48 || ns_rel(code,pc+3)!=data+24 {return 0;}
    let c=pc+7;
    if leaving {
        if (ns_fetch64(code+c)&0xffffffff)!=0x01e98348 {return 0;}
        c=c+4;
    }
    // CMP RCX,65536 / JAE, SHL RCX,5, ADD RCX,[directory], ADD RCX,64 MiB.
    if (ns_fetch64(code+c)&0xffffffffffffff)!=0x00010000f98148 || !ns_abort(code,c+7,131) {return 0;}
    if (ns_fetch64(code+c+13)&0xffffffffffffff)!=0x0d034805e1c148 || ns_rel(code,c+20)!=data+8 {return 0;}
    if (ns_fetch64(code+c+24)&0xffffffffffffff)!=0x04000000c18148 {return 0;}
    let s=c+31;
    if leaving {
        if (ns_fetch64(code+s)&0xffffff)!=0x293b48 || !ns_abort(code,s+3,133) {return 0;}
        if ns_fetch64(code+s+9)!=0x08513b4800558b48 || !ns_abort(code,s+17,133) {return 0;}
        if ns_fetch64(code+s+23)!=0x10513b4808558b48 || !ns_abort(code,s+31,133) {return 0;}
        if (ns_fetch64(code+s+37)&0xffffff)!=0x0dff48 {return 0;}
        s=s+40;
    } else {
        if (ns_fetch64(code+s)&0xffffff)!=0x298948 {return 0;}
        if ns_fetch64(code+s+3)!=0x0851894800558b48 || ns_fetch64(code+s+11)!=0x1051894808558b48 {return 0;}
        if (ns_fetch64(code+s+19)&0xffffff)!=0x05ff48 {return 0;}
        s=s+22;
    }
    return ns_rel(code,s)==data+24 && ns_fetch8(code+s+4)==195;
}

// Summarize the exact helper body checked above. CALL stores the absolute
// return word even when it later occupies an uninitialized local. RBP and
// RSP are normalized frame offsets. The leaf starts with arbitrary scratch
// RCX and RDX, including the values clobbered by the shadow helper.
fn ns_shadow(frame,next,leaving) {
    if ns_sp< -248 {return 0;}
    store64(frame+ns_sp-8,ns_bias+next);
    // Track the hardware's absolute depth as well as the concrete slot.
    // Every successful trace must show that all four indices agree.
    let id=ns_height-leaving;
    let slot=ns_frame_slot(ns_level,leaving);
    if slot<0 || slot>2 {return 0;}
    ns_depth_ok=ns_depth_ok & (id==ns_incoming+slot) & (id>=0) & (id<65536);
    let row=ns_rows+(slot<<5);
    let ok=1;
    if leaving {
        ok=load64(row)==ns_bp && load64(row+8)==load64(frame+ns_bp)
            && load64(row+16)==load64(frame+ns_bp+8);
        ns_height=id;
    } else {
        store64(row,ns_bp);
        store64(row+8,load64(frame+ns_bp));
        store64(row+16,load64(frame+ns_bp+8));
        ns_height=id+1;
    }
    ns_level=ns_frame_next(slot,leaving);
    return ok && load64(frame+ns_sp-8)==ns_bias+next;
}

// FF 75 disp8 pushes a word from the adapter frame. The six source words
// and the full-width callback token are already on its incoming stack.
fn ns_argument(code,pc,frame) {
    if (ns_fetch64(code+pc)&65535)!=0x75ff {return 0;}
    let off=ns_i8(ns_fetch8(code+pc+2));
    if off<16 || off>56 || (off&7) {return 0;}
    ns_sp=ns_sp-8;
    store64(frame+ns_sp,load64(frame+ns_bp+off));return 1;
}

fn ns_safe_call(code,bridge,entry,end,seal,data,frame,rows,guard,ret,depth) {
    let dispatch=bridge-17;
    if !ns_prologue(code,bridge,seal) || ns_fetch8(code+bridge+10)!=232 {return 0;}
    let enter=ns_rel(code,bridge+11);
    ns_leave_pc=ns_rel(code,bridge+60);
    if !ns_shadow_bytes(code,enter,data,0) || !ns_shadow_bytes(code,ns_leave_pc,data,1) {return 0;}
    ns_height=depth;ns_incoming=depth;ns_level=0;ns_rows=rows;ns_depth_ok=1;
    store64(frame+80,ret);store64(frame+72,ns_bp);store64(frame+64,guard);
    ns_bp=72;ns_sp=64;
    let outer=ns_shadow(frame,bridge+15,0);
    if !ns_argument(code,bridge+15,frame) || !ns_argument(code,bridge+18,frame)
        || !ns_argument(code,bridge+21,frame) || !ns_argument(code,bridge+24,frame)
        || !ns_argument(code,bridge+27,frame) || !ns_argument(code,bridge+30,frame) {return 0;}
    if (ns_fetch64(code+bridge+33)&0xffffffffff)!=0xe840458b48 || ns_rel(code,bridge+38)!=dispatch {return 0;}
    ns_rax=load64(frame+136);
    // CMP RAX,imm32 / JE subject / JMP failure. The image supplies the
    // expected token, including ordinary call sites preceding the callback.
    if (ns_fetch64(code+dispatch)&65535)!=0x3d48 || ns_rax!=ns_i32(ns_fetch64(code+dispatch+2)) {return 0;}
    if (ns_fetch64(code+dispatch+6)&65535)!=0x840f || ns_rel(code,dispatch+8)!=entry {return 0;}
    if ns_fetch8(code+dispatch+12)!=233 || ns_rel(code,dispatch+13)!=4096 {return 0;}
    let inner=ns_safe_enter(code,entry,end,seal,enter,frame,guard,bridge+42);
    return outer && inner;
}
fn ns_safe_enter(code,entry,end,seal,enter,frame,guard,continuation) {
    if entry<4096 || entry>end-19 || !ns_prologue(code,entry,seal)
        || ns_fetch8(code+entry+10)!=232 || ns_rel(code,entry+11)!=enter {return 0;}
    store64(frame+8,continuation);store64(frame,ns_bp);store64(frame-8,guard);
    ns_bp=0;ns_sp= -8;
    let inner=ns_shadow(frame,entry+15,0);
    let sub=ns_fetch64(code+entry+15)&0xffffff;
    let size=ns_i8(ns_fetch8(code+entry+18));ns_pc=entry+19;
    if sub==0xec8148 {size=ns_i32(ns_fetch64(code+entry+18));ns_pc=entry+22;}
    else if sub!=0xec8348 {return 0;}
    if ns_pc>end || size<0 || size>248 || (size&7) {return 0;}
    ns_sp=ns_sp-size;ns_floor=ns_sp;ns_flags= -1;ns_guard_checked=0;
    return inner;
}

fn ns_checked_step(code,first,end,seal,frame,guard,level) {
    if ns_guard_checked && ns_level==level {
        if ns_pc<first || ns_pc>end-5 || ns_fetch8(code+ns_pc)!=232 {return 0;}
        if ns_rel(code,ns_pc+1)!=ns_leave_pc {return 0;}
        ns_pc=ns_pc+5;
        return ns_shadow(frame,ns_pc,1);
    }
    return ns_step(code,first,end,seal,frame,guard);
}
fn ns_safe_step(code,first,end,seal,frame,guard) {
    return ns_checked_step(code,first,end,seal,frame,guard,2);
}

fn ns_safe_resume(code,bridge,seal,frame,guard) {
    if ns_pc!=bridge+42 || ns_bp!=72 || ns_sp!=16 || ns_level!=1 {return 0;}
    if ns_decode(code,ns_pc,seal)!=0x3b || ns_next!=bridge+59 {return 0;}
    if load64(frame+64)!=guard || ns_fetch8(code+bridge+59)!=232 || ns_rel(code,bridge+60)!=ns_leave_pc {return 0;}
    let restored=ns_shadow(frame,bridge+64,1);
    if ns_decode(code,bridge+64,seal)!=0xc9 {return 0;}
    ns_bp=load64(frame+72);ns_pc=load64(frame+80);ns_sp=88;
    return restored && !ns_level;
}
