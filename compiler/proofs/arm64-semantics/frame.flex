// Final-image AArch64 leaf model. The host supplies ae_word from the ELF.
// Generated proofs supply the identical little-endian words by image offset.
// The stack is relative to FP, with the caller's SP at +16. The decoder
// admits no instruction writing x18..x28, including the directory base x19.
global ae_x0=0;
global ae_x1=0;
global ae_x2=0;
global ae_x3=0;
global ae_x4=0;
global ae_x5=0;
global ae_bp=0;
global ae_sp=0;
global ae_pc=0;
global ae_depth=0;
global ae_leave=0;

fn ae_pair(p) {return ae_word(p)|(ae_word(p+4)<<32);}
fn ae_branch(word,pc) {return pc+((word<<38)>>36);}
fn ae_cond_branch(word,pc) {return pc+(((word<<40)>>45)<<2);}
fn ae_failure(code) {
    return ae_pair(code+65536)==0xd2800bc8d2800fe0 && ae_pair(code+65544)==0xd4200000d4000001;
}
fn ae_call(code,site,entry) {
    let word=ae_word(code+site);
    return word>>26==37 && ae_branch(word,site)==entry;
}
fn ae_guard(code,site,seal) {
    let p=code+site;
    let adrp=ae_word(p);let add=ae_word(p+4);
    if (adrp&0x9f00001f)!=0x90000009 || (add&0xffc003ff)!=0x91000129 {return 0;}
    let pages=((adrp>>29)&3)|(((adrp>>5)&0x7ffff)<<2);
    let at=(site&-4096)+(((pages<<43)>>43)<<12)+((add>>10)&4095);
    return at==seal && ae_word(p+8)==0xf9400129;
}
fn ae_fault(code,pc,cc) {
    let word=ae_word(code+pc);
    return (word&0xff00001f)==(0x54000000|cc) && ae_cond_branch(word,pc)==65536;
}

// LDR W9,[X19,#12], optional SUB, compare unsigned depth against
// 65536, add the directory size and the index times 32 to X19.
fn ae_index(code,pc) {
    let p=code+pc;
    return ae_pair(p)==0xf2a0002ad280000a && ae_word(p+8)==0xeb0a013f
        && ae_fault(code,pc+12,2) && ae_pair(p+16)==0xf2a0800ad280000a
        && ae_pair(p+24)==0x8b09154a8b0a026a;
}
fn ae_push(code,pc,frame,row) {
    let p=code+pc;
    if ae_word(p)!=0xb9400e69 || !ae_index(code,pc+4)
        || ae_pair(p+36)!=0xf94003abf900015d || ae_pair(p+44)!=0xf94007abf900054b
        || ae_pair(p+52)!=0x91000529f900094b || ae_pair(p+60)!=0xd65f03c0b9000e69 {return 0;}
    if ae_depth<0 || ae_depth>=65536 {return 0;}
    store64(row,ae_bp);store64(row+8,load64(frame));store64(row+16,load64(frame+8));
    ae_depth=ae_depth+1;return 1;
}
fn ae_pop(code,pc,frame,row) {
    let p=code+pc;
    if ae_pair(p)!=0xd1000529b9400e69 || !ae_index(code,pc+8)
        || ae_pair(p+40)!=0xeb0c03bff940014c || !ae_fault(code,pc+48,1)
        || ae_pair(p+52)!=0xf940054cf94003ab || ae_word(p+60)!=0xeb0c017f || !ae_fault(code,pc+64,1)
        || ae_pair(p+68)!=0xf940094cf94007ab || ae_word(p+76)!=0xeb0c017f || !ae_fault(code,pc+80,1)
        || ae_pair(p+84)!=0xd65f03c0b9000e69 {return 0;}
    if ae_depth<1 || ae_depth>65536 || load64(row)!=ae_bp || load64(row+8)!=load64(frame)
        || load64(row+16)!=load64(frame+8) {return 0;}
    ae_depth=ae_depth-1;return 1;
}

// A row represents the current depth only. The component profile verifies
// all directory offsets, capacity checks and the three field comparisons.
fn ae_enter(code,entry,end,seal,frame,row,guard,ret,depth) {
    if entry<65536 || entry>end-32 || (entry&3) || !ae_failure(code) {return 0;}
    let p=code+entry;
    if ae_pair(p)!=0x910003fda9bf7bfd || ae_word(p+12)!=0xcb2963ff || !ae_guard(code,entry+16,seal)
        || ae_word(p+28)!=0xf81f83a9 {return 0;}
    let mov=ae_word(p+8);
    if (mov&0xffe0001f)!=0xd2800009 {return 0;}
    let size=(mov>>5)&65535;
    if size<64 || size>256 || (size&15) {return 0;}
    store64(frame,ae_bp);store64(frame+8,ret);store64(frame-8,guard);
    ae_sp= -size;ae_bp=0;ae_pc=entry+32;ae_depth=depth;ae_leave=0;
    if row {
        if ae_pc>end-4 {return 0;}
        let call=ae_word(p+32);let target=ae_branch(call,ae_pc);
        if call>>26!=37 || target<65536 || target>entry-160 || !ae_push(code,target,frame,row) {return 0;}
        ae_leave=target+68;ae_pc=ae_pc+4;
    }
    return 1;
}
fn ae_exit(code,end,seal,frame,row,guard) {
    let pc=ae_pc;
    if row {
        if pc>end-4 || !ae_call(code,pc,ae_leave) || !ae_pop(code,ae_leave,frame,row) {return 0;}
        pc=pc+4;
    }
    if pc>end-52 || !ae_guard(code,pc,seal) {return 0;}
    let p=code+pc;
    if ae_pair(p+12)!=0xeb09015ff85f83aa || ae_word(p+20)!=0x540000a0
        || ae_pair(p+24)!=0xd2800bc8d2800fe0 || ae_pair(p+32)!=0xd4200000d4000001
        || ae_pair(p+40)!=0xa8c17bfd910003bf || ae_word(p+48)!=0xd65f03c0 {return 0;}
    if load64(frame-8)!=guard || ae_bp!=0 {return 0;}
    ae_sp=ae_bp+16;ae_bp=load64(frame);ae_pc=load64(frame+8);
    return 2;
}
