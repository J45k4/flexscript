import "../p256.flex";

fn cpt_int(dst,s) {return crypto_unhex(s,64,dst,32)==32;}
fn cpt_pair(dst,x,y) {return cpt_int(dst,x) && cpt_int(dst+32,y);}
fn cpt_order(dst) {return cpt_int(dst,"ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551");}
fn cpt_small(dst,v) {cr_fill(dst,0,32);store8(dst+31,v);}
fn cpt_generator(dst) {
    return cpt_pair(dst,
        "6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296",
        "4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5");
}

// RFC 5903 section 8.1. Check both public keys and both ECDH directions.
fn cpt_ecdh(b) {
    let a=b;let z=b+32;let alice=b+64;let bob=b+128;let want=b+192;let out=b+224;
    if !cpt_int(a,"c88f01f510d9ac3f70a292daa2316de544e9aab8afe84049c62a9c57862d1433") ||
       !cpt_int(z,"c6ef9c5d78ae012a011164acb397ce2088685d8f06bf9be0b283ab46476bee53") ||
       !cpt_pair(alice,
        "dad0b65394221cf9b051e1feca5787d098dfe637fc90b9ef945d0c3772581180",
        "5271a0461cdb8252d61f1c456fa3e59ab1f45b33accf5f58389e0577b8990bb3") ||
       !cpt_pair(bob,
        "d12dfb5289c8d4f81208b70270398c342296970a0bccb74c736fc7554494bf63",
        "56fbf3ca366cc23e8157854c13c58d6aac23f046ada30f8353e74f33039872ab") ||
       !cpt_int(want,"d6840f6b42f6edafd13116e0e12565202fef8e9ece7dce03812464d04b9442de") {return 1;}
    if !crypto_p256_validate(alice) || !crypto_p256_validate(bob) {return 2;}
    if !crypto_p256_public(a,out) || !crypto_equal(out,alice,64) {return 3;}
    if !crypto_p256_public(z,out) || !crypto_equal(out,bob,64) {return 4;}
    cr_fill(out,0xa5,64);
    if !crypto_p256(a,bob,out) || !crypto_equal(out,want,32) || load8(out+32)!=0xa5 {return 5;}
    if !crypto_p256(z,alice,out) || !crypto_equal(out,want,32) {return 6;}
    return 0;
}

// RFC 6979 A.2.5 SHA-256. These include both high and low s and a
// leading zero nibble in the second signature's s.
fn cpt_rfc6979(b) {
    let d=b;let pub=b+32;let hash=b+96;let want=b+128;let sig=b+192;
    if !cpt_int(d,"c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721") ||
       !cpt_pair(pub,
        "60fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29fb6",
        "7903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299") ||
       !cpt_pair(want,
        "efd48b2aacb6a8fd1140dd9cd45e81d69d2c877b56aaf991c34d0ea84eaf3716",
        "f7cb1c942d657c41d436c7a1b6e29f65f3e900dbb9aff4064dc4ab2f843acda8") {return 10;}
    if !crypto_p256_public(d,sig) || !crypto_equal(pub,sig,64) {return 11;}
    if !crypto_sha256("sample",6,hash) || !crypto_p256_verify(pub,hash,want) {return 12;}
    if !crypto_p256_sign(d,hash,sig) || !crypto_equal(sig,want,64) {return 13;}
    if !crypto_sha256("test",4,hash) || crypto_p256_verify(pub,hash,sig) {return 14;}
    if !cpt_pair(want,
        "f1abb023518351cd71d881567b1ea663ed3efcf6c5132b354f28d3b0b7d38367",
        "019f4113742a2b14bd25926b49c649155f267e60d3814b4c0cc84250e46f0083") {return 15;}
    if !crypto_p256_sign(d,hash,sig) || !crypto_equal(sig,want,64) || !crypto_p256_verify(pub,hash,sig) {return 16;}
    // bits2octets(n) = bits2octets(0). Compare with the prehashed
    // deterministic P-256 result from OpenSSL via Python cryptography.
    if !cpt_order(hash) || !cpt_pair(want,
        "68897a78df51058b490c6012251c95921abba96e2e488c8cc998942e440db9b7",
        "80587fb387363a1df2c9e83c00f8ca990fc0a55b5e470946499b82ca3b552a87") {return 17;}
    if !crypto_p256_sign(d,hash,sig) || !crypto_equal(sig,want,64) || !crypto_p256_verify(pub,hash,sig) {return 18;}
    cr_fill(hash,0,32);
    if !crypto_p256_sign(d,hash,sig) || !crypto_equal(sig,want,64) || !crypto_p256_verify(pub,hash,sig) {return 19;}
    return 0;
}

