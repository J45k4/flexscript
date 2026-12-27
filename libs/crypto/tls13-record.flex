// TLS 1.3 record protection. The caller drains one output flight at a time.
// The record layer owns all staging memory, including authenticated plaintext.
import "tls13-keys.flex";
import "aes.flex";
import "chacha.flex";

// 0 phase, 8 server, 16 suite, 24/32 outgoing cursor/count, 40 record
// fill, 48 handshake fill, 56/64 plaintext cursor/count, 72 peer closed,
// 80 local closed, 88 compatibility CCS seen, 96 signing scheme, 104 time,
// 112 DNS length, 120 trust anchor size, 128 certificate message size,
// 136 requested suite, 144 session ID length, 152 negotiated server name.
// Handshake storage is bounded to 256 KiB including message framing.
fn ct13_raw(s) {return s+4096;}
fn ct13_clear(s) {return s+21504;}
fn ct13_stage(s) {return s+38912;}
fn ct13_msg(s) {return s+56320;}
fn ct13_wire(s) {return s+327680;}
fn ct13_certs(s) {return s+598016;}
fn ct13_size() {return 860160;}
fn ct13_new(server) {
    if crypto_sha256_size()>1024 {return 0;}
    let s=cr_alloc(ct13_size());
    if !s {return 0;}
    if !crypto_sha256_init(ct13_transcript(s)) {return cr_free(s,ct13_size());}
    store64(s+8,server);
    return s;
}
fn crypto_tls13_free(s) {return cr_free(s,ct13_size());}
fn ct13_fail(s) {
    crypto_wipe(s,ct13_size());
    store64(s,-1);
    return 0;
}
fn crypto_tls13_ready(s) {return s>0 && load64(s)==8;}
fn crypto_tls13_failed(s) {return s<=0 || load64(s)<0;}
fn crypto_tls13_peer_closed(s) {return crypto_tls13_ready(s) && load64(s+72)!=0;}
fn crypto_tls13_suite(s) {if !crypto_tls13_ready(s) {return 0;}return load64(s+16);}
fn crypto_tls13_output_size(s) {if s<=0 {return 0;}return load64(s+32);}
fn crypto_tls13_output(s) {
    if !crypto_tls13_output_size(s) {return 0;}
    return ct13_wire(s)+load64(s+24);
}
fn crypto_tls13_drain(s,n) {
    if s<=0 || n<0 || n>load64(s+32) {return 0;}
    let left=load64(s+32)-n;
    store64(s+32,left);
    if left {store64(s+24,load64(s+24)+n);}else {store64(s+24,0);}
    return 1;
}
fn crypto_tls13_data_size(s) {if s<=0 {return 0;}return load64(s+64);}
fn crypto_tls13_data(s) {
    if !crypto_tls13_data_size(s) {return 0;}
    return ct13_clear(s)+load64(s+56);
}
fn crypto_tls13_consume(s,n) {
    if s<=0 || n<0 || n>load64(s+64) {return 0;}
    let left=load64(s+64)-n;
    crypto_wipe(ct13_clear(s)+load64(s+56),n);
    store64(s+64,left);
    if left {store64(s+56,load64(s+56)+n);}else {store64(s+56,0);}
    return 1;
}
// Transport EOF without authenticated close_notify is a truncation error.
fn crypto_tls13_eof(s) {
    if s<=0 {return 0;}
    if crypto_tls13_peer_closed(s) && !load64(s+40) && !load64(s+48) {return 1;}
    return ct13_fail(s);
}

