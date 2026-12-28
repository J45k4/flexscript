// Incremental TLS 1.2 server. The dispatcher has already consumed and
// negotiated exactly one ClientHello. It owns h until after nts12_free.
import "server12-flight.flex";

fn nts12_new(h) {
    if !nts12_parameters(h) || cr_kdf_ctx_size(nt12_digest(nts_suite(h)))>1024 {return 0;}
    let s=cr_alloc(nt12_size());
    if !s {return 0;}
    store64(s+8,h);
    store64(s+16,nts_suite(h));
    store64(s+24,nts_alpn(h));
    store64(s+96,nts_group(h));
    if !nts12_start(s,h) {return nt12_free(s);}
    return s;
}
fn nts12_free(s) {return nt12_free(s);}
fn nts12_failed(s) {return nt12_failed(s);}
fn nts12_ready(s) {return nt12_ready(s);}
fn nts12_resumed(s) {return nts12_ready(s) && load64(s+104)!=0;}
fn nts12_fingerprint(s) {
    if !nts12_ready(s) || !load64(s+120) {return 0;}
    return nts12_leaf(s);
}
fn nts12_peer_closed(s) {return nt12_peer_closed(s);}
fn nts12_output(s) {return nt12_output(s);}
fn nts12_output_size(s) {return nt12_output_size(s);}
fn nts12_drain(s,n) {return nt12_drain(s,n);}
fn nts12_data(s) {return nt12_data(s);}
fn nts12_data_size(s) {return nt12_data_size(s);}
fn nts12_consume(s,n) {return nts12_ready(s) && nt12_consume(s,n);}
fn nts12_close(s) {return nt12_close(s);}
fn nts12_eof(s) {return nt12_eof(s);}
fn nts12_input(s,p,n) {
    let h=load64(s+8);
    return cr_span(p,n) && !cr_overlap(p,n,h,128+nts_hello_size(h));
}
fn nts12_write(s,p,n) {
    return nts12_ready(s) && nts12_input(s,p,n) && nt12_write(s,p,n);
}

// 1 Certificate, 2 ClientKeyExchange, 3 CertificateVerify, 6 CCS,
// 7 Finished, 8 established. A full handshake starts at 1 for mTLS
// or 2 otherwise. Resumption enters directly at 6. Check the message
// lengths including their headers before copying any body bytes.
fn nts12_next(phase,mutual,group,type,n) {
    if phase==1 && mutual && type==11 && n>=11 && n<=262144 {return 2;}
    if phase==2 && type==16 && n>=5 && nt12_group_ok(group,n-5) {
        if mutual {return 3;}
        return 6;
    }
    if phase==3 && mutual && type==15 && n>=9 && n<=1032 {return 6;}
    if phase==7 && type==20 && n==16 {return 8;}
    return 0;
}
fn nts12_boundary(next,last) {
    return next==2 || next==3 || (last && (next==6 || next==8));
}
fn nts12_message(s,m,n,next,last) {
    if !nts12_boundary(next,last) {return 0;}
    let type=load8(m);
    if type==20 {return nts12_client_finished(s,m,n,last);}
    if type==11 && !nts12_client_cert(s,m,n) {return 0;}
    if type==16 && !nts12_client_key(s,m,n) {return 0;}
    if type==15 && !nts12_client_verify(s,m,n) {return 0;}
    if next==6 && !nts12_expect(s) {return 0;}
    store64(s,next);
    return 1;
}
// Multiple handshake messages may share a record, and even a four-byte
// header can straddle records. Never let a fragment cross a key change.
fn nts12_handshakes(s,p,n) {
    let m=nt12_msg(s);
    let have=load64(s+56);
    let mutual=nts_trust(load64(s+8));
    while n>0 {
        if have<4 {
            let k=nt12_take(4-have,n);
            cr_copy(m+have,p,k);
            have=have+k;p=p+k;n=n-k;
        }
        if have>=4 {
            let need=4+nt12_u24(m+1);
            let next=nts12_next(load64(s),mutual,load64(s+96),load8(m),need);
            if !next {return 0;}
            let k=nt12_take(need-have,n);
            cr_copy(m+have,p,k);
            have=have+k;p=p+k;n=n-k;
            if have==need {
                if !nts12_message(s,m,need,next,!n) {return 0;}
                crypto_wipe(m,need);
                have=0;
            }
        }
    }
    store64(s+56,have);
    return 1;
}

// The shared client record checks also permit a post-handshake
// HelloRequest. A server never receives one, nor a second ClientHello.
fn nts12_header_ok(phase,suite,type,version,n) {
    if phase==4 || phase==5 || (phase==8 && type==22) {return 0;}
    return nt12_header_ok(phase,suite,type,version,n);
}
fn nts12_record(s,hdr,n) {
    let type=load8(hdr);
    if type==20 {return nt12_change_cipher(s,load8(hdr+5));}
    if load64(s)<=3 {return nts12_handshakes(s,hdr+5,n);}
    let p=nt12_clear(s);
    let size=n-nt12_overhead(load64(s+16));
    if !nt12_crypt(s,nt12_rx(s),hdr,p,size,1) {return 0;}
    if type==22 {
        let ok=nts12_handshakes(s,p,size);
        crypto_wipe(p,size);
        return ok;
    }
    if type==21 {return nt12_accept_close(s,p,size);}
    return nt12_publish(s,type,size);
}
// Stop on pending output, unread application data or an authenticated
// peer close. The caller retains the suffix and can supply it later.
fn nts12_feed(s,p,n) {
    if nts12_failed(s) {return -1;}
    if !nts12_input(s,p,n) || cr_overlap(p,n,s,nt12_size()) {nt12_fail(s);return -1;}
    let raw=nt12_raw(s);
    let have=load64(s+48);
    let at=0;
    while at<n && !load64(s+40) && !load64(s+72) && !load64(s+80) {
        if have<5 {
            let k=nt12_take(5-have,n-at);
            cr_copy(raw+have,p+at,k);
            have=have+k;at=at+k;
        }
        if have>=5 {
            let size=nt12_u16(raw+3);
            if !nts12_header_ok(load64(s),load64(s+16),load8(raw),nt12_u16(raw+1),size) {
                nt12_fail(s);
                return -1;
            }
            let k=nt12_take(5+size-have,n-at);
            cr_copy(raw+have,p+at,k);
            have=have+k;at=at+k;
            if have==5+size {
                if !nts12_record(s,raw,size) {nt12_fail(s);return -1;}
                have=0;
            }
        }
    }
    store64(s+48,have);
    return at;
}
