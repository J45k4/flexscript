// Native TLS 1.3 client. The wrapper has sent ClientHello1 but supplies all
// incoming records, including the bytes it inspected for version dispatch.
import "v13-auth.flex";

// Tickets are framed and discarded. No PSK, early data or resumption state
// is retained. The ticket_nonce may be empty, the ticket itself may not.
fn nt13_ticket(s,m,n) {
    if n<18 {return 0;}
    let at=13+load8(m+12);
    if at>n-5 {return 0;}
    let size=ct13_u16(m+at);
    if !size || size>n-at-4 {return 0;}
    at=at+2+size;
    if ct13_u16(m+at)!=n-at-2 || !ct13_extensions(s,m+at+2,n-at-2) {return 0;}
    at=at+2;
    while at<n {
        let kind=ct13_u16(m+at);
        let k=ct13_u16(m+at+2);
        if kind==42 {
            if k!=4 {return 0;}
        }else if nt13_known_extension(kind) {return 0;}
        at=at+4+k;
    }
    return 1;
}

// Check lengths before buffering a body. The negotiated digest fixes
// Finished size, and the verifier supports RSA signatures up to 8192 bits.
fn nt13_message_size(type,n,d) {
    if type==2 {return n>=76 && n<=65611;}
    if type==8 {return n>=6 && n<=65541;}
    if type==13 {return n>=15 && n<=65542;}
    if type==11 {return n>=14 && n<=262144;}
    if type==15 {return n>=9 && n<=1032;}
    if type==20 {return (d==32 || d==48) && n==4+d;}
    if type==4 {return n>=18 && n<=131342;}
    return type==24 && n==5;
}
fn nt13_boundary(type,last) {return last || (type!=2 && type!=20 && type!=24);}
// 0 reject, 1 update reads only, 2 also send a non-requesting update.
fn nt13_update_action(phase,closed,m,n) {
    if phase!=8 || n!=5 || load8(m+4)>1 {return 0;}
    if load8(m+4) && !closed {return 2;}
    return 1;
}
fn nt13_message(s,m,n,last) {
    let type=load8(m);
    if !nt13_boundary(type,last) {return 0;}
    if type==2 {return nt13_server_hello(s,m,n);}
    if type==8 {return nt13_advance(s,type,0,nt13_encrypted_extensions(s,m,n));}
    if type==13 {return nt13_advance(s,type,0,nt13_certificate_request(s,m,n));}
    if type==11 {return nt13_advance(s,type,0,nt13_certificate(s,m,n));}
    if type==15 {return nt13_advance(s,type,0,nt13_certificate_verify(s,m,n));}
    if type==20 {return nt13_advance(s,type,0,nt13_server_finished(s,m,n));}
    if type==4 {return nt13_ticket(s,m,n);}
    if type!=24 {return 0;}
    let action=nt13_update_action(load64(s),load64(s+80),m,n);
    if !action || !nt13_next_key(s,ct13_rx(s)) {return 0;}
    // A closed write side never sends again. Otherwise queue the requested
    // response before permitting any further application output.
    return action==1 || nt13_key_update(s,0);
}

// A record may carry a partial handshake header, a fragment of a body, or
// several complete messages. Check each declared size before any body copy.
fn nt13_take(have,need,available) {
    if need-have<available {return need-have;}
    return available;
}
fn nt13_handshakes(s,p,n) {
    if !n {return 0;}
    let m=ct13_msg(s);
    let have=load64(s+48);
    while n>0 {
        if have<4 {
            let k=nt13_take(have,4,n);
            cr_copy(m+have,p,k);
            have=have+k;p=p+k;n=n-k;
        }
        if have>=4 {
            let need=4+ct13_u24(m+1);
            if !nt13_next(load64(s),load8(m),0) || !nt13_message_size(load8(m),need,nt13_width(s)) {return 0;}
            let k=nt13_take(have,need,n);
            cr_copy(m+have,p,k);
            have=have+k;p=p+k;n=n-k;
            if have==need {
                if !nt13_message(s,m,need,!n) {return 0;}
                crypto_wipe(m,need);
                have=0;
            }
        }
    }
    store64(s+48,have);
    return 1;
}

fn nt13_header_ok(phase,type,version,n) {
    if version!=0x0303 {return 0;}
    if type==20 {return phase>=1 && phase<=6 && n==1;}
    if phase==1 {return type==22 && n>=1 && n<=16384;}
    return ((phase>=2 && phase<=6) || phase==8) && type==23 && ct13_protected_size_ok(n);
}
// Called only after record authentication and inner type extraction.
// Neither data nor alerts can interrupt an unfinished handshake message.
fn nt13_can_receive(s) {
    return nt13_ready(s) && !load64(s+48) && !load64(s+64) && !load64(s+72);
}
fn nt13_alert(s,size) {
    if !nt13_can_receive(s) || size!=2 {return 0;}
    let p=ct13_clear(s);
    if load8(p)!=1 && load8(p)!=2 {return 0;}
    if load8(p+1)==90 {return 1;} // user_canceled leaves reads open
    if load8(p+1) {return 0;}
    nt13_forget_direction(ct13_rx(s));
    store64(s+72,1);
    return 1;
}
fn nt13_deliver(s,type,size) {
    if !nt13_can_receive(s) || type!=23 || size<0 || size>16384 {return 0;}
    store64(s+56,0);
    store64(s+64,size);
    return 1;
}
fn nt13_record(s,hdr,n) {
    let type=load8(hdr);
    // RFC 8446 section 5 permits dummy, unencrypted CCS messages after
    // ClientHello and before the peer's Finished. Never hash them.
    if type==20 {return !load64(s+48) && load8(hdr+5)==1;}
    if type==22 {return nt13_handshakes(s,hdr+5,n);}
    if !nt13_aead(s,ct13_rx(s),hdr,n,1) {return 0;}
    let p=ct13_clear(s);
    let size=nt13_unpad(p,n-16);
    if !size {return 0;}
    size=size-1;
    type=load8(p+size);
    if type==22 {
        let ok=nt13_handshakes(s,p,size);
        crypto_wipe(p,n-16);
        return ok;
    }
    if type==21 {return nt13_alert(s,size);}
    return nt13_deliver(s,type,size);
}

// Stop at the first unread plaintext, queued output or peer close. The
// caller keeps any unconsumed suffix. Protocol errors are terminal.
fn nt13_feed(s,input,n) {
    if nt13_failed(s) {return -1;}
    let h=nt13_hello(s);
    if !cr_span(input,n) || cr_overlap(input,n,s,ct13_size()) ||
        (h && cr_overlap(input,n,h,nt_hello_alloc_size())) {nt13_fail(s);return -1;}
    let raw=ct13_raw(s);
    let have=load64(s+40);
    let at=0;
    while at<n && !load64(s+32) && !load64(s+64) && !load64(s+72) {
        if have<5 {
            let k=nt13_take(have,5,n-at);
            cr_copy(raw+have,input+at,k);
            have=have+k;at=at+k;
        }
        if have>=5 {
            let size=ct13_u16(raw+3);
            if !nt13_header_ok(load64(s),load8(raw),ct13_u16(raw+1),size) {nt13_fail(s);return -1;}
            let k=nt13_take(have,5+size,n-at);
            cr_copy(raw+have,input+at,k);
            have=have+k;at=at+k;
            if have==5+size {
                if !nt13_record(s,raw,size) {nt13_fail(s);return -1;}
                have=0;
            }
        }
    }
    store64(s+40,have);
    return at;
}
