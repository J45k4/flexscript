// Public test points from SEC 2 and RFC 8032. The credential IDs are
// arbitrary bytes and never refer to a real authenticator.
import "../sk-key.flex";

fn skt_point(alg,p) {
    if alg== -7 {
        return crypto_unhex("6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c2964fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5",128,p,64)==64;
    }
    return crypto_unhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",64,p,32)==32;
}
fn skt_line(alg) {
    if alg== -7 {
        return "sk-ecdsa-sha2-nistp256@openssh.com AAAAInNrLWVjZHNhLXNoYTItbmlzdHAyNTZAb3BlbnNzaC5jb20AAAAIbmlzdHAyNTYAAABBBGsX0fLhLEJH+Lzm5WOkQPJ3A32BLeszoPShOUXYmMKWT+NC4v4af5uO5+tKfA+eFivOM1drMV7Oy7ZAaDe/UfUAAAAEc3NoOg==\n";
    }
    return "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1EaAAAABHNzaDo=\n";
}
fn skt_unchanged(p,n) {
    let i=0;
    while i<n {if load8(p+i)!=0xa5 {return 0;}i=i+1;}
    return 1;
}
fn skt_exports(w,key,alg) {
    let line=skt_line(alg);let n=sw_len(line);
    let offset=sw_len(ssk_name(alg))+1;
    let bn=crypto_unbase64(line+offset,n-offset-1,w,512);
    if bn!=74+53*(alg== -7) {return 10;}
    let out=w+513;
    cr_fill(out-1,0xa5,n+2);
    if ssh_sk_public(key,out,bn-1)!= -1 || ssh_sk_line(key,out,n-1)!= -1
        || ssh_sk_line(key,ssk_id(key),n)!= -1 || ssh_sk_public(key,ssk_blob(key),bn)!= -1
        || ssh_sk_line(key,0,n)!= -1 || ssh_sk_public(key,0x7ffffffffffffff0,bn)!= -1
        || !skt_unchanged(out-1,n+2) {return 11;}
    if ssh_sk_public(key,out,bn)!=bn || !crypto_equal(out,w,bn)
        || load8(out-1)!=0xa5 || load8(out+bn)!=0xa5 {return 12;}
    if ssh_sk_line(key,out,n)!=n || !crypto_equal(out,line,n)
        || load8(out-1)!=0xa5 || load8(out+n)!=0xa5 {return 13;}
    return 0;
}
fn skt_same(a,b) {
    return b && load64(a)==load64(b) && load64(a+8)==load64(b+8)
        && load64(a+16)==load64(b+16) && load64(a+24)==load64(b+24)
        && crypto_equal(ssk_id(a),ssk_id(b),load64(a+16))
        && crypto_equal(ssk_blob(a),ssk_blob(b),load64(a+24));
}
fn skt_reject(c,p,n) {
    let key=ssk_binary(c,p,n,0,0);
    ssh_sk_free(key);
    return !key;
}
fn skt_roundtrip(w,key) {
    let n=ssk_armor(w,key);
    if !n {return 20;}
    let p=w+5120;
    n=skey_unarmor(p,n,p);
    if n<=0 {return 21;}
    let c=w+8192;let again=ssk_binary(c,p,n,0,0);
    let ok=skt_same(key,again);ssh_sk_free(again);
    if !ok {return 22;}
    // Every truncation, including incomplete SSH string headers, ends at
    // a guard page. Check the full record at the same boundary.
    let end=w+24576;let i=0;
    while i<n {
        cr_copy(end-i,p,i);
        if !skt_reject(c,end-i,i) {return 23;}
        i=i+1;
    }
    cr_copy(end-n,p,n);
    again=ssk_binary(c,end-n,n,0,0);
    ok=skt_same(key,again);ssh_sk_free(again);
    if !ok || !skt_reject(c,p,n+1) {return 24;}
    // Mutate every byte through the flags and credential length, except
    // the opaque ID itself. This includes both copies of the application.
    let id=47+load64(key+24)*2+8+1+4;
    i=0;
    while i<n {
        if i<id || i>=id+load64(key+16) {
            // A one-byte comment may legitimately replace one byte of
            // padding, so force an oversized comment at its length byte.
            let b=load8(p+i);let mask=1;
            if i==id+load64(key+16)+7 {mask=128;}
            store8(p+i,b^mask);
            if !skt_reject(c,p,n) {return 25;}
            store8(p+i,b);
        }
        i=i+1;
    }
    return 0;
}
fn skt_cases(w,alg) {
    let rp=w+8192;let point=rp+256;let id=point+64;
    cr_copy(rp,"ssh:",5);store8(id,0);
    if !skt_point(alg,point) {return 30;}
    let key=ssh_sk_new(rp,alg,point,id,1,1);
    cr_fill(rp,0xff,321);
    if !key || ssh_sk_uv(key)!=1 || !crypto_equal(ssh_sk_rp(key),"ssh:",5)
        || load8(ssk_id(key)) {return 31;}
    let rc=skt_exports(w,key,alg);
    if !rc {rc=skt_roundtrip(w,key);}
    ssh_sk_free(key);
    if rc {return rc;}
    cr_copy(rp,"ssh:",4);cr_fill(rp+4,65,251);store8(rp+255,0);
    if !skt_point(alg,point) {return 32;}
    let i=0;
    while i<1024 {store8(id+i,i);i=i+1;}
    key=ssh_sk_new(rp,alg,point,id,1024,0);
    if !key || ssh_sk_uv(key) || !crypto_equal(ssh_sk_rp(key),rp,256)
        || !crypto_equal(ssk_id(key),id,1024) {return 33;}
    rc=skt_roundtrip(w,key);
    ssh_sk_free(key);
    return rc;
}
fn skt_invalid(w) {
    let pub=w+512;
    if !skt_point(-8,pub) {return 40;}
    cr_copy(w,"ssh:",4);cr_fill(w+4,65,252);
    if ssh_sk_new(w,-8,pub,"x",1,0) || ssh_sk_new(0,-8,pub,"x",1,0)
        || ssh_sk_new("http:",-8,pub,"x",1,0) || ssh_sk_new("ssh:a\n",-8,pub,"x",1,0)
        || ssh_sk_new("ssh:a b",-8,pub,"x",1,0) || ssh_sk_new("ssh",-8,pub,"x",1,0)
        || ssh_sk_new("ssh:",-9,pub,"x",1,0) || ssh_sk_new("ssh:",-8,pub,"x",1,2)
        || ssh_sk_new("ssh:",-8,pub,"x",0,0) || ssh_sk_new("ssh:",-8,pub,"x",1025,0)
        || ssh_sk_new("ssh:",-8,pub,0,1,0) || ssh_sk_new("ssh:",-8,0,"x",1,0) {return 41;}
    cr_fill(pub,0,64);
    if ssh_sk_new("ssh:",-7,pub,"x",1,0) || ssh_sk_new("ssh:",-8,pub,"x",1,0) {return 42;}
    if ssh_sk_free(0) || ssh_sk_rp(0) || ssh_sk_uv(0) || ssh_sk_save(0,"")
        || ssh_sk_line(0,w,100)!= -1 || ssh_sk_public(0,w,100)!= -1
        || ssh_sk_load(0,0,0) || ssh_sk_load("",0,0) || ssh_sk_load(w,w,1048577)
        || ssh_sk_load(w,0,1) || ssh_sk_load(w,w,-1) {return 43;}
    return 0;
}
// One-byte Ed25519 handle re-encrypted by ssh-keygen -p -a 1 with
// passphrase "test". The 249-byte binary is smaller than a seed record.
fn skt_encrypted(w) {
    let text="b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABDihwxmoyTBnLM2FSF1C5LRAAAAAQAAAAEAAABKAAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1EaAAAABHNzaDoAAABguNRZVZOweuGHidN4e5o+IKNhYH0PCJeRU8fjwM/JcjN0mU/B3N/ts3QEl5jL5BJytL8R/3hCpdN2qwOUcFrW/FlVGAsRDSX9PCyG56oEb87UP+9PCg7cbvRy4/K1UaSb";
    let p=w+4096;let n=crypto_unbase64(text,sw_len(text),p,512);
    if n!=249 || ssk_binary(w,p,n,0,0) || ssk_binary(w,p,n,"tesu",4) {return 50;}
    if crypto_unbase64(text,sw_len(text),p,512)!=n {return 51;}
    cr_store32be(p+63,257);
    if ssk_binary(w,p,n,"test",4) {return 52;}
    cr_store32be(p+63,1);
    let key=ssk_binary(w,p,n,"test",4);
    if !key || !ssh_sk_uv(key) || load64(key+16)!=1 || load8(ssk_id(key))!=120 {return 53;}
    let rc=skt_exports(w,key,-8);
    ssh_sk_free(key);return rc;
}
fn skt_native(w) {
    if syscall(10,w+24576,4096,0,0,0,0) {return 54;}
    let rc=skt_invalid(w);
    if !rc {rc=skt_cases(w,-7);}
    if !rc {rc=skt_cases(w,-8);}
    if !rc {rc=skt_encrypted(w);}
    return rc;
}
// Optional interop peer. A path and optional new output path come from
// argv. Read the test passphrase on stdin and emit only a public line.
fn skt_peer(w,path,target) {
    let n=0;let got=1;
    while got {
        got=syscall(0,0,w+n,4096-n,0,0,0);
        if got>0 {n=n+got;if n>=4096 {return 60;}}
        else if got<0 && got!= -4 {return 61;}
    }
    let key=ssh_sk_load(path,w,n);if !key {return 0;}
    let rc=0;
    if !target || ssh_sk_save(key,target) {
        let size=ssh_sk_line(key,w+4096,1024);
        if size<1 || syscall(1,1,w+4096,size,0,0,0)!=size {rc=62;}
    }
    ssh_sk_free(key);return rc;
}
fn main(argc,argv) {
    let w=cr_alloc(28672);if !w {return 63;}
    let rc=64;
    if argc==1 {rc=skt_native(w);}
    if argc==2 || argc==3 {rc=skt_peer(w,load64(argv+8),load64(argv+16));}
    cr_free(w,24576);
    syscall(11,w+24576,4096,0,0,0,0);
    return rc;
}