fn ct13_nonce(d,out) {
    cr_store32be(out,cr_load32be(d+72));
    cr_store64be(out+4,cr_load64be(d+76)^load64(d));
    return out;
}
// Use a conservative 2^24 record ceiling with either cipher. Before the
// last slot the caller can rotate keys. Sequence numbers never wrap.
fn ct13_sequence_ok(seq) {return seq>=0 && seq<16777216;}
// RFC 8446 section 5.4 limits the full TLSInnerPlaintext, including
// padding, to 2^14+1 bytes. Both supported suites add a 16-byte tag.
fn ct13_protected_size_ok(n) {return n>=17 && n<=16401;}
fn ct13_record_size(n,encrypted) {
    if n<0 || n>16384 {return -1;}
    if encrypted {return 22+n;}
    return 5+n;
}
fn ct13_send_record(s,type,p,n,encrypted) {
    let count=load64(s+32);
    let total=ct13_record_size(n,encrypted);
    if total<0 || count>270336-total || load64(s+24)!=0 {return 0;}
    let hdr=ct13_wire(s)+count;
    ct13_put16(hdr+1,0x0303);
    ct13_put16(hdr+3,total-5);
    if !encrypted {
        store8(hdr,type);
        cr_copy(hdr+5,p,n);
    }else {
        let d=ct13_tx(s);
        let seq=load64(d);
        if !ct13_sequence_ok(seq) {return 0;}
        let plain=ct13_stage(s);
        cr_copy(plain,p,n);
        store8(plain+n,type);
        store8(hdr,23);
        let nonce=ct13_nonce(d,ct13_work(s)+272);
        let ok=0;
        if load64(s+16)==0x1303 {
            ok=crypto_chacha20poly1305_seal(d+40,nonce,hdr,5,plain,n+1,hdr+5,hdr+6+n);
        }else if load64(s+16)==0x1301 {
            ok=crypto_aes_gcm_seal(d+40,16,nonce,hdr,5,plain,n+1,hdr+5,hdr+6+n);
        }
        crypto_wipe(plain,n+1);
        if !ok {return 0;}
        store64(d,seq+1);
    }
    store64(s+32,count+total);
    return 1;
}
// Return the length of the unpadded content plus its trailing content type.
// No bytes become visible to application code until the tag has verified.
fn ct13_open_record(s,hdr,n) {
    if !ct13_protected_size_ok(n) {return 0;}
    let d=ct13_rx(s);
    let seq=load64(d);
    if !ct13_sequence_ok(seq) {return 0;}
    let plain=ct13_clear(s);
    let nonce=ct13_nonce(d,ct13_work(s)+272);
    let size=n-16;
    let ok=0;
    if load64(s+16)==0x1303 {
        ok=crypto_chacha20poly1305_open(d+40,nonce,hdr,5,hdr+5,size,hdr+5+size,plain);
    }else if load64(s+16)==0x1301 {
        ok=crypto_aes_gcm_open(d+40,16,nonce,hdr,5,hdr+5,size,hdr+5+size,plain);
    }
    if !ok {return 0;}
    store64(d,seq+1);
    while size>0 && !load8(plain+size-1) {size=size-1;}
    return size;
}
fn ct13_send_handshake(s,p,n,encrypted) {
    if !ct13_append(s,p,n) {return 0;}
    let at=0;
    while at<n {
        let take=n-at;
        if take>16384 {take=16384;}
        if !ct13_send_record(s,22,p+at,take,encrypted) {return 0;}
        at=at+take;
    }
    return 1;
}
// Only the three public send calls may initiate application traffic. A
// queued record must be drained before a new record can be enqueued.
fn ct13_can_send(s) {
    return crypto_tls13_ready(s) && !load64(s+80) && !load64(s+32);
}
// Reserve the last record for KeyUpdate or close_notify. A transport
// adapter can query this even while it is draining a previous write.
fn crypto_tls13_key_update_needed(s) {
    return crypto_tls13_ready(s) && !load64(s+80) && load64(ct13_tx(s))>=16777215;
}
fn crypto_tls13_write(s,p,n) {
    if !ct13_can_send(s) || n<1 || n>16384 || !cr_span(p,n) {return 0;}
    if cr_overlap(p,n,s,ct13_size()) && (p!=crypto_tls13_data(s) || n>crypto_tls13_data_size(s)) {return 0;}
    if crypto_tls13_key_update_needed(s) {return 0;}
    if !ct13_send_record(s,23,p,n,1) {return ct13_fail(s);}
    return 1;
}
fn crypto_tls13_key_update(s,request) {
    if !ct13_can_send(s) || (request!=0 && request!=1) {return 0;}
    let p=ct13_work(s)+288;
    store8(p,24);
    ct13_put24(p+1,1);
    store8(p+4,request);
    if !ct13_send_record(s,22,p,5,1) || !ct13_next_key(s,ct13_tx(s)) {return ct13_fail(s);}
    return 1;
}
fn crypto_tls13_close(s) {
    if !ct13_can_send(s) {return 0;}
    let p=ct13_work(s)+288;
    store8(p,1);store8(p+1,0);
    if !ct13_send_record(s,21,p,2,1) {return ct13_fail(s);}
    crypto_wipe(ct13_tx(s),96);
    store64(s+80,1);
    return 1;
}
