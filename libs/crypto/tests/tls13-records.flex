// Reframe the disposable fixture's handshake at different record boundaries.
// This is separate from chopping the byte stream into short transport reads.
import "fixtures/tls13.flex";

fn tr_pass(sender,receiver,n) {
    if n<=0 || n>crypto_tls13_output_size(sender) {return 0;}
    return crypto_tls13_feed(receiver,crypto_tls13_output(sender),n)==n && crypto_tls13_drain(sender,n);
}
fn tr_all(sender,receiver) {return tr_pass(sender,receiver,crypto_tls13_output_size(sender));}

fn tr_fragmented(c,s,p) {
    // Split the ClientHello inside its length field. The handshake
    // transcript must be independent of both record headers.
    let wire=crypto_tls13_output(c);
    let len=crypto_tls13_output_size(c);
    if len<8 || crypto_tls13_drain(c,len+1) {return 1;}
    cr_copy(p,wire,7);
    ct13_put16(p+3,2);
    cr_copy(p+7,wire,5);
    ct13_put16(p+10,len-7);
    cr_copy(p+12,wire+7,len-7);
    if !crypto_tls13_drain(c,len) || crypto_tls13_feed(s,p,len+5)!=len+5 {return 2;}

    // Deliver only ServerHello, then reassemble the encrypted messages
    // in a test-only peer with the same handshake traffic secret.
    let hello=ct13_u16(crypto_tls13_output(s)+3)+5;
    if !tr_pass(s,c,hello) {return 3;}
    let relay=ct13_new(1);
    if !relay {return 4;}
    store64(relay+16,load64(c+16));
    cr_copy(ct13_rx(relay),ct13_rx(c),96);
    cr_copy(ct13_tx(relay),ct13_rx(c),96);
    let n=0;
    while crypto_tls13_output_size(s) {
        let q=crypto_tls13_output(s);
        let k=ct13_u16(q+3);
        if k+5>crypto_tls13_output_size(s) {return 5;}
        let size=ct13_open_record(relay,q,k)-1;
        if size<1 || n+size>16384 || load8(ct13_clear(relay)+size)!=22 {return 6;}
        cr_copy(p+n,ct13_clear(relay),size);
        n=n+size;
        if !crypto_tls13_drain(s,k+5) {return 7;}
    }
    // A partial header, the rest of EncryptedExtensions plus some
    // certificate bytes, then CertificateVerify and Finished together.
    if n<64 || !ct13_send_record(relay,22,p,3,1) || !ct13_send_record(relay,22,p+3,47,1)
        || !ct13_send_record(relay,22,p+50,n-50,1) || !tr_all(relay,c) {return 8;}
    crypto_tls13_free(relay);
    if !crypto_tls13_ready(c) || !tr_all(c,s) || !crypto_tls13_ready(s) {return 9;}
    return 0;
}

fn tr_application(c,s,p) {
    // Two records in one read. Keep the second until the first is consumed.
    if !crypto_tls13_write(c,"abc",3) {return 1;}
    let k=crypto_tls13_output_size(c);
    cr_copy(p,crypto_tls13_output(c),k);
    if !crypto_tls13_drain(c,k) || !crypto_tls13_write(c,"def",3) {return 2;}
    cr_copy(p+k,crypto_tls13_output(c),k);
    if !crypto_tls13_drain(c,k) || crypto_tls13_feed(s,p,k*2)!=k {return 3;}
    if !crypto_tls13_consume(s,1) || !crypto_equal(crypto_tls13_data(s),"bc",2)
        || crypto_tls13_feed(s,p+k,k) || !crypto_tls13_consume(s,2) {return 4;}
    if crypto_tls13_feed(s,p+k,k)!=k || !crypto_equal(crypto_tls13_data(s),"def",3)
        || !crypto_tls13_consume(s,3) {return 5;}

    // A full-size padded record and an empty authenticated application
    // record in the same flight. Type=0 appends one final padding byte.
    cr_fill(p,0,16384);
    store8(p,97);store8(p+1,23);
    if !ct13_send_record(s,23,0,0,1) || !ct13_send_record(s,0,p,16384,1)
        || !tr_all(s,c) || crypto_tls13_data_size(c)!=1 || load8(crypto_tls13_data(c))!=97
        || !crypto_tls13_consume(c,1) {return 6;}

    // Reach the last permitted sequence number without a 16M-record loop.
    store64(ct13_tx(c),16777214);
    store64(ct13_rx(s),16777214);
    if crypto_tls13_key_update_needed(c) || !crypto_tls13_write(c,"z",1)
        || !crypto_tls13_key_update_needed(c) || !tr_all(c,s) || !crypto_tls13_consume(s,1) {return 7;}
    if crypto_tls13_write(c,"y",1) || crypto_tls13_key_update(c,2)
        || !crypto_tls13_key_update(c,1) || crypto_tls13_key_update_needed(c)
        || !tr_all(c,s) || !tr_all(s,c) {return 8;}
    if !crypto_tls13_write(c,"new",3) || !tr_all(c,s) || !crypto_equal(crypto_tls13_data(s),"new",3)
        || !crypto_tls13_consume(s,3) {return 9;}

    // The limit counts padding too. Refuse an oversize header immediately.
    store8(p,23);ct13_put16(p+1,0x0303);ct13_put16(p+3,16402);
    if crypto_tls13_feed(s,p,5)!= -1 || !crypto_tls13_failed(s) || crypto_tls13_data(s)
        || crypto_tls13_output(s) || crypto_tls13_feed(s,p,1)!= -1 {return 10;}
    return 0;
}

