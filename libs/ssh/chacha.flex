// OpenSSH PROTOCOL.chacha20poly1305. The first 32 key bytes protect the
// body and generate the Poly1305 key. The last 32 protect the length.
// This format uses standalone Poly1305 over the unpadded concatenation
// of the encrypted length and encrypted body.
import "../crypto/chacha.flex";

// Original ChaCha has a 64-bit little-endian block counter and 64-bit
// SSH sequence (big-endian bytes). The high counter word is always zero
// at our packet bound. Supply it as the first word of the IETF nonce.
fn sp_chacha_nonce(nonce,seq) {
    store64(nonce,0);cr_store32be(nonce+8,seq);
    return nonce;
}
// Private scratch: ChaCha state, Poly1305 state (including final block
// reused for expected tag), 12-byte nonce. cr_alloc zeroes the accumulator.
fn sp_chacha_start(d) {
    let w=cr_alloc(256);
    if w {sp_chacha_nonce(w+240,load64(d+48));}
    return w;
}
fn sp_chacha_length_xor(wire,block) {
    return cr_load32be(wire)^cr_load32be(block);
}
fn sp_chacha_length(d,w,wire) {
    cr_chacha_init(w,d+96,w+240);
    return sp_chacha_length_xor(wire,cr_chacha_block(w,0));
}
// Inspect four bytes only. Keep the ciphertext intact for authentication.
fn sp_chacha_peek(d,wire) {
    let w=sp_chacha_start(d);if !w {return 0;}
    let n=sp_chacha_length(d,w,wire);
    cr_free(w,256);return n;
}
fn sp_chacha_packet(d,wire,body,opening) {
    let w=sp_chacha_start(d);if !w {return 0;}
    if !opening {cr_store32be(wire,sp_chacha_length(d,w,wire));}
    cr_chacha_init(w,d+64,w+240);
    let poly=cr_poly_init(w+128,cr_chacha_block(w,0));
    if !opening {cr_chacha_xor(w,1,wire+4,body,wire+4);}
    cr_poly_update(poly,wire,4+body,0);
    let tag=wire+4+body;
    if opening {
        cr_poly_finish(poly,w+224);
        if !crypto_equal(tag,w+224,16) {return cr_free(w,256);}
        cr_chacha_xor(w,1,wire+4,body,wire+4);
        cr_store32be(wire,body);
    }else {cr_poly_finish(poly,tag);}
    cr_free(w,256);return 1;
}
