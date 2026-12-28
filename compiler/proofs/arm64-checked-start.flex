import "arm64-checked-words.flex";
import "../backends/arm64-checked-start.flex";

// The model links an RX image ending at 128 KiB. Decode ADRP X10 + ADD
// from the actual words, including both immediate fields and the PC page.
fn ac_data(p) {
    let a=ac_u32(p);let b=ac_u32(p+4);
    if (a&0x9f00001f)!=0x9000000a || (b&0xffc003ff)!=0x9100014a {return -1;}
    let pages=((a>>29)&3)|(((a>>5)&0x7ffff)<<2);
    return (p&-4096)+(((pages<<43)>>43)<<12)+((b>>10)&4095);
}
fn ac_next(p,loop) {
    return load64(p)==0xf1000610910021ef && ac_cond(p+8,1,loop);
}

requires writable_bytes(69632,56);
modifies output_size,am_failure,bytes(69632,56);
ensures output_size==69688 && result==(mapped>0);
fn ac_directory(mapped) {
    let p=ac_begin();am_directory();
    let valid=ac_wide(p,1)==69206016 && ac_mmap(p+8);assert valid;
    valid=ac_u32(p+36)==0xeb1f001f && ac_cond(p+40,13,65536);assert valid;
    valid=load64(p+44)==0xd2800029aa0003f3 && ac_u32(p+52)==0xb9000a69;assert valid;
    return mapped>0;
}

// A nonempty table has one unsigned offset and one unsigned byte count
// per literal. The loop performs one publication and steps exactly 8 bytes.
requires writable_bytes(69632,60);
requires count>=0 && count<=4194302 && at>=8 && at<=268304384-count*8;
requires publish>=65536 && publish<69632 && !(publish&3);
modifies output_size,am_failure,arm64_model_size,bytes(69632,60);
ensures !count || output_size==69692;
ensures count || output_size==69632;
ensures result==count;
fn ac_literals(at,count,publish) {
    let p=ac_begin();arm64_model_size=268435456;
    am_literals(0,at,count,publish);
    if !count {return 0;}
    let valid=ac_data(p)==131072 && ac_u32(p+8)==0xaa0a03ee;assert valid;
    valid=ac_data(p+12)==131072+at && ac_u32(p+20)==0xaa0a03ef;assert valid;
    valid=load64(p+32)==0x8b0001c0b94001e0 && ac_u32(p+40)==0xb94005e1;assert valid;
    valid=ac_b(p+44,1,publish) && ac_next(p+48,p+32);assert valid;
    return ac_wide(p+24,16);
}

// The kernel supplies a null-terminated vector and strings. One string
// loop iteration loads a byte, increments the length including the NUL,
// and branches back only for a nonzero byte. The vector ends at argv[argc].
requires writable_bytes(69632,96);
requires publish>=65536 && publish<69632 && !(publish&3);
modifies output_size,am_failure,bytes(69632,96);
ensures output_size==69728;
ensures (result==0)==(argc<0 || argc>=4194304);
ensures !result || (result==(argc+1)*8 && result<=33554432);
fn ac_arguments(argc,publish) {
    let p=ac_begin();am_args(publish);
    assert load64(p)==0x910023eff94003f0;
    let valid=ac_wide(p+8,9)==4194304 && ac_u32(p+16)==0xeb09021f && ac_cond(p+20,2,65536);assert valid;
    valid=load64(p+24)==0xd2800101aa0f03e0 && ac_u32(p+32)==0x8b100c21 && ac_b(p+36,1,publish);assert valid;
    valid=load64(p+40)==0xeb1f021faa0003f1 && ac_cond(p+48,0,p+96);assert valid;
    assert load64(p+52)==0xd2800001f94001e0 && load64(p+60)==0x9100042138616809;
    valid=ac_u32(p+68)==0xeb1f013f && ac_cond(p+72,1,p+60);assert valid;
    valid=ac_b(p+76,1,publish) && ac_u32(p+80)==0xf90001e0 && ac_next(p+84,p+52);assert valid;
    if argc<0 || argc>=ac_wide(p+8,9) {return 0;}
    return 8+(argc<<3);
}

requires writable_bytes(69632,100);
requires n>=1 && n<=1086 && filter>=8 && filter<=268304384-n*8;
modifies output_size,am_failure,arm64_model_size,bytes(69632,100);
ensures output_size==69732 && result==(!privs && !install);
fn ac_seal(filter,n,privs,install) {
    let p=ac_begin();arm64_model_size=268435456;
    am_seal(filter,n);
    // prctl(PR_SET_NO_NEW_PRIVS,1,0,0,0) and fail on any nonzero result.
    assert load64(p)==0xd2800021d28004c0 && load64(p+8)==0xd2800003d2800002;
    assert load64(p+16)==0xd28014e8d2800004 && load64(p+24)==0xeb1f001fd4000001;
    let valid=ac_cond(p+32,1,65536) && ac_data(p+36)==131072+filter;assert valid;
    // The aligned stack object has its count at +0 and filter pointer at +8.
    valid=ac_u32(p+44)==0xd10043ff && ac_u32(p+48)==(0xd2800009|(n<<5));assert valid;
    assert load64(p+52)==0xf90007eaf90003e9 && load64(p+60)==0xd2800001d2800020;
    // seccomp(SECCOMP_SET_MODE_FILTER,0,sp), restore SP, check status.
    assert load64(p+68)==0xd28022a8910003e2 && load64(p+76)==0x910043ffd4000001;
    valid=ac_u32(p+84)==0xeb1f001f && ac_cond(p+88,1,65536);assert valid;
    assert load64(p+92)==0xaa1103e1f94003e0;
    if privs {return 0;}
    return !install;
}
