import "../../crypto/kdf.flex";

// FIPS 180-4, RFC 4231 case 1 and independent hashlib/hmac vectors.
// Use byte ramps wrapping at 256 for the split and derivation fixtures.
fn test384_hex(out,n,hex,expected) {
    return !load8(hex+n*2) && crypto_unhex(hex,n*2,expected,n)==n && crypto_equal(out,expected,n);
}
fn test384_split(w,p,n,hex) {
    let c=w+1;let out=c+crypto_sha384_size()+2;let expected=out+49;
    store8(c-1,165);store8(out-2,90);store8(out-1,123);store8(out+48,200);
    if !crypto_sha384(p,n,out) || !test384_hex(out,48,hex,expected) {return 0;}
    let i=0;
    while i<=n {
        if !crypto_sha384_init(c) || !crypto_sha384_update(c,p,i)
            || crypto_sha512_update(c,0,0) || crypto_sha512_final(c,out)
            || !crypto_sha384_update(c,p+i,n-i) || !crypto_sha384_final(c,out)
            || crypto_sha384_final(c,out) || !crypto_equal(out,expected,48) {return 0;}
        if load8(c-1)!=165 || load8(out-2)!=90 || load8(out-1)!=123 || load8(out+48)!=200 {return 0;}
        i=i+1;
    }
    let j=0;
    while j<crypto_sha384_size() {if load8(c+j) {return 0;}j=j+1;}
    return 1;
}
fn test384_run(w) {
    let p=w+1200;let i=0;
    while i<257 {store8(p+i,i);i=i+1;}
    if !test384_split(w,p,0,"38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da274edebfe76f65fbd51ad2f14898b95b") {return 1;}
    if !test384_split(w,"abc",3,"cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7") {return 2;}
    if !test384_split(w,p,111,"f5f9fe110d809d34029de262a01b208356caec6e054c7f926b2591f6c9780579d4b59f5578c6f531a84f158a33660cef") {return 3;}
    if !test384_split(w,p,112,"33ba080ec0ccb378e4e95fed3b26c23aa1a280476e007519ee47f60cd9c5c8a65d627259a9aa2fd33ca06d3c14ee5548") {return 4;}
    if !test384_split(w,p,127,"d5fcfe2fcf6b3ef375ede37c8123d9b78065fecc1d55197e2f7721e6e9a93d0ba4d7fd15f9b96dea2744df24141ba2ef") {return 5;}
    if !test384_split(w,p,128,"ca2385773319124534111a36d0581fc3f00815e907034b90cff9c3a861e126a741d5dfcff65a417b6d7296863ac0ec17") {return 6;}
    if !test384_split(w,p,129,"ef49ae5b9ad51433d00323528d81ea8d2e4d2b507dbd9f1cb84f952b66249a788b1c89fcdb77a0db9f1feb901d47fc73") {return 7;}
    if !test384_split(w,p,257,"601cf6212265e735247e224c5a4a323acfb6cf0fbf59b11bd4e7bcf3e5cba09489f9d0b1a5db70d3856864b22ecd180a") {return 8;}
    let out=w+1501;let prk=w+200;
    cr_fill(w,11,20);
    if !crypto_hmac_sha384(w,20,"Hi There",8,out) || !test384_hex(out,48,
        "afd03944d84895626b0825f4ab46907f15f9dadbe4101ec682aa034c7cebc59cfaea9ea9076ede7f4af152e8b2fa9cb6",w+64) {return 9;}
    // 100-byte HMAC key is longer than two SHA-384 digests but fits one block.
    if !crypto_hkdf_extract_sha384(p,100,p,257,prk) || !test384_hex(prk,48,
        "63d1b16063e1dc150e70734f7fad8559f5a1fb922304509efb77dd05814a0832bbd2fcdf6853ede7642f07a732df8664",w+64) {return 10;}
    store8(out+97,85);
    if !crypto_hkdf_expand_sha384(prk,48,"info",4,out,97) || load8(out+97)!=85 || !test384_hex(out,97,
        "765747117c887f3b559e4081cacd47ffb5578b8a174ef0ec5f90a07b652c26f4ba145e114d1c5a81869f6ecd62b00a3dd995e431ad1e62ae6ef2c76849d780aabd5fb702c6375872f57fb97813d471d72e3b4ce7f0177de81e5f60df1817695d58",w+64) {return 11;}
    store8(out+12240,90);
    if !crypto_hkdf_sha384(p,100,p,257,"info",4,out,12240) || load8(out+12240)!=90
        || !crypto_equal(out,w+64,97) || !crypto_sha384(out,12240,w)
        || !test384_hex(w,48,"d10bcaf50367e06be66ff72c174e8f2ee156da69e88864242648247a614c0f0c781db1aad668294ed66c68ec480d436a",w+64) {return 12;}
    if crypto_hkdf_sha384(p,100,p,257,"info",4,out,12241) || crypto_hkdf_expand_sha384(prk,47,0,0,out,1)
        || crypto_hmac_sha384(p,1,p,257,p) || crypto_sha384(0,1,out) || crypto_sha384(p,1,0) {return 13;}
    if !crypto_pbkdf2_sha384(p,129,p,257,17,out,77) || !test384_hex(out,77,
        "2f60aa71eda1d37da96ca7a022d7ed047abadba82d949681f2548d7e5b5724a9cc6a5bce850404a82cbbab76bdb62ba18bcf164ee579717259968b7ed2d812345a102ed9eb33eba939deef50fa",w+64) {return 14;}
    if !crypto_sha512_init(w) || crypto_sha384_update(w,p,257) || crypto_sha384_final(w,out) {return 15;}
    return 0;
}
fn main() {
    let w=cr_alloc(16384);if !w {return 16;}
    let result=test384_run(w);
    cr_free(w,16384);
    return result;
}
