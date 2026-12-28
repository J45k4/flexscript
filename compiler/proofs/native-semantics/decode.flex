// A partial x86-64 decoder for the Linux leaf functions under test. Unknown
// encodings return zero. Operand numbers use Intel's register numbering.
// A source of -1 denotes a decoded immediate, including its sign extension.
// Addresses are file offsets in a PIE. The harness includes lookahead
// after the leaf. The step checks the entire consumed instruction span.
global ns_dst=0;
global ns_src=0;
global ns_imm=0;
global ns_next=0;

fn ns_i8(v) {return (v<<56)>>56;}
fn ns_i32(v) {return (v<<32)>>32;}
fn ns_data_reg(r) {return r>=0 && r<16 && r!=4 && r!=5;}
fn ns_cc(cc) {return cc==4 || cc==5 || (cc>=12 && cc<=15);}

// Both bindings of ns_chunk return one aligned little-endian word. The
// ns_prove_fetch root compares these operations with native Flexscript
// loads for all alignments and all 128 bits of the two adjacent words.
fn ns_packed8(addr) {return (ns_chunk(addr & -8) >> ((addr&7)<<3)) & 255;}
fn ns_packed64(addr) {
    let aligned=addr & -8;
    let left=ns_chunk(aligned);
    let shift=(addr&7)<<3;
    if !shift {return left;}
    let right=ns_chunk(aligned+8);
    return ((left>>shift)&((1<<(64-shift))-1))|(right<<(64-shift));
}

