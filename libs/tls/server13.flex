// Transport-independent TLS 1.3 server. The dispatcher owns the negotiated
// ClientHello. See server.md for the public queue and ownership contract.
import "server13-flight.flex";

fn nts13_free(s) {return crypto_tls13_free(s);}
fn nts13_new(h) {
    if !nts13_parameters(h) || crypto_sha384_size()>1024 {return 0;}
    let s=ct13_new(1);
    if !s || !nts13_flight(s,h) {return nts13_free(s);}
    return s;
}
fn nts13_failed(s) {return nt13_failed(s);}
fn nts13_ready(s) {return nt13_ready(s);}
fn nts13_resumed(s) {return nts13_ready(s) && load64(s+104)!=0;}
fn nts13_fingerprint(s) {
    if !nts13_ready(s) || !load64(s+96) {return 0;}
    return nts13_leaf(s);
}
fn nts13_peer_closed(s) {return nt13_peer_closed(s);}
fn nts13_output(s) {return nt13_output(s);}
fn nts13_output_size(s) {return nt13_output_size(s);}
fn nts13_drain(s,n) {return !nts13_failed(s) && nt13_drain(s,n);}
fn nts13_data(s) {return nt13_data(s);}
fn nts13_data_size(s) {return nt13_data_size(s);}
fn nts13_consume(s,n) {return nts13_ready(s) && nt13_consume(s,n);}
fn nts13_write(s,p,n) {return nt13_write(s,p,n);}
fn nts13_key_update_needed(s) {return nt13_key_update_needed(s);}
fn nts13_key_update(s,request) {return nt13_key_update(s,request);}
fn nts13_close(s) {return nt13_close(s);}
fn nts13_eof(s) {return nt13_eof(s);}

// Only a verified certificate path, proof of possession and Finished in
// order can establish a mutually authenticated session. A full handshake
// without client authentication or PSK-DHE starts directly in phase 6.
// The sole incoming post-handshake message is KeyUpdate.
fn nts13_next(phase,type) {
    if phase==4 && type==11 {return 5;}
    if phase==5 && type==15 {return 6;}
    if phase==6 && type==20 {return 8;}
    if phase==8 && type==24 {return 8;}
    return 0;
}
fn nts13_advance(s,type,valid) {
    let next=nts13_next(load64(s),type);
    if !valid || !next {return 0;}
    store64(s,next);
    return 1;
}
fn nts13_client_certificate(s,m,n) {
    let h=nts13_hello(s);
    return nts_mtls_certificate(0x0304,m,n,nts_trust(h),nts_now(h),ct13_certs(s),nts13_leaf(s))
        && nt13_append(s,m,n);
}
fn nts13_client_verify(s,m,n) {
    let p=ct13_work(s);
    cr_fill(p,32,64);
    cr_copy(p+64,"TLS 1.3, client CertificateVerify",33);
    store8(p+97,0);
    let ok=nt13_hash(s,p+98) && nts_mtls_verify(0x0304,ct13_certs(s),m,n,p,98+nt13_width(s))
        && nt13_append(s,m,n);
    crypto_wipe(p,146);
    crypto_wipe(ct13_certs(s),1088);
    return ok;
}

// Resumption binds the transcript through the client Finished. Tickets
// use application keys and do not enter the handshake transcript.
fn nts13_ticket_ok(ticket,n) {
    return n>=18 && n<=256 && load8(ticket)==4 && ct13_u24(ticket+1)==n-4;
}
fn nts13_issue_ticket(s,h) {
    if !nts_cache(h) {return 1;}
    let hash=ct13_work(s);
    if !nt13_hash(s,hash) {return 0;}
    let ticket=ct13_stage(s);
    let n=nts_ticket13(h,nts13_saved(s),hash,ticket,256);
    crypto_wipe(hash,48);
    nts13_forget_saved(s);
    let ok=!n || (nts13_ticket_ok(ticket,n) && nt13_seal(s,22,ticket,n));
    crypto_wipe(ticket,256);
    return ok;
}
fn nts13_client_finished(s,m,n) {
    let d=nt13_width(s);
    let expected=nt13_control(s);
    let ok=n==4+d && nt13_finished(s,ct13_rx(s),expected) &&
        nt13_finished_match(expected,m+4,d) && nt13_append(s,m,n) &&
        nt13_install(s,ct13_rx(s),nt13_app(s)) && nts13_issue_ticket(s,nts13_hello(s));
    crypto_wipe(expected,64);
    crypto_wipe(nt13_app(s),48);
    crypto_wipe(ct13_transcript(s),1024);
    return ok;
}
fn nts13_message(s,m,n,last) {
    let type=load8(m);
    if !nt13_boundary(type,last) {return 0;}
    if type==11 {return nts13_advance(s,type,nts13_client_certificate(s,m,n));}
    if type==15 {return nts13_advance(s,type,nts13_client_verify(s,m,n));}
    if type==20 {return nts13_advance(s,type,nts13_client_finished(s,m,n));}
    if type!=24 {return 0;}
    let action=nt13_update_action(load64(s),load64(s+80),m,n);
    if !action || !nt13_next_key(s,ct13_rx(s)) {return 0;}
    return action==1 || nts13_key_update(s,0);
}

