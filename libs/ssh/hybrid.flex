// mlkem768x25519-sha256 uses two SSH strings on the wire. The ML-KEM
// public key or ciphertext precedes the 32-byte X25519 public key. Both
// algorithms are mandatory after selection, even on a subsequent rekey.
import "../crypto/mlkem.flex";
import "../crypto/curve25519.flex";
import "../crypto/sha2.flex";

// Reuse the same wiped KEX workspace for either method. The large fields
// follow the maximum peer KEXINIT. A separate transmit area avoids using
// application output across a rekey (and never aliases the KEM inputs).
fn kx_work_size() {return 271552;}
fn kx_qc(w,hybrid) {if hybrid {return w+265216;}return w+64;}
fn kx_qs(w,hybrid) {if hybrid {return w+266432;}return w+96;}
fn kx_dk(w) {return w+267552;}
fn kx_parts(w) {return w+269952;}
fn kx_packet(w) {return w+270016;}
fn kx_qc_size(hybrid) {if hybrid {return 1216;}return 32;}
fn kx_qs_size(hybrid) {if hybrid {return 1120;}return 32;}
fn kx_share_size(server,hybrid,n) {
    if server {return n==kx_qc_size(hybrid);}
    return n==kx_qs_size(hybrid);
}
fn kx_public(w,hybrid) {
    let qc=kx_qc(w,hybrid);
    if hybrid && !crypto_mlkem768_keypair(qc,kx_dk(w)) {return 0;}
    return crypto_x25519_public(w+32,qc+kx_qc_size(hybrid)-32);
}
fn kx_combine(w,peer) {
    let parts=kx_parts(w);
    return crypto_x25519(w+32,peer,parts+32) && crypto_sha256(parts,64,w+128);
}
fn kx_decaps(w,hybrid) {
    let qs=kx_qs(w,hybrid);
    if !hybrid {return crypto_x25519(w+32,qs,w+128);}
    return crypto_mlkem768_decaps(kx_dk(w),qs,kx_parts(w)) && kx_combine(w,qs+1088);
}
fn kx_encaps(w,hybrid) {
    let qc=kx_qc(w,hybrid);let qs=kx_qs(w,hybrid);
    if !crypto_x25519_public(w+32,qs+kx_qs_size(hybrid)-32) {return 0;}
    if !hybrid {return crypto_x25519(w+32,qc,w+128);}
    return crypto_mlkem768_encaps(qc,qs,kx_parts(w)) && kx_combine(w,qc+1184);
}
// Unlike RFC 8731, K is an SSH string. Preserve leading zero bytes and
// the high bit exactly in both the exchange hash and the key expansion.
fn kx_hybrid_secret(p,digest) {
    cr_store32be(p,32);cr_copy(p+4,digest,32);
    return 36;
}
