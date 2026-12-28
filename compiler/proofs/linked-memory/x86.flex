import "../native-semantics/checked.flex";
import "objects.flex";

// The raw direct and legacy IR leaves use RAX for loads and RDI for
// stores. Register IR addresses through RCX and reloads the store result.
fn lm_raw_access() {
    let word=ns_fetch64(ns_pc);
    let address=0;let op=0;let width=8;let size=3;let value=ns_rax;
    if (word&0xffffff)==0x00b60f {op=1;address=ns_rax;width=1;}
    else if (word&0xffffffff)==0x00b60f40 {op=1;address=ns_rax;width=1;size=4;}
    else if (word&0xffffffff)==0x01b60f40 {op=1;address=ns_rcx;width=1;size=4;}
    else if (word&0xffffff)==0x008b48 {op=2;address=ns_rax;}
    else if (word&0xffffff)==0x018b48 {op=2;address=ns_rcx;}
    else if (word&65535)==0x0788 {op=3;address=ns_rdi;width=1;size=2;}
    else if (word&0xffffff)==0x118840 {op=3;address=ns_rcx;width=1;value=ns_rdx;}
    else if (word&0xffffff)==0x078948 {op=4;address=ns_rdi;}
    else if (word&0xffffff)==0x118948 {op=4;address=ns_rcx;value=ns_rdx;}
    else {return 0;}
    if !lm_access(op,width,value) {return 0;}
    if op<=2 {ns_rax=lm_value;}
    ns_pc=ns_pc+size;return address==20481;
}

// Read the span helper from the linked ELF at the actual CALL target.
// Verify both RIP-relative directory references and all four failure edges.
fn lm_span(pc,data) {
    if (ns_fetch64(pc)&0xffffffffffffff)!=0x28e9c148f18948 {return 0;}
    if (ns_fetch64(pc+7)&0xffffff)!=0x0d3b48 || ns_rel(0,pc+10)!=data+16 || !ns_abort(0,pc+14,131) {return 0;}
    if (ns_fetch64(pc+20)&0xffffffffffffff)!=0x0d034804e1c148 || ns_rel(0,pc+27)!=data+8 {return 0;}
    if (ns_fetch64(pc+31)&0xffffffff)!=0x00398348 || !ns_abort(0,pc+35,132) {return 0;}
    if (ns_fetch64(pc+41)&0xffffffff)!=0x08598b44 || ns_fetch64(pc+45)!=0x18eec14818e6c148 {return 0;}
    if (ns_fetch64(pc+53)&0xffffff)!=0xf32949 || !ns_abort(0,pc+56,130) {return 0;}
    if (ns_fetch64(pc+62)&0xffffff)!=0xd33949 || !ns_abort(0,pc+65,130) {return 0;}
    return (ns_fetch64(pc+71)&0xffffffff)==0xc3310348;
}
fn lm_x86_width(site,data) {
    // Both error paths terminate with exit_group(127) or UD2.
    if ns_fetch64(4096)!=0x00e7b80000007fbf || (ns_fetch64(4104)&0xffffffffffff)!=0x0b0f050f0000 {return 0;}
    if ns_fetch8(site-5)!=0xba || ns_fetch8(site)!=232 || !lm_span(ns_rel(0,site+1),data) {return 0;}
    return ns_fetch64(site-4)&0xffffffff;
}

// The leaf has already prepared RSI, RDX and, for stores, RAX. Model the
// helper's temporary return slot and consume the translated RSI immediately.
fn lm_x86_access(data,id,next,offset,length) {
    if ns_guard_checked || ns_sp<= -256 || ns_fetch8(ns_pc)!=232 {return 0;}
    let target=ns_rel(0,ns_pc+1);
    if !lm_span(target,data) {return 0;}
    ns_pc=ns_pc+5;
    store64(16384+ns_sp-8,ns_bias+ns_pc);
    ns_rsi=lm_translate(ns_rsi,ns_rdx,id,next,offset,length);
    let word=ns_fetch64(ns_pc)&0xffffff;
    let op=0;
    if word==0x06b60f {op=1;}
    else if word==0x068b48 {op=2;}
    else if (word&65535)==0x0688 {op=3;}
    else if word==0x068948 {op=4;}
    else {return 0;}
    if !lm_access(op,ns_rdx,ns_rax) {return 0;}
    ns_pc=ns_pc+3-(op==3);ns_rax=lm_value;ns_flags= -1;
    // RCX/R11 are dead on the exact guard/return suffix checked by the
    // trace. No other instruction after this group can consume them.
    return ns_rsi==20481;
}
