// The expected SHA-256 digests cover ciphertext || tag in case order.
// Regenerate with tests/crypto/aead-reference.py and an independent provider.
// Test-only deterministic keys and nonces. No provider is linked here.
import "../aes-x86.flex";
import "../chacha.flex";
import "../sha2.flex";
import "../sha3.flex";

fn ad_length(i) {
    if i<256 {return i;}
    if i<480 {return 256+(i*457)%1024;}
    // Both sides of power-of-two boundaries, ending at 65536.
    return (1<<(6+(i-480)/3))+(i%3)-1;
}

fn ad_cases(p,mode,hw,expected) {
    let kn=32;
    if !mode {kn=16;}
    let key=p+9;
    let nonce=key+kn;
    let aad=nonce+12;
    let cipher=aad+8192+65536;
    let ctx=cipher+65536+16;
    let digest=ctx+crypto_sha256_size();
    if !crypto_sha256_init(ctx) {return 1;}
    cr_store32le(p,mode);
    let i=0;
    while i<512 {
        let an=(i*163)%257;
        if i==511 {an=8192;}
        let n=ad_length(i);
        let msg=aad+an;
        let tag=cipher+n;
        cr_store32le(p+4,i);
        if !crypto_shake128(p,8,key,kn+12+an+n) {return 2;}
        let ok=0;
        if mode==2 {ok=crypto_chacha20poly1305_seal(key,nonce,aad,an,msg,n,cipher,tag);}
        else if hw {ok=crypto_aes_gcm_seal_x86(key,kn,nonce,aad,an,msg,n,cipher,tag);}
        else {ok=crypto_aes_gcm_seal(key,kn,nonce,aad,an,msg,n,cipher,tag);}
        if !ok || !crypto_sha256_update(ctx,cipher,n+16) {return 3;}
        if mode==2 {ok=crypto_chacha20poly1305_open(key,nonce,aad,an,cipher,n,tag,cipher);}
        else if hw {ok=crypto_aes_gcm_open_x86(key,kn,nonce,aad,an,cipher,n,tag,cipher);}
        else {ok=crypto_aes_gcm_open(key,kn,nonce,aad,an,cipher,n,tag,cipher);}
        if !ok || !crypto_equal(msg,cipher,n) {return 4;}
        i=i+1;
    }
    if !crypto_sha256_final(ctx,digest) || crypto_unhex(expected,64,digest+32,32)!=32 {return 5;}
    if !crypto_equal(digest,digest+32,32) {return 6;}
    return 0;
}

fn main() {
    let size=9+32+12+8192+65536+65536+16+crypto_sha256_size()+64;
    let p=cr_alloc(size);
    if !p {return 1;}
    let a="f10784a007061c8907b69d5ef87f324f43e63d30360a9ce271037005724d34ba";
    let b="45315c90dbf77b8876f3e72459c136ca049f50319eaecda4870bf7fad7593a84";
    let c="985e6fd00398f77d615a462fd09c9c2ba20d9fc8020e342ea4e060df4bc52ac6";
    let err=ad_cases(p,0,0,a);
    if !err {err=ad_cases(p,1,0,b);}
    if !err {err=ad_cases(p,0,1,a);}
    if !err {err=ad_cases(p,1,1,b);}
    if !err {err=ad_cases(p,2,0,c);}
    cr_free(p,size);
    return err;
}
