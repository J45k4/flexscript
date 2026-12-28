// RFC 5246, 5288, 5289 and 7905. Queue one flight or one application
// record at a time. Plaintext is released only after authentication.
import "v12-keys.flex";
import "../crypto/aes.flex";
import "../crypto/chacha.flex";

// 0 phase, 8 borrowed hello, 16 suite, 24 ALPN, 32/40 output cursor/count,
// 48 wire fill, 56 handshake fill, 64/72 application cursor/count,
// 80 peer close, 88 local close, 96 ECDHE group. The message area holds
// one handshake message up to 1 MiB, including its four-byte header.
fn nt12_raw(s) {return s+4096;}
fn nt12_clear(s) {return s+21504;}
fn nt12_wire(s) {return s+37888;}
fn nt12_msg(s) {return s+55296;}
fn nt12_size() {return 55296+1048576;}
fn nt12_free(s) {return cr_free(s,nt12_size());}
fn nt12_fail(s) {
    crypto_wipe(s,nt12_size());
    store64(s,-1);
    return 0;
}
fn nt12_ready(s) {return s>0 && load64(s)==8;}
fn nt12_failed(s) {return s<=0 || load64(s)<0;}
fn nt12_peer_closed(s) {return nt12_ready(s) && load64(s+80)!=0;}
fn nt12_suite(s) {if !nt12_ready(s) {return 0;}return load64(s+16);}
fn nt12_alpn(s) {if !nt12_ready(s) {return 0;}return load64(s+24);}
fn nt12_output_size(s) {if s<=0 {return 0;}return load64(s+40);}
fn nt12_output(s) {
    if !nt12_output_size(s) {return 0;}
    return nt12_wire(s)+load64(s+32);
}
fn nt12_drain(s,n) {
    if nt12_failed(s) || n<0 || n>load64(s+40) {return 0;}
    let left=load64(s+40)-n;
    store64(s+40,left);
    if left {store64(s+32,load64(s+32)+n);}else {store64(s+32,0);}
    return 1;
}
fn nt12_data_size(s) {if s<=0 {return 0;}return load64(s+72);}
fn nt12_data(s) {
    if !nt12_data_size(s) {return 0;}
    return nt12_clear(s)+load64(s+64);
}
fn nt12_consume(s,n) {
    if nt12_failed(s) || n<0 || n>load64(s+72) {return 0;}
    let left=load64(s+72)-n;
    crypto_wipe(nt12_clear(s)+load64(s+64),n);
    store64(s+72,left);
    if left {store64(s+64,load64(s+64)+n);}else {store64(s+64,0);}
    return 1;
}
fn nt12_eof(s) {
    if nt12_failed(s) {return 0;}
    if nt12_peer_closed(s) && !load64(s+48) && !load64(s+56) {return 1;}
    return nt12_fail(s);
}

fn nt12_record_header(p,type,n) {
    store8(p,type);
    nt12_put16(p+1,0x0303);
    return nt12_put16(p+3,n);
}
fn nt12_aad(out,seq,type,n) {
    cr_store64be(out,seq);
    nt12_record_header(out+8,type,n);
    return out;
}

// GCM transmits the final eight bytes of its nonce. Our sender uses the
// sequence number, while a peer may choose a different explicit value.
// ChaCha20-Poly1305 XORs the sequence into the fixed IV, transmitting none.
fn nt12_nonce(d,out,explicit) {
    cr_store32be(out,cr_load32be(d+40));
    if explicit {store64(out+4,load64(explicit));}
    else {cr_store64be(out+4,cr_load64be(d+44)^load64(d));}
    return out;
}
fn nt12_overhead(suite) {return 16+12-nt12_ivlen(suite);}
fn nt12_record_size(suite,n,encrypted) {
    if n<0 || n>16384 {return -1;}
    if !encrypted {return 5+n;}
    if !nt12_suite_ok(suite) {return -1;}
    return 5+n+nt12_overhead(suite);
}

// Limit each traffic key to 2^24 records, counting encrypted Finished.
// TLS 1.2 has no KeyUpdate. The last transmit slot is reserved for closure.
fn nt12_sequence_ok(seq) {return seq>=0 && seq<16777216;}

// n always counts plaintext bytes. Authenticate the plaintext length, not
// the larger ciphertext length that appears in the outer record header.
fn nt12_crypt(s,d,hdr,p,n,opening) {
    let suite=load64(s+16);
    let seq=load64(d);
    if !nt12_sequence_ok(seq) {return 0;}
    let work=nt12_aead_work(s);
    let aad=nt12_aad(work+16,seq,load8(hdr),n);
    let q=hdr+5;
    let ok=0;
    if nt12_chacha(suite) {
        let nonce=nt12_nonce(d,work,0);
        if opening {ok=crypto_chacha20poly1305_open(d+8,nonce,aad,13,q,n,q+n,p);}
        else {ok=crypto_chacha20poly1305_seal(d+8,nonce,aad,13,p,n,q,q+n);}
    }else {
        if !opening {cr_store64be(q,seq);}
        let nonce=nt12_nonce(d,work,q);
        let k=nt12_keylen(suite);
        q=q+8;
        if opening {ok=crypto_aes_gcm_open(d+8,k,nonce,aad,13,q,n,q+n,p);}
        else {ok=crypto_aes_gcm_seal(d+8,k,nonce,aad,13,p,n,q,q+n);}
    }
    crypto_wipe(work,32);
    if ok {store64(d,seq+1);}
    return ok;
}
fn nt12_send_record(s,type,p,n,encrypted) {
    let size=nt12_record_size(load64(s+16),n,encrypted);
    let at=load64(s+40);
    if size<0 || at>17408-size || load64(s+32) {return 0;}
    let hdr=nt12_wire(s)+at;
    nt12_record_header(hdr,type,size-5);
    if encrypted {
        if !nt12_crypt(s,nt12_tx(s),hdr,p,n,0) {return 0;}
    }else {cr_copy(hdr+5,p,n);}
    store64(s+40,at+size);
    return 1;
}
fn nt12_can_send(s) {
    return nt12_ready(s) && !load64(s+88) && !load64(s+40);
}
fn nt12_can_write(s) {
    return nt12_can_send(s) && !load64(s+80) && load64(nt12_tx(s))<16777215;
}
fn nt12_write(s,p,n) {
    if !nt12_can_write(s) || n<1 || n>16384 || !cr_span(p,n) {return 0;}
    if cr_overlap(p,n,s,nt12_size()) && (p!=nt12_data(s) || n>nt12_data_size(s)) {return 0;}
    if !nt12_send_record(s,23,p,n,1) {return nt12_fail(s);}
    return 1;
}
fn nt12_close(s) {
    if !nt12_can_send(s) {return 0;}
    let alert=nt12_work(s);
    store8(alert,1);store8(alert+1,0);
    if !nt12_send_record(s,21,alert,2,1) {return nt12_fail(s);}
    crypto_wipe(nt12_tx(s),64);
    store64(s+88,1);
    return 1;
}
