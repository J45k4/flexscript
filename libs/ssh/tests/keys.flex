// RFC 8032 section 7.1 TEST 1. This published seed is never a credential.
// The plain record is built from the RFC bytes. The encrypted body is the
// output of ssh-keygen -p -a 2 -Z aes256-ctr with "fixture password".
import "../keys.flex";

fn skey_test_plain() {
    return "b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZWQyNTUxOQAAACDXWpgBgrEKt9VL/tPJZAc6DuFy89qmIyWvAhpo9wdRGgAAAIhlHoYrZR6GKwAAAAtzc2gtZWQyNTUxOQAAACDXWpgBgrEKt9VL/tPJZAc6DuFy89qmIyWvAhpo9wdRGgAAAECdYbGd7/1aYLqESvSS7CzEREnFaXsyaRlwO6wDHK5/YNdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1EaAAAAAAECAwQF";
}
fn skey_test_locked() {
    return "b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABBu41ZfcN2wKfzLO4VL3FVDAAAAAgAAAAEAAAAzAAAAC3NzaC1lZDI1NTE5AAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1EaAAAAkCzsP+ChefRI7A3r+7i1zw1YncuoCNOaxIV58ENDB2lgYCuKQkaSUd6mZLhRppQLlFmpGQQJ9vOW57OrR1nqfSm0Zh5m/6MnLIp0LMSlPfgo4RFF89fFHuqNSvqYLA9baJ9KaqqlqDGYDRTXRWbs5jmy4FpWT+BO6ad4Vm6duqu4cLVUehYD7qOEJY82KWTUzQ==";
}

fn skey_test_wrap(body,n,out,width,eol) {
    let line="\r\n"+2-eol;
    cr_copy(out,"-----BEGIN OPENSSH PRIVATE KEY-----",35);
    cr_copy(out+35,line,eol);
    let at=35+eol;
    while n>0 {
        let take=width;
        if n<width {take=n;}
        cr_copy(out+at,body,take);
        cr_copy(out+at+take,line,eol);
        body=body+take;
        n=n-take;
        at=at+take+eol;
    }
    cr_copy(out+at,"-----END OPENSSH PRIVATE KEY-----",33);
    cr_copy(out+at+33,line,eol);
    return at+33+eol;
}

fn skey_test_unchanged(p) {
    let i=0;
    while i<32 {
        if load8(p+i)!=0xa5 {return 0;}
        i=i+1;
    }
    return 1;
}

// A null expected pointer requests rejection and 32 untouched bytes.
fn skey_test_parse(p,n,pass,pn,out,expected) {
    cr_fill(out-1,0xa5,34);
    let ok=ssh_key_parse(p,n,pass,pn,out);
    if load8(out-1)!=0xa5 || load8(out+32)!=0xa5 {return 0;}
    if expected {return ok==1 && crypto_equal(out,expected,32);}
    return ok==0 && skey_test_unchanged(out);
}
fn skey_test_record(w,n,out,expected) {
    let size=crypto_base64(w,n,w+1024,1024);
    if size<0 {return 0;}
    let m=skey_test_wrap(w+1024,size,w+2048,70,1);
    return skey_test_parse(w+2048,m,"fixture password",16,out,expected);
}

fn skey_test_crypto(w) {
    // Schneier's Blowfish zero-key vector and NIST SP 800-38A F.5.5.
    skey_bf_init(w);
    cr_fill(w+8336,0,64);
    skey_bf_expand(w,w+8336,0);
    if skey_bf_encipher(w,0)!=0x4ef997456198dd78 {return 1;}
    if crypto_unhex("603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4",64,w,32)!=32
       || crypto_unhex("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff",32,w+32,16)!=16
       || crypto_unhex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51",64,w+304,32)!=32
       || crypto_unhex("601ec313775789a5b7a7f504bbf3d228f443e3ca4d62b59aca84e990cacaf5c5",64,w+336,32)!=32
       || !skey_ctr(w,w+304,32) || !crypto_equal(w+304,w+336,32) {return 2;}
    cr_fill(w,255,16);store8(w,127);
    skey_counter(w);
    if cr_load64be(w)!=0x8000000000000000 || load64(w+8) {return 3;}
    if skey_bcrypt_cost(0) || !skey_bcrypt_cost(1) || !skey_bcrypt_cost(256)
       || skey_bcrypt_cost(257) || skey_bcrypt_cost(0xffffffff) {return 4;}
    return 0;
}