fn tr_bad_handshake(c,s,p,mode) {
    if mode==0 {
        // Append a second supported_versions extension to ClientHello.
        let wire=crypto_tls13_output(c);
        let n=crypto_tls13_output_size(c);
        cr_copy(p,wire,n);
        let ext=p+5+39+load8(p+5+38);
        ext=ext+2+ct13_u16(ext)+2;
        ct13_put16(ext,ct13_u16(ext)+7);
        ct13_put16(p+3,n-5+7);
        ct13_put24(p+6,n-9+7);
        ct13_ext(p+n,43,3);
        store8(p+n+4,2);ct13_put16(p+n+5,0x0304);
        return crypto_tls13_feed(s,p,n+7)== -1 && crypto_tls13_failed(s);
    }
    if !tr_all(c,s) {return 0;}
    if mode==1 {
        // A single compatibility CCS is allowed before Finished.
        store8(p,20);ct13_put16(p+1,0x0303);ct13_put16(p+3,1);store8(p+5,1);
        return crypto_tls13_feed(c,p,6)==6 && crypto_tls13_feed(c,p,6)== -1 && crypto_tls13_failed(c);
    }
    if !tr_all(s,c) || !tr_all(c,s) {return 0;}
    if mode==2 {
        // No other content type may interrupt a pending handshake message.
        store8(p,24);ct13_put24(p+1,1);
        if !ct13_send_record(s,22,p,4,1) || !tr_all(s,c) || !crypto_tls13_write(s,"x",1) {return 0;}
    }else if mode==3 {
        // The entire authenticated record is padding, with no inner type.
        if !ct13_send_record(s,0,0,0,1) {return 0;}
    }else {
        // A KeyUpdate must be the final handshake message of its record.
        store8(p,24);ct13_put24(p+1,1);store8(p+4,0);store8(p+5,4);
        if !ct13_send_record(s,22,p,6,1) {return 0;}
    }
    return !tr_all(s,c) && crypto_tls13_failed(c) && !crypto_tls13_output(c) && !crypto_tls13_data(c);
}

fn main() {
    let p=cr_alloc(16384);
    if !p {return 1;}
    let i=0;
    while i<2 {
        let suite=0x1301+i*2;
        let c=trace_client(p,suite);
        let s=trace_server(p,0x0807);
        if !c || !s {return 2;}
        let err=tr_fragmented(c,s,p);
        if err {return 10+err;}
        err=tr_application(c,s,p);
        if err {return 30+err;}
        crypto_tls13_free(c);crypto_tls13_free(s);
        i=i+1;
    }
    i=0;
    while i<5 {
        let c=trace_client(p,0x1303);
        let s=trace_server(p,0x0807);
        if !c || !s || !tr_bad_handshake(c,s,p,i) {return 50+i;}
        crypto_tls13_free(c);crypto_tls13_free(s);
        i=i+1;
    }
    // A server must reject a well-formed leaf paired with the wrong seed.
    let n=trace_ed(p);
    store64(p+1024,p);store64(p+1032,n);
    cr_fill(p+1040,0,32);
    if crypto_tls13_server(p+1024,1,0x0807,p+1040) {return 60;}
    return cr_free(p,16384);
}
