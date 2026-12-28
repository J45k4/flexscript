// SSH binary packet framing (RFC 4253). Cipher 0 is pre-NEWKEYS,
// 1/2 AES-128/256-GCM (RFC 5647), 3 OpenSSH ChaCha20-Poly1305.
// AEAD aligns the body alone. GCM authenticates the clear packet length
// as AAD. ChaCha encrypts the length and authenticates both ciphertexts.
import "wire.flex";
import "../crypto/aes.flex";
import "chacha.flex";

fn sp_cipher_name(cipher) {
    if cipher==1 {return "aes128-gcm@openssh.com";}
    if cipher==2 {return "aes256-gcm@openssh.com";}
    if cipher==3 {return "chacha20-poly1305@openssh.com";}
    return 0;
}
fn sp_gcm(cipher) {return cipher==1 || cipher==2;}
fn sp_allowed(cipher,strict) {return sp_gcm(cipher) || (cipher==3 && strict==1);}
fn sp_padding(n,cipher) {
    if n<1 || n>262124 {return -1;}
    if sp_gcm(cipher) {return 4+((0-n-5)&15);}
    if cipher==3 {return 4+((0-n-5)&7);}
    if !cipher {return 4+((0-n-9)&7);}
    return -1;
}
fn sp_length_ok(n,cipher) {
    if n<8 || n>262144 {return 0;}
    if sp_gcm(cipher) {return (n&15)==0;}
    if cipher==3 {return (n&7)==0;}
    return !cipher && ((n+4)&7)==0;
}
fn sp_payload_size(n,pad) {
    if n<8 || n>262144 || pad<4 || pad>255 || pad>n-2 {return 0;}
    return n-pad-1;
}
fn sp_wire_size(n,cipher) {
    if !sp_length_ok(n,cipher) {return 0;}
    if cipher {return n+20;}
    return n+4;
}

// The original 64-byte header has the AES-128 key at 0, GCM nonce at
// 16, bytes at 32, packets at 40, sequence at 48 and cipher ID at 56.
// Each session direction has another 64 bytes for the longer keys.
fn sp_can_use(packets,bytes,counter) {
    return packets>=0 && packets<16777216 && bytes>=0 && bytes<2147483648 && counter!= -1;
}
fn sp_available(d) {
    let cipher=load64(d+56);
    if !cipher {return 1;}
    if cipher==3 {
        let seq=load64(d+48);
        return seq>=0 && seq<0xffffffff && sp_can_use(load64(d+40),load64(d+32),seq);
    }
    return sp_gcm(cipher) && sp_can_use(load64(d+40),load64(d+32),cr_load64be(d+20));
}
fn sp_advance(d,total) {
    if sp_gcm(load64(d+56)) {cr_store64be(d+20,cr_load64be(d+20)+1);}
    store64(d+32,load64(d+32)+total);
    store64(d+40,load64(d+40)+1);
    store64(d+48,(load64(d+48)+1)&0xffffffff);
    return 1;
}
fn sp_reset(d,strict,cipher) {
    store64(d+32,0);store64(d+40,0);
    if strict {store64(d+48,0);}
    store64(d+56,cipher);
    return 1;
}
fn sp_iv(d,iv) {
    store64(d+16,load64(iv));cr_store32be(d+24,cr_load32be(iv+8));
    return 1;
}
// Compatibility helper for a standalone 64-byte AES-128 state.
fn sp_install(d,key,iv,strict) {
    cr_copy16(d,key);sp_iv(d,iv);
    return sp_reset(d,strict,1);
}
// Session installation always replaces the entire previous key, including
// the unused tail on a switch from a longer to a shorter key.
fn sp_install_cipher(d,key,iv,strict,cipher) {
    if !sp_allowed(cipher,strict) {return 0;}
    cr_clear32(d);cr_clear32(d+64);cr_clear32(d+96);
    if cipher==1 {return sp_install(d,key,iv,strict);}
    if cipher==2 {cr_copy(d+64,key,32);sp_iv(d,iv);}
    else {cr_copy(d+64,key,64);}
    return sp_reset(d,strict,cipher);
}
fn sp_gcm_key(d,cipher) {
    if cipher==2 {return d+64;}
    return d;
}
// Internal, after validating the frame and reserving the packet budget.
fn sp_crypt(d,wire,body,opening) {
    let cipher=load64(d+56);
    if !cipher {return 1;}
    if cipher==3 {return sp_chacha_packet(d,wire,body,opening);}
    if !sp_gcm(cipher) {return 0;}
    let key=sp_gcm_key(d,cipher);let tag=wire+4+body;
    if opening {return crypto_aes_gcm_open(key,16*cipher,d+16,wire,4,wire+4,body,tag,wire+4);}
    return crypto_aes_gcm_seal(key,16*cipher,d+16,wire,4,wire+4,body,wire+4,tag);
}

// wire owns 262164 bytes, separate from payload. No second use of a
// sealed packet's nonce is possible even if the socket write fails.
fn sp_pack(d,wire,p,n) {
    let cipher=load64(d+56);
    let pad=sp_padding(n,cipher);
    if pad<0 || !sp_available(d) || !cr_span(p,n) {return 0;}
    let body=n+pad+1;
    let total=sp_wire_size(body,cipher);
    if !total || !crypto_random(wire+5+n,pad) {return 0;}
    cr_store32be(wire,body);
    store8(wire+4,pad);cr_copy(wire+5,p,n);
    if !sp_crypt(d,wire,body,0) {return 0;}
    sp_advance(d,total);
    return total;
}
// Bound an unauthenticated length before reading any more socket data.
// Peek never advances the sequence or changes the encrypted length.
fn sp_peek(d,wire) {
    if !sp_available(d) {return 0;}
    let cipher=load64(d+56);
    if cipher==3 {return sp_wire_size(sp_chacha_peek(d,wire),cipher);}
    return sp_wire_size(cr_load32be(wire),cipher);
}
// Only inspect padding and message bytes after the complete packet has
// authenticated. A zero return is terminal for the caller's connection.
fn sp_unpack(d,wire,total) {
    if total<16 || total>262164 || total!=sp_peek(d,wire) {return 0;}
    let cipher=load64(d+56);
    let body=total-4;
    if cipher {body=body-16;}
    if !sp_crypt(d,wire,body,1) {return 0;}
    let n=sp_payload_size(body,load8(wire+4));
    if n {sp_advance(d,total);}
    return n;
}
