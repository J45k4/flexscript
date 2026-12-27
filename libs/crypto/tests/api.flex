// Named-import smoke test. Compile with FLEXSCRIPT_LIB set to this checkout.
import "crypto";

fn main() {
    let v=alloc(1024);
    if v<=0 {return 1;}
    let c=v+64;
    let opened=v+128;
    let key=v+192;
    let nonce=v+224;
    let tag=v+240;
    let secret=v+256;
    let pub=v+288;
    let sig=v+320;
    if !crypto_random(secret,32) || !crypto_random(nonce,12) {return 2;}
    if !crypto_sha256("payload",7,v) || !crypto_sha512(v,32,c) {return 3;}
    if !crypto_sha3_256(c,64,v) || !crypto_blake3(v,32,c) {return 4;}
    if !crypto_hkdf_sha256(c,32,secret,32,"test",4,key,32) {return 5;}
    if !crypto_chacha20poly1305_seal(key,nonce,"header",6,"test",4,c,tag) {return 6;}
    if !crypto_chacha20poly1305_open(key,nonce,"header",6,c,4,tag,opened)
        || !crypto_equal(opened,"test",4) {return 7;}
    if !crypto_ed25519_public(secret,pub) || !crypto_ed25519_sign(secret,c,4,sig)
        || !crypto_ed25519_verify(pub,c,4,sig) {return 8;}
    return !crypto_wipe(v,1024);
}
