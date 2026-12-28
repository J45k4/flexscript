// The last byte of each advertised input and output immediately precedes
// a Linux PROT_NONE page or the end of a checked object. This also covers
// zero-length inputs and unaligned final blocks. All test data is synthetic.
import "crypto";
import "crypto/aes-x86.flex";

fn buffer_hashes(end,output,context) {
    let n=0;
    while n<=171 {
        let p=end-n;
        // Check the shared copy independently of the comparison helper.
        // This exercises both ends of each partial 16-byte transfer.
        let dst=output-n;
        cr_fill(dst-1,0x55,n+1);
        if cr_copy(dst,p,n)!=dst || load8(dst-1)!=0x55 {return 10;}
        let i=0;
        while i<n {
            if load8(dst+i)!=load8(p+i) {return 14;}
            i=i+1;
        }
        if !crypto_sha256(p,n,output-32) || !crypto_sha512(p,n,output-64) {return 1;}
        if !crypto_sha3_224(p,n,output-28) || !crypto_shake128(p,n,output-n,n) {return 2;}
        if !crypto_blake2b(p,n,output-33,33) || !crypto_blake3_xof(p,n,output-n,n) {return 3;}
        let ctx=context-crypto_sha512_size();
        if !crypto_sha512_init(ctx) || !crypto_sha512_update(ctx,p,n) ||
            !crypto_sha512_final(ctx,output-64) {return 4;}
        ctx=context-crypto_shake256_size();
        if !crypto_shake256_init(ctx) || !crypto_shake256_update(ctx,p,n) ||
            !crypto_shake256_final(ctx,output-n,n) {return 5;}
        ctx=context-crypto_blake3_size();
        if !crypto_blake3_init(ctx) || !crypto_blake3_update(ctx,p,n) ||
            !crypto_blake3_final(ctx,output-32) {return 6;}
        let size=crypto_base64_size(n);
        if crypto_base64(p,n,output-size,size)!=size ||
            crypto_unbase64(output-size,size,context-n,n)!=n || !crypto_equal(p,context-n,n) {return 7;}
        if crypto_hex(p,n,output-2*n,2*n)!=2*n ||
            crypto_unhex(output-2*n,2*n,context-n,n)!=n || !crypto_equal(p,context-n,n) {return 8;}
        if !crypto_wipe(output-n,n) {return 9;}
        n=n+1;
    }
    return 0;
}

fn buffer_records(end,output,key,nonce,tag,header) {
    let n=0;
    while n<=129 {
        let p=end-n;
        let dst=output-n;
        cr_store32be(nonce+8,n);
        if !crypto_chacha20poly1305_seal(key,nonce,header-17,17,p,n,dst,tag) ||
            !crypto_chacha20poly1305_open(key,nonce,header-17,17,dst,n,tag,dst) ||
            !crypto_equal(p,dst,n) {return 11;}
        cr_store32be(nonce+8,n+256);
        if !crypto_aes_gcm_seal(key+16,16,nonce,header-n,n,p,n,dst,tag) ||
            !crypto_aes_gcm_open_x86(key+16,16,nonce,header-n,n,dst,n,tag,dst) ||
            !crypto_equal(p,dst,n) {return 12;}
        cr_store32be(nonce+8,n+512);
        if !crypto_aes_gcm_seal_x86(key,32,nonce,header-1,1,p,n,dst,tag) ||
            !crypto_aes_gcm_open(key,32,nonce,header-1,1,dst,n,tag,dst) ||
            !crypto_equal(p,dst,n) {return 13;}
        n=n+1;
    }
    return 0;
}

fn buffer_keys(msg,output,key,pub,sig,salt) {
    if !crypto_x25519_public(key,pub-32) || !crypto_x25519(key,pub-32,output-32) {return 21;}
    if !crypto_ed25519_public(key,pub-32) || !crypto_ed25519_sign(key,msg-17,17,sig-64)
        || !crypto_ed25519_verify(pub-32,msg-17,17,sig-64) {return 22;}
    if !crypto_p256_public(key,pub-64) || !crypto_p256(key,pub-64,output-32)
        || !crypto_p256_sign(key,msg-32,sig-64) || !crypto_p256_verify(pub-64,msg-32,sig-64) {return 23;}
    if !crypto_hmac_sha512(key,32,msg-129,129,output-64) ||
        !crypto_hkdf_sha256(salt-16,16,key,32,msg-63,63,output-33,33) ||
        !crypto_pbkdf2_sha512(key,32,salt-16,16,2,output-65,65) ||
        !crypto_argon2id(key,32,salt-16,16,8,1,1,output-32,32) {return 24;}
    return 0;
}

fn buffer_input(input) {
    let i=0;
    while i<171 {store8(input-171+i,37*i+9);i=i+1;}
    return 0;
}
fn buffer_cases(input,output,key,a,b,c) {
    let ret=buffer_hashes(input,output,a);
    if !ret {ret=buffer_records(input,output,key,a-12,b-16,c);}
    if !ret {ret=buffer_keys(input,output,key,a,b,c);}
    return ret;
}
fn buffer_pages() {
    let base=cr_alloc(49152);
    if !base {return 30;}
    let i=0;
    while i<6 {
        let p=base+8192*i;
        cr_fill(p,1+i,4096);
        if syscall(10,p+4096,4096,0,0,0,0)!=0 {return 31;}
        i=i+1;
    }
    let input=base+4096;
    let output=input+8192;
    let key=output+8192-32;
    let a=input+24576;
    let b=input+32768;
    let c=input+40960;
    buffer_input(input);
    if syscall(10,base,4096,1,0,0,0)!=0 {return 32;}
    let ret=buffer_cases(input,output,key,a,b,c);
    if syscall(10,base,49152,3,0,0,0)!=0 {return 33;}
    cr_free(base,49152);
    return ret;
}

// Checked programs cannot call mprotect. Give the six buffers separate
// exact bounds, then check that the source bytes have been preserved.
fn buffer_objects() {
    let size=crypto_blake3_size();
    let src=cr_alloc(171);let dst=cr_alloc(342);let key=cr_alloc(32);
    let ctx=cr_alloc(size);let sig=cr_alloc(64);let aad=cr_alloc(129);
    if !src || !dst || !key || !ctx || !sig || !aad {return 30;}
    buffer_input(src+171);
    cr_fill(dst,2,342);cr_fill(key,3,32);cr_fill(ctx,4,size);
    cr_fill(sig,5,64);cr_fill(aad,6,129);
    let ret=buffer_cases(src+171,dst+342,key,ctx+size,sig+64,aad+129);
    buffer_input(dst+171);
    if !crypto_equal(src,dst,171) {ret=32;}
    cr_free(src,171);cr_free(dst,342);cr_free(key,32);
    cr_free(ctx,size);cr_free(sig,64);cr_free(aad,129);
    return ret;
}
fn main(argc,argv) {
    if argc==1 {return buffer_pages();}
    if argc!=2 {return 34;}
    let arg=load64(argv+8);let i=0;
    while load8(arg+i) {i=i+1;}
    if i!=17 || !crypto_equal(arg,"--checked-objects",17) {return 34;}
    return buffer_objects();
}
