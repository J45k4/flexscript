// SSH binary packet framing (RFC 4253) and AES-128-GCM (RFC 5647).
// Before NEWKEYS use 8-byte packet alignment. Under GCM only the body
// is aligned to 16. The four-byte length stays in the clear as AAD.
import "wire.flex";
import "../crypto/aes.flex";

fn sp_padding(n,protected) {
    if n<1 || n>262124 {return -1;}
    if protected {return 4+((0-n-5)&15);}
    return 4+((0-n-9)&7);
}
fn sp_length_ok(n,protected) {
    if n<12 || n>262144 {return 0;}
    if protected {return (n&15)==0;}
    return ((n+4)&7)==0;
}
fn sp_payload_size(n,pad) {
    if n<12 || n>262144 || pad<4 || pad>255 || pad>n-2 {return 0;}
    return n-pad-1;
}
fn sp_wire_size(n,protected) {
    if !sp_length_ok(n,protected) {return 0;}
    if protected {return n+20;}
    return n+4;
}

// Each direction owns a 64-byte traffic state. 0..15 key, 16..27 nonce,
// 32 total wire bytes, 40 packet count, 48 SSH sequence, 56 protected.
// The two directions have distinct keys. A fresh key is installed after
// sending or receiving NEWKEYS. The last counter value is never used.
fn sp_can_use(packets,bytes,counter) {
    return packets>=0 && packets<16777216 && bytes>=0 && bytes<2147483648 && counter!= -1;
}
fn sp_available(d) {
    return !load64(d+56) || sp_can_use(load64(d+40),load64(d+32),cr_load64be(d+20));
}
fn sp_advance(d,total) {
    if load64(d+56) {cr_store64be(d+20,cr_load64be(d+20)+1);}
    store64(d+32,load64(d+32)+total);
    store64(d+40,load64(d+40)+1);
    store64(d+48,(load64(d+48)+1)&0xffffffff);
    return 1;
}
fn sp_install(d,key,iv,strict) {
    cr_copy16(d,key);
    store64(d+16,load64(iv));cr_store32be(d+24,cr_load32be(iv+8));
    store64(d+32,0);store64(d+40,0);
    if strict {store64(d+48,0);}
    store64(d+56,1);
    return 1;
}

// wire owns 262164 bytes, separate from payload. No second use of a
// sealed packet's nonce is possible even if the socket write fails.
fn sp_pack(d,wire,p,n) {
    let protected=load64(d+56);
    let pad=sp_padding(n,protected);
    if pad<0 || !sp_available(d) || !cr_span(p,n) {return 0;}
    let body=n+pad+1;
    let total=sp_wire_size(body,protected);
    if !total || !crypto_random(wire+5+n,pad) {return 0;}
    cr_store32be(wire,body);
    store8(wire+4,pad);cr_copy(wire+5,p,n);
    if protected && !crypto_aes_gcm_seal(d,16,d+16,wire,4,wire+4,body,wire+4,wire+4+body) {return 0;}
    sp_advance(d,total);
    return total;
}
// Only inspect padding and message bytes after the complete packet has
// authenticated. A zero return is terminal for the caller's connection.
fn sp_unpack(d,wire,total) {
    if total<16 || total>262164 || !sp_available(d) {return 0;}
    let protected=load64(d+56);
    let body=cr_load32be(wire);
    if total!=sp_wire_size(body,protected) {return 0;}
    if protected && !crypto_aes_gcm_open(d,16,d+16,wire,4,wire+4,body,wire+4+body,wire+4) {return 0;}
    let n=sp_payload_size(body,load8(wire+4));
    if n {sp_advance(d,total);}
    return n;
}