// NIST CAVP FIPS 186-4 SigGen.txt, first P-256/SHA-256 case. The digest
// here is SHA-256 of Msg. This vector uses an independently chosen nonce.
fn cpt_cavp(b) {
    let pub=b;let hash=b+64;let sig=b+96;let tmp=b+160;
    if !cpt_pair(pub,
        "1ccbe91c075fc7f4f033bfa248db8fccd3565de94bbfb12f3c59ff46c271bf83",
        "ce4014c68811f9a21a1fdb2c0e6113e06db7ca93b7404e78dc7ccd5ca89a4ca9") ||
       !cpt_int(hash,"44acf6b7e36c1342c2c5897204fe09504e1e2efb1a900377dbc4e7a6a133ec56") ||
       !cpt_pair(sig,
        "f3ac8061b514795b8843e3d6629527ed2afd6b1f6a555a7acabb5e6f79c8c2ac",
        "8bf77819ca05a6b2786c76262bf7371cef97b218e96f175a3ccdda2acc058903") {return 20;}
    if !crypto_p256_verify(pub,hash,sig) {return 21;}
    if !cpt_generator(tmp) || crypto_p256_verify(tmp,hash,sig) {return 22;}
    let i=0;
    while i<64 {
        cr_copy(tmp,sig,64);
        store8(tmp+i,load8(tmp+i)^1);
        if crypto_p256_verify(pub,hash,tmp) {return 23;}
        i=i+1;
    }
    i=0;
    while i<64 {
        cr_copy(tmp,sig,64);
        cr_fill(tmp+i,0,32);
        if crypto_p256_verify(pub,hash,tmp) {return 24;}
        if !cpt_order(tmp+i) || crypto_p256_verify(pub,hash,tmp) {return 25;}
        cr_fill(tmp+i,255,32);
        if crypto_p256_verify(pub,hash,tmp) {return 26;}
        i=i+32;
    }
    store8(pub+63,load8(pub+63)^1);
    if crypto_p256_validate(pub) || crypto_p256_verify(pub,hash,sig) {return 27;}
    return 0;
}

// Boundary cases checked with OpenSSL. Verification must reduce x mod n
// and reject an infinite sum. A zero x-coordinate is legal on this curve.
fn cpt_points(b) {
    let pub=b;let hash=b+64;let sig=b+96;let d=b+160;let out=b+192;let guard=b+256;
    if !cpt_pair(pub,
        "ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632554",
        "b7b0f3ef25bcb11057f7ba76eb0cd78ea285aba2e67538111ce200179e4a2dc0") {return 30;}
    cpt_small(hash,0);cpt_small(sig,3);cpt_small(sig+32,3);
    if !crypto_p256_verify(pub,hash,sig) {return 31;}
    if !cpt_generator(pub) || !cpt_order(hash) {return 32;}
    store8(hash+31,0x50);cpt_small(sig,1);cpt_small(sig+32,1);
    if crypto_p256_verify(pub,hash,sig) {return 33;}
    cpt_small(d,1);
    if !crypto_p256_public(d,out) || !crypto_equal(out,pub,64) {return 34;}
    if !cpt_int(pub+32,"b01cbd1c01e58065711814b583f061e9d431cca994cea1313449bf97c840ae0a") ||
       !crypto_p256_public(hash,out) || !crypto_equal(out,pub,64) {return 35;}
    cpt_small(pub,0);
    if !cpt_int(pub+32,"66485c780e2f83d72433bd5d84a06bb6541c2af31dae871728bf856a174f93f4") ||
       !crypto_p256_validate(pub) || !crypto_p256(d,pub,out) || !crypto_equal(pub,out,32) {return 36;}
    // x=p would equal the preceding valid point if silently reduced.
    cr_fill(out,0xa5,64);cr_fill(guard,0xa5,64);
    if !cpt_int(pub,"ffffffff00000001000000000000000000000000ffffffffffffffffffffffff") ||
       crypto_p256_validate(pub) || crypto_p256(d,pub,out) || !crypto_equal(out,guard,64) {return 37;}
    cr_copy(pub+32,pub,32);cpt_small(pub,1);
    if crypto_p256_validate(pub) || crypto_p256(d,pub,out) || !crypto_equal(out,guard,64) {return 38;}
    cr_fill(pub,0,64);
    if crypto_p256_validate(pub) || crypto_p256(d,pub,out) || !crypto_equal(out,guard,64) {return 39;}
    return 0;
}

