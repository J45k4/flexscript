// Transport-independent TLS 1.2 client. The caller has sent the initial
// ClientHello and forwards the complete server wire stream, starting at
// its first record header. The caller keeps h alive until nt12_free(s).
import "v12-auth.flex";

fn nt12_new(h) {
    if h<=0 || nt_hello_retried(h) || nt_hello_min(h)!=0x0303
        || (nt_hello_max(h)!=0x0303 && nt_hello_max(h)!=0x0304)
        || (nt_hello_suite(h) && !nt12_suite_ok(nt_hello_suite(h)))
        || cr_kdf_ctx_size(32)>1024 || cr_kdf_ctx_size(48)>1024 {return 0;}
    // Dispatch is final. A TLS 1.3 key share will never be used here.
    crypto_wipe(nt_hello_secret(h),32);
    let s=cr_alloc(nt12_size());
    if !s {return 0;}
    store64(s,1);
    store64(s+8,h);
    return s;
}

// 1 ServerHello, 2 Certificate, 3 ServerKeyExchange, 4 optional
// CertificateRequest or ServerHelloDone, 5 required ServerHelloDone,
// 6 ChangeCipherSpec, 7 server Finished, 8 established. Check lengths
// (including the four-byte header) before buffering the message body.
fn nt12_next(phase,type,n) {
    if phase==1 && type==2 && n>=53 && n<=65611 {return 2;}
    if phase==2 && type==11 && n>=11 && n<=1048576 {return 3;}
    if phase==3 && type==12 && n>=45 && n<=1101 {return 4;}
    if phase==4 && type==13 && n>=12 && n<=131333 {return 5;}
    if (phase==4 || phase==5) && type==14 && n==4 {return 6;}
    if phase==7 && type==20 && n==16 {return 8;}
    // RFC 5246 section 7.4.1.1. Ignore an empty HelloRequest without
    // hashing it or changing keys. Never negotiate another handshake.
    if type==0 && n==4 && ((phase>=2 && phase<=5) || phase==8) {return phase;}
    return 0;
}
fn nt12_change_cipher(s,value) {
    if load64(s)!=6 || load64(s+56) || value!=1 {return 0;}
    store64(s,7);
    return 1;
}

// Two overlapping word loads cover exactly 12 bytes, with no branches
// on individual octets. The expected value has a dedicated 16-byte slot.
fn nt12_accept_finished(s,m,n,last) {
    if load64(s)!=7 || !last || n!=16 || cr_load32be(m)!=0x1400000c {return 0;}
    let v=nt12_expected(s);
    let diff=cr_diff(0,load64(m+4),load64(v));
    if cr_diff(diff,load64(m+8),load64(v+4)) {return 0;}
    cr_clear16(v);
    cr_clear16(m);
    store64(s,8);
    return 1;
}
fn nt12_message(s,m,n,next,last) {
    let phase=load64(s);
    let type=load8(m);
    if type==0 {return 1;}
    if type==20 {return nt12_accept_finished(s,m,n,last);}
    if type==14 && !last {return 0;}
    if type==2 && !nt12_server_hello(s,m,n) {return 0;}
    if type==11 && !nt12_certificate(s,m,n) {return 0;}
    if type==12 && !nt12_server_key(s,m,n) {return 0;}
    if type==13 && !nt12_request(m,n) {return 0;}
    if !nt12_append(s,m,n) {return 0;}
    if type==14 && !nt12_respond(s,phase==5) {return 0;}
    store64(s,next);
    return 1;
}
fn nt12_take(remaining,available) {
    if remaining<available {return remaining;}
    return available;
}