fn skey_test_armor(w,out,expected) {
    let n=skey_test_wrap(skey_test_plain(),312,w,70,1);
    if n!=387 || !skey_test_parse(w,n,0,0,out,expected) {return 10;}
    if !skey_test_parse(w,n-1,0,0,out,0) || !skey_test_parse(w+1,n-1,0,0,out,0) {return 11;}
    cr_copy(w+n,w,n);
    if !skey_test_parse(w,n+1,0,0,out,0) || !skey_test_parse(w,2*n,0,0,out,0) {return 12;}
    // No spaces, premature padding, NUL, empty lines or nonuniform widths.
    store8(w+36,32);
    if !skey_test_parse(w,n,0,0,out,0) {return 13;}
    store8(w+36,61);
    if !skey_test_parse(w,n,0,0,out,0) {return 14;}
    store8(w+36,0);
    if !skey_test_parse(w,n,0,0,out,0) {return 15;}
    store8(w+36,10);
    if !skey_test_parse(w,n,0,0,out,0) {return 16;}
    n=skey_test_wrap(skey_test_plain(),312,w,70,1);
    // Preserve all Base64 bytes, but move the first line break.
    store8(w+106,load8(w+105));store8(w+105,10);
    if !skey_test_parse(w,n,0,0,out,0) {return 56;}
    n=skey_test_wrap(skey_test_plain(),312,w,64,2);
    if !skey_test_parse(w,n,0,0,out,expected) {return 17;}
    store8(w+n-2,10);
    if !skey_test_parse(w,n,0,0,out,0) {return 18;}
    n=skey_test_wrap(skey_test_locked(),368,w,368,1);
    // 'Q' to 'R' changes only the unused low bits before "==".
    store8(w+36+365,82);
    if !skey_test_parse(w,n,"fixture password",16,out,0) {return 19;}
    return 0;
}

fn skey_test_plain_fields(w,out,expected) {
    if crypto_unbase64(skey_test_plain(),312,w,1024)!=234 {return 20;}
    // Every byte is constrained here. Even the checkints must agree, the
    // comment is empty and a change to the seed must fail re-derivation.
    let i=0;
    while i<234 {
        if !skey_test_record(w,i,out,0) {return 29;}
        let v=load8(w+i);
        store8(w+i,v^1);
        if !skey_test_record(w,234,out,0) {return 21;}
        store8(w+i,v);
        i=i+1;
    }
    // A forged copy in all three public fields must still fail.
    store8(w+62,1);store8(w+125,1);store8(w+193,1);
    if !skey_test_record(w,234,out,0) {return 22;}
    if crypto_unbase64(skey_test_plain(),312,w,1024)!=234 {return 23;}
    cr_store32be(w+98,0);cr_store32be(w+102,0);
    if !skey_test_record(w,234,out,expected) {return 24;}
    // Test aligned comments (no padding) and all shorter padding lengths.
    i=0;
    while i<16 {
        let n=(131+i+7)&~7;
        cr_store32be(w+94,n);
        cr_store32be(w+225,i);
        cr_fill(w+229,65,i);
        let j=0;
        while j<n-131-i {store8(w+229+i+j,j+1);j=j+1;}
        if !skey_test_record(w,n+98,out,expected) {return 25;}
        if i {
            store8(w+228+i,0);
            if !skey_test_record(w,n+98,out,0) {return 26;}
        }
        i=i+1;
    }
    // A whole block of correct sequence bytes is noncanonical.
    cr_store32be(w+94,144);cr_store32be(w+225,5);
    cr_fill(w+229,65,5);
    i=0;
    while i<8 {store8(w+234+i,i+1);i=i+1;}
    if !skey_test_record(w,242,out,0) {return 27;}
    cr_store32be(w+225,0xffffffff);
    if !skey_test_record(w,242,out,0) {return 28;}
    return 0;
}

fn skey_test_encrypted(w,out,expected) {
    let text=w+2048;
    let n=skey_test_wrap(skey_test_locked(),368,text,70,1);
    if n!=444 || !skey_test_parse(text,n,"fixture password",16,out,expected) {return 30;}
    if !skey_test_parse(text,n,"fixture passwore",16,out,0)
       || !skey_test_parse(text,n,"fixture password",15,out,0)
       || !skey_test_parse(text,n,0,0,out,0) {return 31;}
    if crypto_unbase64(skey_test_locked(),368,w,1024)!=274 {return 32;}
    // All header bytes through the declared salt length are fixed.
    let i=0;
    while i<47 {
        let v=load8(w+i);
        store8(w+i,v^1);
        if !skey_test_record(w,274,out,0) {return 33;}
        store8(w+i,v);
        i=i+1;
    }
    cr_store32be(w+63,0);
    if !skey_test_record(w,274,out,0) {return 34;}
    cr_store32be(w+63,257);
    if !skey_test_record(w,274,out,0) {return 35;}
    cr_store32be(w+63,0xffffffff);
    if !skey_test_record(w,274,out,0) {return 36;}
    cr_store32be(w+63,2);
    if !skey_test_record(w,273,out,0) || !skey_test_record(w,275,out,0) {return 37;}
    // Corrupt the checkints, seed and padding independently under CTR.
    store8(w+130,load8(w+130)^1);
    if !skey_test_record(w,274,out,0) {return 38;}
    store8(w+130,load8(w+130)^1);store8(w+193,load8(w+193)^1);
    if !skey_test_record(w,274,out,0) {return 39;}
    store8(w+193,load8(w+193)^1);store8(w+273,load8(w+273)^1);
    if !skey_test_record(w,274,out,0) {return 40;}
    return 0;
}