fn cpt_bad_secret(d,pub,hash,out,guard) {
    if crypto_p256_public(d,out) || !crypto_equal(out,guard,64) {return 0;}
    if crypto_p256(d,pub,out) || !crypto_equal(out,guard,64) {return 0;}
    return !crypto_p256_sign(d,hash,out) && crypto_equal(out,guard,64);
}
fn cpt_reject(b) {
    let d=b;let hash=b+32;let pub=b+64;let out=b+128;let guard=b+192;let saved=b+256;
    if !cpt_generator(pub) {return 40;}
    cr_fill(out,0xa5,64);cr_fill(guard,0xa5,64);cr_fill(hash,0x37,32);
    cpt_small(d,0);
    if !cpt_bad_secret(d,pub,hash,out,guard) {return 41;}
    if !cpt_order(d) || !cpt_bad_secret(d,pub,hash,out,guard) {return 42;}
    store8(d+31,0x52);
    if !cpt_bad_secret(d,pub,hash,out,guard) {return 43;}
    cr_fill(d,255,32);
    if !cpt_bad_secret(d,pub,hash,out,guard) {return 44;}
    cpt_small(d,1);
    cr_copy(saved,b,192);
    if crypto_p256_public(0,out) || crypto_p256_public(d,0) || crypto_p256_validate(0) ||
       crypto_p256(d,0,out) || crypto_p256(0,pub,out) || crypto_p256(d,pub,0) {return 45;}
    if crypto_p256_sign(d,0,out) || crypto_p256_sign(0,hash,out) || crypto_p256_sign(d,hash,0) ||
       crypto_p256_verify(0,hash,out) || crypto_p256_verify(pub,0,out) || crypto_p256_verify(pub,hash,0) {return 46;}
    let end=0x7ffffffffffffff0;
    if crypto_p256_validate(end) || crypto_p256_public(end,out) || crypto_p256(d,end,out) ||
       crypto_p256_verify(pub,hash,end) || crypto_p256_sign(d,hash,end) || crypto_p256_public(d,-1) {return 47;}
    if crypto_p256_public(d,d) || crypto_p256_public(d,d+31) || crypto_p256(d,pub,pub+63) ||
       crypto_p256(d,pub,d) || crypto_p256_sign(d,hash,d) || crypto_p256_sign(d,hash,hash+31) {return 48;}
    if !crypto_equal(saved,b,192) {return 49;}
    return 0;
}

// Exercise the exceptional signing paths directly. The first nonce is
// RFC 6979 A.2.5. The second follows section 3.2 h.3 after a rejection,
// independently computed with Python hmac.digest and SHA-256.
fn cpt_retry(p,b) {
    let d=p+5184;let z=p+5312;let r=p+5376;let state=p+5952;
    let secret=b;let hash=b+32;let nonce=b+64;
    if !cpt_int(secret,"c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721") ||
       !crypto_sha256("sample",6,hash) {return 50;}
    cp256_unpack(z,hash);
    if !cp256_rfc_init(state,secret,z) || !cp256_rfc_next(state) ||
       !cpt_int(nonce,"a6e3c57dd01abe90086538398355dd4c3b17aa873382b0f24d6129493d8aad60") ||
       !crypto_equal(state+32,nonce,32) {return 51;}
    if !cp256_rfc_update(state,0,33) || !cp256_rfc_next(state) ||
       !cpt_int(nonce,"8e83dc490bc5fc4d5992bd63cd87f254adffcb930f8a8011702a88870f638fdb") ||
       !crypto_equal(state+32,nonce,32) {return 52;}
    // d=1 in Montgomery form. Reject both ends of the nonce interval.
    cr_copy(d,p+512+128,64);
    cpt_small(nonce,0);
    if cp256_candidate(p,d,z,nonce,r) {return 53;}
    if !cpt_order(nonce) || cp256_candidate(p,d,z,nonce,r) {return 54;}
    cpt_small(nonce,1);
    if !cp256_candidate(p,d,z,nonce,r) {return 55;}
    // With d=k=1 and z=n-Gx, the candidate has s=0 and must be skipped.
    if !cpt_int(hash,"94e82e0c1ed3bdb90743191a9c5bbf0d45e37d2c792c6ae3ff18917d23ca62bb") {return 56;}
    cp256_unpack(z,hash);
    if cp256_candidate(p,d,z,nonce,r) || cp256_nonzero(r+64) {return 57;}
    return 0;
}

fn main() {
    let work=cr_alloc(512);
    if !work {return 90;}
    // External buffers need no alignment.
    let b=work+1;
    let result=cpt_ecdh(b);
    if !result {result=cpt_rfc6979(b);}
    if !result {result=cpt_cavp(b);}
    if !result {result=cpt_points(b);}
    if !result {result=cpt_reject(b);}
    if !result {
        let p=cp256_new(6144);
        if p {
            result=cpt_retry(p,b);
            cr_free(p,6144);
        }else {result=91;}
    }
    cr_free(work,512);
    return result;
}