// A record may carry fragments of several messages. Each complete
// message is processed and hashed once, regardless of record boundaries.
fn nt12_handshakes(s,p,n) {
    let m=nt12_msg(s);
    let have=load64(s+56);
    while n>0 {
        if have<4 {
            let take=nt12_take(4-have,n);
            cr_copy(m+have,p,take);
            have=have+take;p=p+take;n=n-take;
        }
        if have>=4 {
            let need=4+nt12_u24(m+1);
            let next=nt12_next(load64(s),load8(m),need);
            if !next {return 0;}
            let take=nt12_take(need-have,n);
            cr_copy(m+have,p,take);
            have=have+take;p=p+take;n=n-take;
            if have==need {
                if !nt12_message(s,m,need,next,!n) {return 0;}
                have=0;
            }
        }
    }
    store64(s+56,have);
    return 1;
}

// Content types remain on the wire in TLS 1.2 and are covered by AEAD.
// Only application_data may contain an empty plaintext fragment.
fn nt12_header_ok(phase,suite,type,version,n) {
    if version!=0x0303 {return 0;}
    if phase>=1 && phase<=5 {return type==22 && n>=1 && n<=16384;}
    if phase==6 {return type==20 && n==1;}
    if (phase!=7 && phase!=8) || !nt12_suite_ok(suite) {return 0;}
    let overhead=nt12_overhead(suite);
    if n<overhead || n>16384+overhead {return 0;}
    let size=n-overhead;
    if phase==7 {return type==22 && size>=1 && size<=16;}
    if type==21 {return size==2;}
    return type==23 || (type==22 && size>=1);
}
fn nt12_accept_close(s,p,n) {
    if !nt12_ready(s) || load64(s+56) || load64(s+80) || n!=2
        || load8(p)!=1 || load8(p+1)!=0 {return 0;}
    crypto_wipe(nt12_rx(s),64);
    store64(s+80,1);
    return 1;
}
// Called only after record authentication. A pending handshake fragment
// cannot be bypassed by switching content type to application_data.
fn nt12_publish(s,type,n) {
    if type!=23 || !nt12_ready(s) || load64(s+56) || load64(s+72) || load64(s+80)
        || n<0 || n>16384 {return 0;}
    store64(s+64,0);
    store64(s+72,n);
    return 1;
}
fn nt12_record(s,hdr,n) {
    let type=load8(hdr);
    if type==20 {return nt12_change_cipher(s,load8(hdr+5));}
    if load64(s)<=5 {return nt12_handshakes(s,hdr+5,n);}
    let p=nt12_clear(s);
    let size=n-nt12_overhead(load64(s+16));
    if !nt12_crypt(s,nt12_rx(s),hdr,p,size,1) {return 0;}
    if type==22 {
        let ok=nt12_handshakes(s,p,size);
        crypto_wipe(p,size);
        return ok;
    }
    if type==21 {return nt12_accept_close(s,p,size);}
    return nt12_publish(s,type,size);
}

// Return the accepted prefix, 0 for backpressure, or -1 on terminal
// failure. Never borrow input beyond the call. Stop at close_notify.
fn nt12_feed(s,input,n) {
    if nt12_failed(s) {return -1;}
    if !cr_span(input,n) || cr_overlap(input,n,s,nt12_size()) {nt12_fail(s);return -1;}
    let at=0;
    let raw=nt12_raw(s);
    let have=load64(s+48);
    while at<n && !load64(s+40) && !load64(s+72) && !load64(s+80) {
        if have<5 {
            let take=nt12_take(5-have,n-at);
            cr_copy(raw+have,input+at,take);
            have=have+take;at=at+take;
        }
        if have>=5 {
            let size=nt12_u16(raw+3);
            if !nt12_header_ok(load64(s),load64(s+16),load8(raw),nt12_u16(raw+1),size) {
                nt12_fail(s);
                return -1;
            }
            let take=nt12_take(5+size-have,n-at);
            cr_copy(raw+have,input+at,take);
            have=have+take;at=at+take;
            if have==5+size {
                if !nt12_record(s,raw,size) {nt12_fail(s);return -1;}
                have=0;
            }
        }
    }
    store64(s+48,have);
    return at;
}
