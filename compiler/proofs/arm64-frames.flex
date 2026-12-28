import "arm64-writer.flex";

requires readable_bytes(p,4);
reads bytes(p,4);
pure;
fn arm64_u32(p) {
    return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);
}
fn arm64_failure_words(p) {
    // MOV x0,#127; MOV x8,#94; SVC #0; BRK #0.
    return load64(p)==0xd2800bc8d2800fe0 && load64(p+8)==0xd4200000d4000001;
}
fn arm64_guard_words(p,size) {
    let guard=(size+65535)&-65536;
    let expected=a64_address_pair(p,guard,9);
    return load64(p)==expected;
}
fn arm64_restores(p) {
    // MOV sp,x29; LDP x29,x30,[sp],#16; RET.
    return load64(p)==0xa8c17bfd910003bf && arm64_u32(p+8)==0xd65f03c0;
}
// Only EQ and NE branches are valid here. Sign-extend imm19 before
// scaling. An invalid instruction produces neither a trap nor a valid PC.
fn arm64_branch(p,equal) {
    let ins=arm64_u32(p);
    if (ins&0xff00001e)!=0x54000000 {return -1;}
    if (ins&1)==equal {return p+4;}
    return p+(((ins<<40)>>45)<<2);
}

requires writable_bytes(65536,108);
requires size>=131088 && size<=268435456;
modifies output_size,arm64_model_size,bytes(65536,108);
ensures output_size==65536+108;
ensures (result==65536+16)==(n== -4);
ensures (result==65536+108)==(n==8 && word!=0 && seal==0);
ensures (result==65536)==(n!= -4 && (n!=8 || !word || seal!=0));
fn arm64_prove_start(size,n,word,seal) {
    let p=65536;
    output_size=p;arm64_model_size=size;
    let entry=a64_start();
    let failure=arm64_failure_words(p);
    let address=arm64_guard_words(p+16,size);
    assert entry==p+16 && failure && address;
    // getrandom(x9,8,0), CMN x0,#4, CMP x0,#8.
    assert load64(p+24)==0xd2800101aa0903e0 && load64(p+32)==0xd28022c8d2800002;
    assert load64(p+40)==0xb100101fd4000001 && arm64_u32(p+52)==0xf100201f;
    // LDR x10,[x9]; CMP x10,xzr.
    assert load64(p+60)==0xeb1f015ff940012a;
    // mprotect(x9,65536,PROT_READ), CMP x0,xzr.
    assert load64(p+72)==0xd2a00021aa0903e0 && load64(p+80)==0xd2801c48d2800022;
    assert load64(p+88)==0xeb1f001fd4000001;
    // LDR x0,[sp]; ADD x1,sp,#8.
    assert load64(p+100)==0x910023e1f94003e0;
    let next=arm64_branch(p+48,n== -4);
    if next!=p+52 {return next;}
    next=arm64_branch(p+56,n==8);
    if next!=p+60 {return next;}
    next=arm64_branch(p+68,word==0);
    if next!=p+72 {return next;}
    next=arm64_branch(p+96,seal==0);
    if next!=p+100 {return next;}
    return p+108;
}

// Inspect the saved frame record, both encodings of the stack subtraction
// and the exact guard load/store. No argument register is a destination.
requires writable_bytes(65536,36);
requires size>=131088 && size<=268435456;
requires slots>=0 && slots<=16781312;
modifies output_size,arm64_model_size,bytes(65536,36);
ensures result==((slots*8+23)&-16);
ensures output_size==65536+32 || output_size==65536+36;
fn arm64_prove_prologue(size,slots) {
    let p=65536;
    output_size=p;arm64_model_size=size;
    a64_prologue(slots,0);
    assert load64(p)==0x910003fda9bf7bfd;
    let mov=arm64_u32(p+8);
    assert (mov&0xffe0001f)==0xd2800009;
    let bytes=(mov>>5)&65535;
    let adjust=p+12;
    if output_size==p+36 {
        let high=arm64_u32(p+12);
        assert (high&0xffe0001f)==0xf2a00009;
        bytes=bytes|(((high>>5)&65535)<<16);
        adjust=p+16;
    }
    assert arm64_u32(adjust)==0xcb2963ff;
    let address=arm64_guard_words(adjust+4,size);
    assert address && load64(adjust+12)==0xf81f83a9f9400129;
    return bytes;
}

requires writable_bytes(65536,52);
requires size>=131088 && size<=268435456;
modifies output_size,arm64_model_size,bytes(65536,52);
ensures output_size==65536+52;
ensures (result==65536+24)==(saved!=guard);
ensures (result==65536+40)==(saved==guard);
fn arm64_prove_return(size,saved,guard) {
    let p=65536;
    output_size=p;arm64_model_size=size;
    a64_return(0);
    let address=arm64_guard_words(p,size);
    let failure=arm64_failure_words(p+24);
    let restores=arm64_restores(p+40);
    assert address && failure && restores;
    // LDR x9,[x9]; LDUR x10,[x29,#-8]; CMP x10,x9.
    assert load64(p+8)==0xf85f83aaf9400129 && arm64_u32(p+16)==0xeb09015f;
    return arm64_branch(p+20,saved==guard);
}

requires writable_bytes(65536,20);
modifies output_size,bytes(65536,20);
ensures output_size==65536+20 && result==1;
fn arm64_prove_object_leaf() {
    output_size=65536;
    a64_prologue(0,1);a64_return(1);
    assert load64(65536)==0x910003fda9bf7bfd;
    return arm64_restores(65536+8);
}
