import "../packet.flex";

fn sp_roundtrip(tx,rx,wire,p,n) {
    let total=sp_pack(tx,wire,p,n);
    if !total || sp_peek(rx,wire)!=total || sp_unpack(rx,wire,total)!=n
        || !crypto_equal(wire+5,p,n) {return 0;}
    return crypto_equal(tx,rx,128);
}
// Exercise the last permitted packet under each hard limit. Both
// directions must then refuse further traffic without advancing again.
fn sp_last(tx,rx,wire,p,cipher,packets,bytes,counter) {
    if !sp_install_cipher(tx,p,p+64,1,cipher) {return 0;}
    store64(tx+40,packets);store64(tx+32,bytes);
    if cipher==3 {store64(tx+48,counter);}
    else {cr_store64be(tx+20,counter);}
    cr_copy(rx,tx,128);
    if !sp_roundtrip(tx,rx,wire,p,1) || sp_available(tx) || sp_available(rx) {return 0;}
    let snapshot=rx+128;
    cr_copy(snapshot,tx,128);
    cr_fill(wire,0xa5,36);
    if sp_pack(tx,wire,p,1) || sp_peek(rx,wire) || sp_unpack(rx,wire,36) {return 0;}
    return crypto_equal(tx,snapshot,128) && crypto_equal(rx,snapshot,128)
        && load8(wire)==0xa5 && load8(wire+35)==0xa5;
}
fn sp_bad_packet(tx,rx,wire,p) {
    let total=sp_pack(tx,wire,p,73);
    if !total {return 0;}
    let before=rx+128;let copy=before+128;
    cr_copy(before,rx,128);
    let i=0;
    while i<total {
        store8(wire+i,load8(wire+i)^1);
        cr_copy(copy,wire,total);
        if sp_unpack(rx,wire,total) || sp_unpack(rx,wire,total-1)
            || !crypto_equal(wire,copy,total) || !crypto_equal(rx,before,128) {return 0;}
        store8(wire+i,load8(wire+i)^1);
        i=i+1;
    }
    // A valid tag for the previous packet cannot authenticate a replay.
    cr_copy(copy,wire,total);
    if sp_unpack(rx,wire,total)!=73 || !crypto_equal(tx,rx,128)
        || sp_unpack(rx,copy,total) || !crypto_equal(tx,rx,128) {return 0;}
    // An authenticated body still needs at least four padding bytes and
    // at least one message byte. A failed parse is terminal in st_read.
    i=0;
    while i<2 {
        cr_store32be(wire,16);store8(wire+4,3+i*12);
        if !sp_crypt(tx,wire,16,0) || sp_unpack(rx,wire,36)
            || !crypto_equal(tx,rx,128) {return 0;}
        sp_advance(tx,36);sp_advance(rx,36);
        i=i+1;
    }
    return 1;
}
fn sp_packets(tx,rx,wire,p,cipher) {
    if cipher && (!sp_install_cipher(tx,p,p+64,1,cipher)
        || !sp_install_cipher(rx,p,p+64,1,cipher)) {return 2;}
    let i=1;
    while i<=129 {if !sp_roundtrip(tx,rx,wire,p,i) {return 3;}i=i+1;}
    if !sp_roundtrip(tx,rx,wire,p,262124) || sp_pack(tx,wire,p,262125) {return 4;}
    if !cipher {return 0;}
    if !sp_bad_packet(tx,rx,wire,p) {return 5;}
    let total=36;let counter= -2;
    if cipher==3 {total=28;counter=0xfffffffe;}
    if !sp_last(tx,rx,wire,p+32,cipher,16777215,0,1) {return 6;}
    if !sp_last(tx,rx,wire,p+64,cipher,0,2147483648-total,2) {return 7;}
    if !sp_last(tx,rx,wire,p+96,cipher,0,0,counter) {return 8;}
    return 0;
}
// Independent known answers from Python cryptography's AESGCM, original
// ChaCha20 and standalone Poly1305. The fixture key starts at 00, the GCM
// nonce at 40, and the ChaCha SSH packet sequence is 0x12345678.
fn sp_vector(tx,rx,wire,p,cipher,body,hex) {
    let expected=rx+128;let size=body+20;
    if crypto_unhex(hex,sw_len(hex),expected,128)!=size
        || !sp_install_cipher(tx,p,p+64,1,cipher) {return 0;}
    store64(tx+48,0x12345678);cr_copy(rx,tx,128);
    cr_store32be(wire,body);store8(wire+4,6);cr_copy(wire+5,p+1,body-1);
    if !sp_crypt(tx,wire,body,0) || !crypto_equal(wire,expected,size) {return 0;}
    if sp_peek(rx,wire)!=size || !crypto_equal(wire,expected,size)
        || !crypto_equal(tx,rx,128) {return 0;}
    return sp_unpack(rx,wire,size)==body-7 && cr_load32be(wire)==body
        && crypto_equal(wire+5,p+1,body-1);
}
fn main() {
    let buf=cr_alloc(528384);if !buf {return 1;}
    let tx=buf;let rx=buf+128;let wire=buf+1024;let p=buf+264192;
    let i=0;
    while i<262124 {store8(p+i,i);i=i+1;}
    i=0;
    while i<4 {
        let code=sp_packets(tx,rx,wire,p,i);
        if code {return 10*i+code;}
        i=i+1;
    }
    store64(tx+56,0);
    if sp_unpack(tx,wire,0) || sp_unpack(tx,wire,262165) {return 40;}
    cr_store32be(wire,12);store8(wire+4,3);
    if sp_unpack(tx,wire,16) {return 41;}
    store8(wire+4,11);if sp_unpack(tx,wire,16) {return 42;}
    if sp_install_cipher(tx,p,p+64,0,3) || sp_install_cipher(tx,p,p+64,1,4) {return 43;}
    store64(tx+56,4);
    if sp_available(tx) || sp_pack(tx,wire,p,1) || sp_peek(tx,wire) || sp_unpack(tx,wire,16) {return 44;}
    if !sp_vector(tx,rx,wire,p,1,16,"000000103f286bc9694effb784b04914f22a73f7d209e8759d14ae27ec347cdd06a62e24") {return 45;}
    if !sp_vector(tx,rx,wire,p,2,16,"00000010e4b8ac2022398104c5cd1d3d97691d543c4c56644ed327aea81547a5e223a155") {return 46;}
    if !sp_vector(tx,rx,wire,p,3,8,"3b098b84ac817b549b4475558da43a2d495c88e9e96f01964ef209b3") {return 47;}
    if !sp_vector(tx,rx,wire,p,3,80,"3b098bdcac817b549b447555187b8038986ac224e1f7ff58e474cae2d6e6354abe4c9fc0aabf1111ab4a9ad854d449f5db49498f9b5a9b3fd58ff5d90de6a1c7085d0206dc8010f441feb9b0e22fb2df95d1d70a4a05f81098b6c173997228df8c7eafe8") {return 48;}
    return cr_free(buf,528384);
}
