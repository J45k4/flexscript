import "../curve25519-x.flex";

fn cx_test_hex(p,s) {return crypto_unhex(s,64,p,32)==32;}

fn cx_test_vector(p,scalar,coord,result_hex) {
    let k=p;let u=p+32;let expected=p+64;let out=p+97;
    if !cx_test_hex(k,scalar) || !cx_test_hex(u,coord) || !cx_test_hex(expected,result_hex) {return 0;}
    cr_fill(out-1,165,34);
    if !crypto_x25519(k,u,out) || !crypto_equal(out,expected,32) {return 0;}
    if load8(out-1)!=165 || load8(out+32)!=165 {return 0;}
    // Bits discarded by pruning must not affect the result.
    store8(k,load8(k)^7);store8(k+31,load8(k+31)^192);
    return crypto_x25519(k,u,out) && crypto_equal(out,expected,32);
}

// RFC 7748 section 5.2. The old scalar becomes the new u after each step.
fn cx_test_iter(k,u,r,expected) {
    cr_fill(k,0,32);store8(k,9);
    cr_copy(u,k,32);
    let i=0;
    while i<1000 {
        if !crypto_x25519(k,u,r) {return 1;}
        if i==0 {
            if !cx_test_hex(expected,"422c8e7a6227d7bca1350b3e2bb7279f7897b87bb6854b783c60e80311ae3079") || !crypto_equal(r,expected,32) {return 2;}
        }
        cr_copy(u,k,32);
        cr_copy(k,r,32);
        i=i+1;
    }
    if !cx_test_hex(expected,"684cf59ba83309552800ef566f2f4d3c1c3887c49360e3875f2eb94d99532c51") || !crypto_equal(k,expected,32) {return 3;}
    return 0;
}

fn cx_test_reject(k,u,out,guard) {
    cr_fill(out,165,32);cr_fill(guard,165,32);
    cr_fill(u,0,32);
    if crypto_x25519(k,u,out) || !crypto_equal(out,guard,32) {return 20;}
    store8(u,1);
    if crypto_x25519(k,u,out) || !crypto_equal(out,guard,32) {return 21;}
    // Two more low-order Montgomery coordinates, then p-1, p and p+1.
    if !cx_test_hex(u,"e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800") {return 22;}
    if crypto_x25519(k,u,out) || !crypto_equal(out,guard,32) {return 23;}
    if !cx_test_hex(u,"5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157") {return 24;}
    if crypto_x25519(k,u,out) || !crypto_equal(out,guard,32) {return 25;}
    cr_fill(u,255,32);store8(u+31,127);
    let j=236;
    while j<=238 {
        store8(u,j);
        if crypto_x25519(k,u,out) || !crypto_equal(out,guard,32) {return 26;}
        j=j+1;
    }
    // A valid peer ensures overlap tests cannot pass via a zero result.
    cr_fill(u,0,32);store8(u,9);
    if crypto_x25519(0,u,out) || crypto_x25519(k,0,out) || crypto_x25519(k,u,0) {return 27;}
    if crypto_x25519_public(0,out) || crypto_x25519_public(k,0) || crypto_x25519_public(k,k+1) {return 28;}
    if crypto_x25519(k,u,k) || crypto_x25519(k,u,u-1) || crypto_x25519_public(0x7ffffffffffffff0,out) {return 29;}
    return 0;
}

fn cx_test_run(p) {
    let a=p;let b=p+32;let ap=p+64;let bp=p+96;
    let out=p+128;let expected=p+160;
    // RFC 7748 section 5.2, including a coordinate with bit 255 set.
    if !cx_test_vector(p,
        "a546e36bf0527c9d3b16154b82465edd62144c0ac1fc5a18506a2244ba449ac4",
        "e6db6867583030db3594c1a424b15f7c726624ec26b3353b10a903a6d0ab1c4c",
        "c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552") {return 15;}
    if !cx_test_vector(p,
        "4b66e9d4d1b4673c5ad22691957d6af5c11b6421e0ea01d42ca4169e7918ba0d",
        "e5210f12786811d3f4b7959d0538ae2c31dbe7106fc03c3efc4cd549c715a493",
        "95cbde9476e8907d7aade45cb4b873f88b595a68799fa152e6f8f7647aac7957") {return 16;}
    // RFC 7748 section 6.1.
    if !cx_test_hex(a,"77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a") {return 4;}
    if !cx_test_hex(b,"5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb") {return 5;}
    if !cx_test_hex(ap,"8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a") {return 6;}
    if !cx_test_hex(bp,"de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f") {return 7;}
    if !cx_test_hex(expected,"4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742") {return 8;}
    if !crypto_x25519_public(a,out) || !crypto_equal(out,ap,32) {return 9;}
    if !crypto_x25519_public(b,out) || !crypto_equal(out,bp,32) {return 10;}
    if !crypto_x25519(a,bp,out) || !crypto_equal(out,expected,32) {return 11;}
    if !crypto_x25519(b,ap,out) || !crypto_equal(out,expected,32) {return 12;}
    store8(bp+31,load8(bp+31)|128);
    if !crypto_x25519(a,bp,out) || !crypto_equal(out,expected,32) {return 13;}
    // RFC 7748 requires reduction of the input u=p+9.
    cr_fill(bp,255,32);store8(bp,246);store8(bp+31,127);
    if !crypto_x25519(a,bp,out) || !crypto_equal(out,ap,32) {return 14;}
    let rc=cx_test_reject(a,bp,out,expected);
    if rc {return rc;}
    // OpenSSL reference, both extremes of the raw input before clamping.
    cr_fill(a,0,32);
    if !cx_test_hex(expected,"2fe57da347cd62431528daac5fbb290730fff684afc4cfc2ed90995f58cb3b74")
        || !crypto_x25519_public(a,out) || !crypto_equal(out,expected,32) {return 17;}
    cr_fill(a,255,32);
    if !cx_test_hex(expected,"847c0d2c375234f365e660955187a3735a0f7613d1609d3a6a4d8c53aeaa5a22")
        || !crypto_x25519_public(a,out) || !crypto_equal(out,expected,32) {return 18;}
    return cx_test_iter(a,b,out,expected);
}

fn main() {
    let p=cr_alloc(193);
    if !p {return 90;}
    let rc=cx_test_run(p+1);
    cr_free(p,193);
    return rc;
}
