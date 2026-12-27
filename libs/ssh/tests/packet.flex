import "../packet.flex";

fn sp_roundtrip(tx,rx,wire,p,n) {
    let total=sp_pack(tx,wire,p,n);
    if !total || sp_unpack(rx,wire,total)!=n || !crypto_equal(wire+5,p,n) {return 0;}
    return crypto_equal(tx,rx,64);
}
// Exercise the last permitted packet under each hard limit. Both
// directions must then refuse further traffic without advancing again.
fn sp_last(tx,rx,wire,p,packets,bytes,counter) {
    sp_install(tx,p,p+16,1);
    store64(tx+40,packets);store64(tx+32,bytes);cr_store64be(tx+20,counter);
    cr_copy(rx,tx,64);
    if !sp_roundtrip(tx,rx,wire,p,1) || sp_available(tx) || sp_available(rx) {return 0;}
    let snapshot=rx+64;
    cr_copy(snapshot,tx,64);
    cr_fill(wire,0xa5,36);
    if sp_pack(tx,wire,p,1) || sp_unpack(rx,wire,36) {return 0;}
    return crypto_equal(tx,snapshot,64) && crypto_equal(rx,snapshot,64)
        && load8(wire)==0xa5 && load8(wire+35)==0xa5;
}
fn main() {
    let buf=cr_alloc(528384);if !buf {return 1;}
    let tx=buf;let rx=buf+64;let wire=buf+1024;let p=buf+264192;
    let i=0;
    while i<262124 {store8(p+i,i);i=i+1;}
    i=1;
    while i<=64 {if !sp_roundtrip(tx,rx,wire,p,i) {return 2;}i=i+1;}
    if !sp_roundtrip(tx,rx,wire,p,262124) || sp_pack(tx,wire,p,262125) {return 3;}
    sp_install(tx,p,p+16,1);sp_install(rx,p,p+16,1);
    i=1;
    while i<=64 {if !sp_roundtrip(tx,rx,wire,p,i) {return 4;}i=i+1;}
    if !sp_roundtrip(tx,rx,wire,p,262124) {return 5;}
    let total=sp_pack(tx,wire,p,33);
    if !total {return 6;}
    i=0;
    while i<total {
        store8(wire+i,load8(wire+i)^1);
        if sp_unpack(rx,wire,total) || sp_unpack(rx,wire,total-1) {return 7;}
        store8(wire+i,load8(wire+i)^1);
        i=i+1;
    }
    if sp_unpack(rx,wire,total)!=33 || !crypto_equal(tx,rx,64) {return 8;}
    cr_store64be(tx+20,-1);
    if sp_pack(tx,wire,p,5) {return 9;}
    store64(tx+56,0);
    if sp_unpack(tx,wire,0) || sp_unpack(tx,wire,262165) {return 10;}
    cr_store32be(wire,12);store8(wire+4,3);
    if sp_unpack(tx,wire,16) {return 11;}
    store8(wire+4,11);if sp_unpack(tx,wire,16) {return 12;}
    if !sp_last(tx,rx,wire,p+32,16777215,0,1) {return 13;}
    if !sp_last(tx,rx,wire,p+64,0,2147483648-36,2) {return 14;}
    if !sp_last(tx,rx,wire,p+96,0,0,-2) {return 15;}
    return cr_free(buf,528384);
}
