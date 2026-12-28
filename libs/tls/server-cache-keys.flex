// RFC 8446 sections 4.2.11.2, 4.6.1 and 7.1. The engine supplies the
// handshake master and transcript hash through *client* Finished.
import "../crypto/tls13-keys.flex";

// Internal HkdfLabel workspace, 80 bytes. All labels below are constants
// of 8 or 10 bytes. The context can also be the 16-byte ticket nonce.
fn ntsc_label(p,d,text,len,context,n) {
    ct13_put16(p,d);
    store8(p+2,6+len);
    cr_copy(p+3,"tls13 ",6);
    cr_copy(p+9,text,len);
    store8(p+9+len,n);
    if n {cr_copy(p+10+len,context,n);}
    return 10+len+n;
}
fn ntsc_expand(w,d,secret,text,len,context,n,out) {
    let size=ntsc_label(w,d,text,len,context,n);
    return cr_hkdf_expand(d,secret,d,w,size,out,d);
}
fn ntsc_ticket_secret(w,d,master,hash,nonce,out) {
    let res=w+80;
    return ntsc_expand(w,d,master,"res master",10,hash,d,res) &&
        ntsc_expand(w,d,res,"resumption",10,nonce,16,out);
}

// Extract uses the RFC default zero salt. Derive-Secret hashes the empty
// transcript for "res binder", whereas the "finished" context is empty.
// The caller owns and wipes the full workspace on both success and failure.
fn ntsc_binder(w,d,psk,hello,prefix,out) {
    let empty=w+80;
    let early=w+128;
    let binder=w+176;
    let key=w+224;
    let hash=w+272;
    return cr_sha2_digest(0,0,empty,d) && cr_hmac(d,0,0,psk,d,early) &&
        ntsc_expand(w,d,early,"res binder",10,empty,d,binder) &&
        ntsc_expand(w,d,binder,"finished",8,0,0,key) &&
        cr_sha2_digest(hello,prefix,hash,d) && cr_hmac(d,key,d,hash,d,out);
}
// One NewSessionTicket per completed handshake. Entropy is laid out as
// ticket_age_add[4], ticket_nonce[16], opaque ticket[32]. No extensions.
fn ntsc_ticket_size() {return 65;}
fn ntsc_ticket_wire(p,lifetime,random) {
    store8(p,4);
    ct13_put24(p+1,ntsc_ticket_size()-4);
    cr_store32be(p+4,lifetime);
    cr_store32be(p+8,cr_load32be(random));
    store8(p+12,16);
    cr_copy16(p+13,random+4);
    ct13_put16(p+29,32);
    cr_copy16(p+31,random+20);
    cr_copy16(p+47,random+36);
    ct13_put16(p+63,0);
    return ntsc_ticket_size();
}
