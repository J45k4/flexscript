// One wipeable snapshot per file offer. Keep the public envelope intact
// from the unsigned request through verification of the signed request.
import "keys.flex";
import "identity-rsa.flex";
import "kex.flex";

// The first 288 bytes hold two Linux stat records, then the parsed view:
// 0 cipher block size, 8 plain key ID, 16/24 public blob, 32/40 private
// section, 48 temporary cursor, 80/88 accepted blob, 96/104 agent key.
// The decoded key replaces its armor.
fn si_raw(w) {return w+288;}
fn si_pass(w) {return si_raw(w)+65544;}
fn si_secret(w) {return si_pass(w)+4096;}
fn si_signature(w) {return si_secret(w)+sir_size();}
fn si_certificate(w) {return si_signature(w)+3200;}
fn si_subject(w) {return si_certificate(w)+32768;}
fn si_size() {return si_subject(0)+2048;}

// This read is shared with the OpenSSH security-key loader. Require
// O_NOFOLLOW, effective ownership, a single link, 0400/0600 and stable
// metadata around a complete read. Never reopen the key after PK_OK.
fn scl_identity_read(path,w) {
    if !path {return 0;}
    let fd=syscall(2,path,0xa0900,0,0,0,0);
    if fd<0 {return 0;}
    let p=si_raw(w);let n=skey_read(fd,w,p);
    if syscall(3,fd,0,0,0,0,0) || !n {return 0;}
    return skey_unarmor(p,n,p);
}
// All three records need checkints, the public fields, at least one
// private field and a comment length. RSA stores n and e in reverse order.
fn si_frame(id,bn,n,block) {
    if (block!=8 && block!=16) || n<1 || n>65536 || (n&(block-1)) {return 0;}
    if id==1 {return bn==51 && n>=131;}
    if id==2 {return bn==104 && n>=121;}
    return id==3 && bn>=277 && bn<=1049 && n>=bn+32;
}
fn si_envelope(w,n) {
    let p=si_raw(w);
    if !skey_size(n) {return 0;}
    let block=skey_profile(p,n);if !block {return 0;}
    let off=35;if block==16 {off=67;}
    let c=sw_begin(w+48,p+off,n-off);
    if sw_get32(c)!=1 {return 0;}
    let blob=sw_field(c);let bn=sw_length(c);
    let priv=sw_field(c);let size=sw_length(c);
    if !blob || !priv || sw_left(c)!=0 {return 0;}
    let id=shk_plain_id(blob,bn);
    if !si_frame(id,bn,size,block) {return 0;}
    store64(w,block);store64(w+8,id);
    store64(w+16,blob);store64(w+24,bn);
    store64(w+32,priv);store64(w+40,size);
    return block;
}
fn si_ec_key(c,blob,bn,key) {
    let inner=sw_take(c,bn);
    return bn==104 && inner && crypto_equal(inner,blob,bn)
        && shk_scalar(c,key) && crypto_p256_public(key,key+32)
        && crypto_equal(key+32,blob+40,64);
}
fn si_unlock(w,pass,pn) {
    let block=load64(w);let id=load64(w+8);
    let blob=load64(w+16);let bn=load64(w+24);
    let priv=load64(w+32);let size=load64(w+40);let key=si_secret(w);
    if !si_frame(id,bn,size,block) || pn>1048576 || !cr_span(pass,pn) {return 0;}
    let p=si_raw(w);
    if block==16 && !skey_decrypt(priv,size,pass,pn,p+47,cr_load32be(p+63)) {return 0;}
    if id==1 {return skey_private(priv,size,block,blob,key);}
    if cr_load32be(priv)!=cr_load32be(priv+4) {return 0;}
    let c=sw_begin(w+48,priv+8,size-8);
    if id==2 {
        if !si_ec_key(c,blob,bn,key) {return 0;}
    }else if !sir_key(c,blob,bn,key) {return 0;}
    let comment=sw_get32(c);let left=sw_left(c);
    return left>=0 && skey_tail(priv+size-left,left,comment,block);
}
// Keep only the parsed signing key and public fields. Discard decrypted
// bytes, leftover armor and the local prompt buffer before the next I/O.
// A caller-supplied passphrase is borrowed and never wiped here.
fn si_load(w,pass,pn) {
    let ok=si_unlock(w,pass,pn);
    let priv=load64(w+32);
    crypto_wipe(priv,si_secret(w)-priv);
    return ok;
}

// A certificate changes the outer userauth algorithm only. OpenSSH
// carries the ordinary algorithm name inside the signature string.
fn si_sig_id(id) {
    if id<1 || id>8 {return 0;}
    if id>4 {return id-4;}
    return id;
}
fn si_algorithm(key_id,id) {
    let sig=si_sig_id(id);
    if !sig || key_id!=sig-(sig==4) {return 0;}
    return sig;
}
// Two minimal positive mpints, each at most 37 bytes including length.
fn si_ecdsa(key,msg,n,out,tmp) {
    if !crypto_sha256(msg,n,tmp) || !crypto_p256_sign(key,tmp,tmp+32) {return 0;}
    let r=kx_mpint(out,tmp+32);if !r {return 0;}
    let s=kx_mpint(out+r,tmp+64);if !s {return 0;}
    return r+s;
}
// Use a private staging cursor, 2048 bytes for the SSH signature, 1024
// raw bytes and 96 bytes for ECDSA. The caller verifies before publishing.
fn si_candidate(w,id,msg,n) {
    let sig=si_algorithm(load64(w+8),id);if !sig {return 0;}
    let key=si_secret(w);let buf=si_signature(w);let raw=buf+2080;
    let size=0;
    if sig==1 {
        if crypto_ed25519_sign(key,msg,n,raw) {size=64;}
    }else if sig==2 {size=si_ecdsa(key,msg,n,raw,raw+1024);}
    else {size=sir_candidate(key,sig,msg,n,raw);}
    let c=sw_begin(buf,buf+32,2048);
    if !size || !sw_text(c,shk_name(sig)) || !sw_string(c,raw,size) {return 0;}
    return sw_size(c);
}