// Reassemble handshake headers and bodies independently of record and
// transport boundaries. Check order and size before copying any body.
fn nts13_allowed(phase,type,n,d) {
    return nts13_next(phase,type) && nt13_message_size(type,n,d);
}
fn nts13_message_need(phase,m,d) {
    let n=4+ct13_u24(m+1);
    if !nts13_allowed(phase,load8(m),n,d) {return 0;}
    return n;
}
fn nts13_handshakes(s,p,n) {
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
            let need=nts13_message_need(load64(s),m,nt13_width(s));
            if !need {return 0;}
            let k=nt13_take(have,need,n);
            cr_copy(m+have,p,k);
            have=have+k;p=p+k;n=n-k;
            if have==need {
                if !nts13_message(s,m,need,!n) {return 0;}
                crypto_wipe(m,need);
                have=0;
            }
        }
    }
    store64(s+48,have);
    return 1;
}

fn nts13_header_ok(phase,type,version,n) {
    return ((phase>=4 && phase<=6) || phase==8) && nt13_header_ok(phase,type,version,n);
}
fn nts13_record_need(phase,raw) {
    let n=ct13_u16(raw+3);
    if !nts13_header_ok(phase,load8(raw),ct13_u16(raw+1),n) {return 0;}
    return 5+n;
}
fn nts13_record(s,hdr,n) {
    // Unprotected dummy CCS is permitted only before peer Finished and
    // outside a fragmented handshake. No other plaintext records remain.
    if load8(hdr)==20 {return !load64(s+48) && load8(hdr+5)==1;}
    if !nt13_aead(s,ct13_rx(s),hdr,n,1) {return 0;}
    let p=ct13_clear(s);
    let size=nt13_unpad(p,n-16);
    if !size {return 0;}
    size=size-1;
    let type=load8(p+size);
    if type==23 {return nt13_deliver(s,type,size);}
    let ok=0;
    if type==22 {ok=nts13_handshakes(s,p,size);}
    else if type==21 {ok=nt13_alert(s,size);}
    crypto_wipe(p,n-16);
    return ok;
}
fn nts13_accepting(s) {
    return !load64(s+32) && !load64(s+64) && !load64(s+72);
}
fn nts13_error(s) {ct13_fail(s);return -1;}

// Stop at the first unread plaintext, queued output or peer close. The
// caller retains any unconsumed suffix, including after a ticket or a
// response to KeyUpdate. Every protocol error destroys the entire arena.
fn nts13_feed(s,input,n) {
    if nts13_failed(s) {return -1;}
    let h=nts13_hello(s);
    if !cr_span(input,n) || cr_overlap(input,n,s,ct13_size()) ||
        cr_overlap(input,n,h,128+nts_hello_size(h)) {return nts13_error(s);}
    let raw=ct13_raw(s);
    let have=load64(s+40);
    let at=0;
    while at<n && nts13_accepting(s) {
        if have<5 {
            let k=nt13_take(have,5,n-at);
            cr_copy(raw+have,input+at,k);
            have=have+k;at=at+k;
        }
        if have>=5 {
            let need=nts13_record_need(load64(s),raw);
            if !need {return nts13_error(s);}
            let k=nt13_take(have,need,n-at);
            cr_copy(raw+have,input+at,k);
            have=have+k;at=at+k;
            if have==need {
                if !nts13_record(s,raw,need-5) {return nts13_error(s);}
                have=0;
            }
        }
    }
    store64(s+40,have);
    return at;
}
