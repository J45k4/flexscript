import "../curve25519.flex";

// Verify the published signature and compare a newly signed message
// byte-for-byte, including both halves. Exercise unaligned buffers.
fn ce_vector(p,seedhex,pubhex,msghex,n,sighex) {
    let seed=p;let pub=p+32;let sig=p+64;let out=p+130;let msg=p+208;
    if crypto_unhex(seedhex,64,seed,32)!=32 || crypto_unhex(pubhex,64,pub,32)!=32 {return 1;}
    if crypto_unhex(sighex,128,sig,64)!=64 {return 2;}
    if !n {msg=0;}
    if crypto_unhex(msghex,2*n,msg,n)!=n {return 3;}
    cr_fill(out-1,165,66);
    if !crypto_ed25519_public(seed,out) || !crypto_equal(out,pub,32) {return 4;}
    if load8(out-1)!=165 || load8(out+32)!=165 {return 5;}
    if !crypto_ed25519_validate(pub) || !crypto_ed25519_verify(pub,msg,n,sig) {return 6;}
    if !crypto_ed25519_sign(seed,msg,n,out) || !crypto_equal(out,sig,64) {return 7;}
    if load8(out-1)!=165 || load8(out+64)!=165 {return 8;}
    if crypto_ed25519_verify(pub,"changed",7,sig) {return 9;}
    store8(out+31,load8(out+31)^128);
    if crypto_ed25519_verify(pub,msg,n,out) {return 10;}
    cr_copy(out,sig,64);
    store8(out+32,load8(out+32)^1);
    if crypto_ed25519_verify(pub,msg,n,out) {return 11;}
    store8(pub+31,load8(pub+31)^128);
    if !crypto_ed25519_validate(pub) || crypto_ed25519_verify(pub,msg,n,sig) {return 12;}
    store8(pub+31,load8(pub+31)^128);
    return 0;
}

fn ce_bad_point(p,hex) {
    let pub=p+32;let sig=p+64;let bad=p+130;let copy=p+208;
    if crypto_unhex(hex,64,bad,32)!=32 {return 0;}
    cr_copy(copy,bad,32);cr_copy(copy+32,sig+32,32);
    return !crypto_ed25519_validate(bad) && !crypto_ed25519_verify(bad,0,0,sig)
        && !crypto_ed25519_verify(pub,0,0,copy);
}

fn ce_rejections(p) {
    let seed=p;let pub=p+32;let sig=p+64;let out=p+130;let l=p+208;
    // Identity, negative zero, order two/four/eight and a nonsquare y=2.
    if !ce_bad_point(p,"0100000000000000000000000000000000000000000000000000000000000000") {return 20;}
    if !ce_bad_point(p,"0100000000000000000000000000000000000000000000000000000000000080") {return 21;}
    if !ce_bad_point(p,"ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f") {return 22;}
    if !ce_bad_point(p,"0000000000000000000000000000000000000000000000000000000000000000") {return 23;}
    if !ce_bad_point(p,"c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a") {return 24;}
    if !ce_bad_point(p,"0200000000000000000000000000000000000000000000000000000000000000") {return 25;}
    // Noncanonical y=p, p+1 and 2^255-1, then the valid curve point
    // B+(0,-1)=(-Bx,-By) outside the prime-order subgroup.
    if !ce_bad_point(p,"edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f") {return 26;}
    if !ce_bad_point(p,"eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f") {return 27;}
    if !ce_bad_point(p,"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff") {return 28;}
    if !ce_bad_point(p,"9599999999999999999999999999999999999999999999999999999999999999") {return 29;}
    // S+L has the same group action as S. Its encoding is forbidden.
    if crypto_unhex("edd3f55c1a631258d69cf7a2def9de1400000000000000000000000000000010",64,l,32)!=32 {return 30;}
    cr_copy(out,sig,32);
    let i=0;let carry=0;
    while i<32 {
        let u=load8(sig+32+i)+load8(l+i)+carry;
        store8(out+32+i,u);
        carry=u>>8;
        i=i+1;
    }
    if crypto_ed25519_verify(pub,0,0,out) {return 31;}
    cr_copy(out+32,l,32);
    if crypto_ed25519_verify(pub,0,0,out) || c25519_sc_canonical(out+32) {return 32;}
    store8(out+32,load8(out+32)-1);
    if !c25519_sc_canonical(out+32) {return 33;}
    cr_fill(out+32,255,32);
    if crypto_ed25519_verify(pub,0,0,out) {return 34;}
    if crypto_ed25519_validate(0) || crypto_ed25519_validate(0x7ffffffffffffff0) {return 35;}
    if crypto_ed25519_verify(0,0,0,sig) || crypto_ed25519_verify(pub,0,1,sig)
        || crypto_ed25519_verify(pub,0,0,0) || crypto_ed25519_verify(pub,p,-1,sig) {return 36;}
    cr_fill(out,165,64);cr_fill(l,165,64);
    if crypto_ed25519_public(seed,seed) || crypto_ed25519_public(seed,seed+1)
        || crypto_ed25519_public(0,out) || crypto_ed25519_public(seed,0) {return 37;}
    if crypto_ed25519_sign(seed,0,0,seed) || crypto_ed25519_sign(seed,out+63,1,out)
        || crypto_ed25519_sign(seed,0,1,out) || crypto_ed25519_sign(seed,p,-1,out)
        || crypto_ed25519_sign(seed,0,0,0) || crypto_ed25519_sign(0,0,0,out)
        || crypto_ed25519_sign(seed,0x7ffffffffffffff0,16,out) {return 38;}
    if !crypto_equal(out,l,64) || !crypto_ed25519_verify(pub,0,0,sig) {return 39;}
    return 0;
}

fn ce_tests(p) {
    // RFC 8032 section 7.1, TEST 1, TEST 2, TEST 3 and TEST SHA(abc).
    let rc=ce_vector(p,
        "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
        "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
        0,0,
        "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b");
    if rc {return rc;}
    rc=ce_rejections(p);
    if rc {return rc;}
    rc=ce_vector(p,
        "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb",
        "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
        "72",1,
        "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00");
    if rc {return 40+rc;}
    rc=ce_vector(p,
        "c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7",
        "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025",
        "af82",2,
        "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a");
    if rc {return 60+rc;}
    rc=ce_vector(p,
        "833fe62409237b9d62ec77587520911e9a759cec1d19755b7da901b96dca3d42",
        "ec172b93ad5e563bf4932c70e1245034c35467ef2efd4d64ebf819683467e2bf",
        "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f",64,
        "dc2a4459e7369633a52b1bf277839a00201009a3efbf3ecb69bea2186c26b58909351fc9ac90b3ecfdfbc7c66431e0303dca179c138ac17ad9bef1177331a704");
    if rc {return 80+rc;}
    // OpenSSL reference for a 32-byte all-zero seed.
    rc=ce_vector(p,
        "0000000000000000000000000000000000000000000000000000000000000000",
        "3b6a27bcceb6a42d62a3a8d02a6f0d73653215771de243a63ac048a18b59da29",
        0,0,
        "8f895b3cafe2c9506039d0e2a66382568004674fe8d237785092e40d6aaf483e4fc60168705f31f101596138ce21aa357c0d32a064f423dc3ee4aa3abf53f803");
    if rc {return 100+rc;}
    return 0;
}

fn main() {
    let p=cr_alloc(273);
    if !p {return 100;}
    let rc=ce_tests(p+1);
    cr_free(p,273);
    return rc;
}