fn ns_decode(code,pc,seal) {
    let p=code+pc;
    let first=ns_fetch8(p);
    ns_imm=0;ns_src= -1;ns_dst=0;
    ns_next=pc+1;
    // Combining LEAVE and RET is valid only for this exact pair.
    if first==0xc9 && ns_fetch8(p+1)==0xc3 {ns_next=pc+2;return 0xc9;}
    if first==0x66 && ns_fetch8(p+1)==0x90 {ns_next=pc+2;return 0x90;}
    // The guard sequence ends with a near JNE to the exit_group(127) stub.
    // The MOV is from rbp-8 and the CMP is against the same sealed word
    // as the push at entry. Neither instruction writes RAX.
    if (ns_fetch64(p)&0xffffffffffffff)==0x0d3b48f84d8b48 {
        ns_next=pc+17;
        if pc+11+ns_i32(ns_fetch64(p+7))!=seal {return 0;}
        if (ns_fetch64(p+11)&65535)!=0x850f || ns_next+ns_i32(ns_fetch64(p+13))!=4096 {return 0;}
        return 0x3b;
    }
    if first==0xeb || (first>=0x70 && first<=0x7f && ns_cc(first&15)) {
        ns_imm=ns_i8(ns_fetch8(p+1));ns_next=pc+2;return first;
    }
    if first==0xe9 {ns_imm=ns_i32(ns_fetch64(p+1));ns_next=pc+5;return 0xeb;}
    if first==0x0f && (ns_fetch8(p+1)&240)==128 && ns_cc(ns_fetch8(p+1)&15) {
        ns_imm=ns_i32(ns_fetch64(p+2));ns_next=pc+6;return ns_fetch8(p+1)-16;
    }
    let rex=0;
    if first>=64 && first<80 {
        rex=first;p=p+1;ns_next=ns_next+1;
    }
    let op=ns_fetch8(p);
    let b=(rex&1)<<3;
    let r=(rex&4)<<1;
    if rex&2 {return 0;} // no extended SIB index in this subset
    if op>=0x50 && op<=0x5f && (!rex || rex==65) {
        ns_dst=(op&7)|b;
        if !ns_data_reg(ns_dst) {return 0;}
        return op&0xf8;
    }
    if op>=0xb8 && op<=0xbf && !r {
        ns_dst=(op&7)|b;
        if !ns_data_reg(ns_dst) {return 0;}
        ns_imm=ns_fetch64(p+1);
        if rex&8 {ns_next=ns_next+8;}
        else {ns_imm=ns_imm&0xffffffff;ns_next=ns_next+4;}
        return 0x89;
    }
    if op==0x99 && rex==72 {return 0x99;} // CQO
    let modrm=ns_fetch8(p+1);
    let rm=(modrm&7)|b;
    let reg=((modrm>>3)&7)|r;
    ns_next=ns_next+1;
    if op==0x0f {
        op=modrm;modrm=ns_fetch8(p+2);ns_next=ns_next+1;
        rm=(modrm&7)|b;reg=((modrm>>3)&7)|r;
        if modrm<192 || !ns_data_reg(rm) {return 0;}
        // No REX prefix would select AH..BH instead of SPL..DIL.
        if !(rex&8) && (rex || rm<4) {
            if op>=0x90 && op<=0x9f && ns_cc(op&15) && !reg {ns_dst=rm;return op;}
            if op==0xb6 && ns_data_reg(reg) {ns_dst=reg;ns_src=rm;return op;}
        }
        if op==0xaf && (rex&8) && ns_data_reg(reg) {ns_dst=reg;ns_src=rm;return op;}
        return 0;
    }
    if op==0x89 && !(rex&8) && modrm>=192 && ns_data_reg(rm) && ns_data_reg(reg) {
        ns_dst=rm;ns_src=reg;return 0x189; // MOV r32,r32 zeroes the upper half
    }
    if !(rex&8) {return 0;}
    if op==0x8d && rex==72 && modrm==4 && (ns_fetch8(p+2)&63)==8 {
        ns_next=ns_next+1;ns_imm=ns_fetch8(p+2)>>6;return 0x8d; // [rax+rcx*scale]
    }
    if modrm<192 {
        if (op!=0x89 && op!=0x8b) || rm!=5 || modrm<64 || !ns_data_reg(reg) {return 0;}
        ns_dst=reg;
        if modrm<128 {ns_imm=ns_i8(ns_fetch8(p+2));ns_next=ns_next+1;}
        else {ns_imm=ns_i32(ns_fetch64(p+2));ns_next=ns_next+4;}
        if op==0x89 {return 0x289;} // MOV [rbp+disp],r64
        return 0x8b;
    }
    if !ns_data_reg(rm) {return 0;}
    ns_dst=rm;
    if op==0x81 || op==0x83 || op==0xc7 {
        if op==0x83 {ns_imm=ns_i8(ns_fetch8(p+2));ns_next=ns_next+1;}
        else {ns_imm=ns_i32(ns_fetch64(p+2));ns_next=ns_next+4;}
        if op==0xc7 {if !reg {return 0x89;}return 0;}
        if reg==0 {return 1;}if reg==1 {return 9;}if reg==4 {return 33;}
        if reg==5 {return 41;}if reg==6 {return 49;}if reg==7 {return 57;}
        return 0;
    }
    if op==0xd3 || op==0xc1 {
        if reg!=4 && reg!=5 && reg!=7 {return 0;}
        if op==0xd3 {ns_src=1;}else {ns_imm=ns_fetch8(p+2);ns_next=ns_next+1;}
        return 0xd0+reg; // SHL, SHR or SAR
    }
    if op==0xf7 && reg==7 {return 0xf7;} // IDIV r64
    if op==0xf7 && (reg==2 || reg==3) {return 0xf0+reg;} // NOT or NEG
    if !ns_data_reg(reg) {return 0;}
    if op==0x69 || op==0x6b {
        ns_dst=reg;ns_src=rm;
        if op==0x6b {ns_imm=ns_i8(ns_fetch8(p+2));ns_next=ns_next+1;}
        else {ns_imm=ns_i32(ns_fetch64(p+2));ns_next=ns_next+4;}
        return 0x69;
    }
    if op==1 || op==9 || op==33 || op==41 || op==49 || op==57 ||
       op==0x85 || op==0x87 || op==0x89 {
        ns_src=reg;return op;
    }
    return 0;
}