fn skey_test_limits(w,out) {
    let n=skey_test_wrap(skey_test_plain(),312,w,70,1);
    if !skey_test_parse(0,n,0,0,out,0) || !skey_test_parse(w,-1,0,0,out,0)
       || !skey_test_parse(w,65537,0,0,out,0) || !skey_test_parse(0x7ffffffffffffff0,n,0,0,out,0)
       || !skey_test_parse(w,n,0,1,out,0) || !skey_test_parse(w,n,w,-1,out,0)
       || !skey_test_parse(w,n,w,1048577,out,0) || !skey_test_parse(w,n,out+31,1,out,0) {return 41;}
    if ssh_key_parse(w,n,0,0,0) || ssh_key_parse(w,n,0,0,0x7ffffffffffffff0)
       || ssh_key_parse(w,n,0,0,w+n-1) || ssh_key_load(0,0,0,out)
       || !skey_test_unchanged(out) {return 42;}
    cr_fill(w,0,144);
    store64(w+16,1);cr_store32le(w+28,111);store64(w+48,65536);
    let i=0;
    while i<4096 {
        cr_store32le(w+24,0x8000+i);
        if skey_file_meta(w,111)!=(i==256 || i==384) {return 43;}
        i=i+1;
    }
    cr_store32le(w+24,0x8180);
    if skey_file_meta(w,112) {return 44;}
    store64(w+16,2);
    if skey_file_meta(w,111) {return 45;}
    store64(w+16,1);store64(w+48,65537);
    if skey_file_meta(w,111) {return 46;}
    cr_fill(w,65,4096);
    if skey_path(w,w+4096) || skey_path(0x7ffffffffffffff0,out) {return 47;}
    store8(w+4095,0);
    if skey_path(w,w+4095) || !skey_path(w,w+4096) {return 48;}
    store8(w,0);
    if skey_path(w,out) {return 49;}
    return 0;
}

// Every prefix ends one byte before an inaccessible page. On the full
// encrypted call the input and passphrase pages are also read-only.
fn skey_test_boundaries(w,expected) {
    let end=w+4096;
    let pass=w+12288-16;
    let out=w+20480-32;
    let tmp=w+24576;
    let n=skey_test_wrap(skey_test_plain(),312,tmp,70,1);
    let i=0;
    while i<n {
        cr_copy(end-i,tmp,i);
        cr_fill(out,0xa5,32);
        if ssh_key_parse(end-i,i,0,0,out) || !skey_test_unchanged(out) {return 50;}
        i=i+1;
    }
    n=skey_test_wrap(skey_test_locked(),368,tmp,70,1);
    cr_copy(end-n,tmp,n);
    cr_copy(pass,"fixture password",16);
    if syscall(10,w,4096,1,0,0,0) || syscall(10,w+8192,4096,1,0,0,0) {return 51;}
    if !ssh_key_parse(end-n,n,pass,16,out) || !crypto_equal(expected,out,32) {return 52;}
    return 0;
}

fn skey_test_native(w) {
    let rc=skey_test_crypto(w);
    if rc {return rc;}
    let expected=w+28672;
    let out=w+3201;
    if crypto_unhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",64,expected,32)!=32 {return 53;}
    rc=skey_test_armor(w,out,expected);
    if !rc {rc=skey_test_plain_fields(w,out,expected);}
    if !rc {rc=skey_test_encrypted(w,out,expected);}
    if !rc {rc=skey_test_limits(w,out);}
    if rc {return rc;}
    let i=0;
    while i<3 {
        if syscall(10,w+4096+8192*i,4096,0,0,0,0) {rc=54;}
        i=i+1;
    }
    if !rc {rc=skey_test_boundaries(w,expected);}
    if syscall(10,w,32768,3,0,0,0)!=0 {return 55;}
    return rc;
}

// Optional disposable ssh-keygen interop. Read a passphrase from stdin,
// return only the derived public key, and never emit the seed.
fn skey_test_file(path,w) {
    let n=0;
    let got=1;
    while got {
        got=syscall(0,0,w+n,4096-n,0,0,0);
        if got>0 {n=n+got;if n>=4096 {return 60;}}
        else if got<0 && got!= -4 {return 61;}
    }
    let seed=w+4097;
    let pub=w+4161;
    cr_fill(seed-1,0xa5,34);
    let ok=ssh_key_load(path,w,n,seed);
    if load8(seed-1)!=0xa5 || load8(seed+32)!=0xa5 {return 62;}
    if !ok {
        if !skey_test_unchanged(seed) {return 63;}
        return 0;
    }
    if ok!=1 || !crypto_ed25519_public(seed,pub) {return 64;}
    if syscall(1,1,pub,32,0,0,0)!=32 {return 65;}
    return 0;
}
fn main(argc,argv) {
    let w=cr_alloc(32768);
    if !w {return 66;}
    let rc=67;
    if argc==1 {rc=skey_test_native(w);}
    if argc==2 {rc=skey_test_file(load64(argv+8),w);}
    if rc!=55 {cr_free(w,32768);}
    return rc;
}
