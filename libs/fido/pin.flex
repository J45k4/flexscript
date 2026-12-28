// CTAP 2.1 authenticatorClientPIN for one makeCredential or getAssertion.
// No PIN mutation, retries, protocol fallback after failure or token cache.
import "ctap2.flex";
import "pin-protocol.flex";
import "verify.flex";

fn fpin_inputs(rp,pin,n,permission,client_hash,out) {
    if permission!=1 && permission!=2 {return 0;}
    if !cr_span(client_hash,32) || !cr_span(out,32) || !fpin_valid_pin(pin,n) {return 0;}
    let rn=fido_rp_len(rp);if !rn {return 0;}
    return !cr_overlap(out,32,client_hash,32) && !cr_overlap(out,32,pin,n)
        && !cr_overlap(out,32,rp,rn+1);
}

// tmp holds the ephemeral scalar, ECDH x-coordinate, AES key and PIN hash.
// Reject an out-of-range scalar without biasing it by modular reduction.
fn fpin_prepare(protocol,peer,pub,rk,pin,n,encrypted,tmp) {
    let z=tmp+32;let key=tmp+64;let hash=tmp+96;
    if !crypto_random(tmp,32) || !crypto_p256(tmp,peer,z)
        || !crypto_p256_public(tmp,pub) || !fpin_aes_key(protocol,z,key)
        || !crypto_sha256(pin,n,hash) {return 0;}
    if protocol==2 && !crypto_random(encrypted,16) {return 0;}
    cr_aes_expand(rk,key,32);
    return fpin_seal_hash(protocol,rk,hash,encrypted);
}

// 24-byte writer, two 512-byte messages, two public points, AES schedule,
// encrypted PIN hash and 128-byte temporary area. Only the schedule has
// to stay secret and live across the second device operation.
fn fpin_workspace_size() {return 24+512+512+64+64+240+32+128;}
fn fpin_exchange(dev,mask,rp,pin,n,permission,client_hash,out,w) {
    let protocol=fpin_protocol(mask);
    let body=w+24;let reply=body+512;
    let peer=reply+512;let pub=peer+64;
    let rk=pub+64;let encrypted=rk+240;let tmp=encrypted+32;
    fc_writer(w,body,512);
    let size=fpin_key_request(w,protocol);
    if size<=0 {return 0;}
    let got=fido_ctap(dev,6,body,size,reply,512);
    if got<=0 || !fpin_read_key(reply,reply+got,peer) {return 0;}
    let enc_n=fpin_prepare(protocol,peer,pub,rk,pin,n,encrypted,tmp);
    if !enc_n {return 0;}
    crypto_wipe(tmp,128);
    fc_writer(w,body,512);
    size=fpin_token_request(w,mask,permission,rp,pub,encrypted,enc_n);
    if size<=0 {return 0;}
    got=fido_ctap(dev,6,body,size,reply,512);
    if got<=0 {return 0;}
    return fpin_finish(protocol,rk,reply,reply+got,client_hash,out,tmp);
}

// Return the selected protocol. On success use the first 16*protocol bytes
// of out32 as pinUvAuthParam. Failure returns 0 without publishing a MAC.
// The caller owns and wipes its PIN and output.
fn fido_pin_auth(dev,rp,pin,pin_n,permission,client_hash32,out32) {
    if dev<=0 || !fpin_inputs(rp,pin,pin_n,permission,client_hash32,out32) {return 0;}
    let mask=fido_protocols(dev);
    if !fpin_protocol(mask) {return 0;}
    let size=fpin_workspace_size();
    let w=cr_alloc(size);if !w {return 0;}
    let result=fpin_exchange(dev,mask,rp,pin,pin_n,permission,client_hash32,out32,w);
    cr_free(w,size);
    return result;
}
