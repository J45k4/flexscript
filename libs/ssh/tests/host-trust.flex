// Native certificate policy checks and the public-blob reader used by
// tests/ssh/host-trust.py. The optional driver never receives secret keys.
import "../hosts.flex";

// Build an Ed25519 host certificate with explicit principals and an
// unlimited upper time bound so the offline test has no expiry date.
fn shtest_certificate(w,blob,ca,key) {
    let c=sw_begin(w,blob,1024);let seed=w+32;let sig=w+64;
    cr_fill(seed,17,32);
    if !crypto_ed25519_public(seed,w+128) {return 0;}
    shost_encode_ed(w+128,ca);
    cr_fill(seed,42,32);
    if !crypto_ed25519_public(seed,w+128) {return 0;}
    shost_encode_ed(w+128,key);
    sw_text(c,"ssh-ed25519-cert-v01@openssh.com");sw_string(c,seed,32);
    sw_string(c,key+19,32);sw_quad(c,7);sw_word(c,2);sw_text(c,"native");
    sw_word(c,26);sw_text(c,"other.test");sw_text(c,"box.test");
    sw_quad(c,0);sw_quad(c,-1);
    sw_text(c,"");sw_text(c,"");sw_text(c,"");sw_string(c,ca,51);
    cr_fill(seed,17,32);
    if !sw_ok(c) || !crypto_ed25519_sign(seed,blob,sw_size(c),sig) || !sw_ed_put(c,sig,64) {return 0;}
    return sw_size(c);
}
fn shtest_record(c,prefix,key,n) {
    let a=cr_load32be(key);let size=crypto_base64_size(n);
    if !sw_bytes(c,prefix,sw_len(prefix)) || !sw_bytes(c,key+4,a) || !sw_byte(c,32) {return 0;}
    let digits=sw_take(c,size);
    return digits && crypto_base64(key,n,digits,size)==size && sw_byte(c,10);
}
fn shtest_native(w,clock) {
    let ca=w+160;let key=w+224;let blob=w+288;let file=w+1312;
    let bn=shtest_certificate(w,blob,ca,key);
    if !bn {return 1;}
    let c=sw_begin(w,file,4096);let host="BoX.TeSt";
    if !shtest_record(c,"@cert-authority [*.test]:2222,![dev.test]:2222 ",ca,51) {return 2;}
    let good=sw_size(c);
    if ssh_known_blob_check(file,good,host,2222,blob,bn)!=clock
        || ssh_known_blob_check(file,good,"wrong.test",2222,blob,bn)
        || ssh_known_blob_check(file,good,host,22,blob,bn)
        || ssh_known_blob_check(file,good,host,2222,ca,51)
        || ssh_known_blob_check(file,good,host,2222,key,51) {return 3;}
    let i=0;
    while i<3 {
        let p=ca;let n=51;
        if i==1 {p=key;}
        if i==2 {p=blob;n=bn;}
        sw_begin(c,file+good,4096-good);
        if !shtest_record(c,"@revoked * ",p,n)
            || ssh_known_blob_check(file,good+sw_size(c),host,2222,blob,bn) {return 4;}
        i=i+1;
    }
    sw_begin(c,file,4096);
    if !shtest_record(c,"* ",ca,51) || !shtest_record(c,"* ",key,51) || !shtest_record(c,"* ",blob,bn)
        || ssh_known_blob_check(file,sw_size(c),host,2222,blob,bn)
        || !ssh_known_blob_check(file,sw_size(c),host,2222,key,51) {return 5;}
    if ssh_known_blob_check(file,sw_size(c),host,2222,0,51)
        || ssh_known_blob_check(file,sw_size(c),host,2222,blob,0)
        || ssh_known_blob_check(file,sw_size(c),host,2222,blob,32769)
        || ssh_known_blob_check(file,sw_size(c),host,2222,0x7ffffffffffffff0,51)
        || ssh_known_blob_check(file,1048577,host,2222,key,51)
        || ssh_known_blob_check(0,128,host,2222,key,51) {return 6;}
    return 0;
}

// Check the public file and byte-buffer APIs independently. Return 0 for
// agreement on trust, 1 for agreement on rejection, >1 for a test failure.
fn shtest_file(path,host,port,raw) {
    let blob=shost_file(raw,32769);if !blob {return 7;}
    let bn=load64(blob);
    let disk=ssh_known_host_blob(path,host,port,blob+8,bn);
    let file=shost_file(path,1048577);let memory=0;
    if file {
        memory=ssh_known_blob_check(file+8,load64(file),host,port,blob+8,bn);
        cr_free(file,load64(file)+9);
    }
    cr_free(blob,bn+9);
    if disk!=memory || (disk!=0 && disk!=1) {return 8;}
    return !disk;
}
fn main(argc,argv) {
    if argc==1 || (argc==2 && sw_eq(load64(argv+8),sw_len(load64(argv+8)),"--no-clock")) {
        let w=cr_alloc(5408);if !w {return 9;}
        let code=shtest_native(w,argc==1);
        cr_free(w,5408);
        return code;
    }
    if argc!=5 {return 10;}
    let p=load64(argv+24);let port=0;
    while load8(p) {
        let c=load8(p);if c<48 || c>57 || port>65535 {return 10;}
        port=port*10+c-48;p=p+1;
    }
    return shtest_file(load64(argv+8),load64(argv+16),port,load64(argv+32));
}
