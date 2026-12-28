// Transport-independent, authenticated TLS client. A connection has one
// owner. The CA store must live through tls_client_free. Drain the wire
// output and consume available plaintext before feeding more wire bytes.
import "probe.flex";
import "v12.flex";
import "v13.flex";

// ClientHello, engine, selected parser (0 pending, -1 failed), remaining
// ClientHello wire bytes, then the bounded dispatch prefix.
fn nt_client_size() {return 32+nt_probe_size();}
fn nt_client_release(s) {
    let version=load64(s+16);
    if version==0x0304 {nt13_free(load64(s+8));}
    if version==0x0303 {nt12_free(load64(s+8));}
    nt_hello_free(load64(s));
    return 0;
}
fn tls_client_free(s) {
    if s>0 {nt_client_release(s);cr_free(s,nt_client_size());}
    return 0;
}
fn nt_client_fail(s) {
    nt_client_release(s);
    crypto_wipe(s,nt_client_size());
    store64(s+16,-1);
    return -1;
}
fn nt_first_record(p,n) {
    store8(p,22);ct13_put16(p+1,0x0303);ct13_put16(p+3,n);
    return n+5;
}
fn tls_client_config(host,hn,trust,now,alpn,low,high,suite,group) {
    let h=nt_hello_new(host,hn,trust,now,alpn,low,high,suite,group);
    if !h {return 0;}
    let s=cr_alloc(nt_client_size());
    if !s {return nt_hello_free(h);}
    store64(s,h);
    store64(s+24,nt_first_record(nt_hello_bytes(h)-5,nt_hello_size(h)));
    return s;
}
fn tls_client_new(host,hn,trust,now,alpn) {
    return tls_client_config(host,hn,trust,now,alpn,0x0303,0x0304,0,29);
}
fn tls_client_failed(s) {
    if s<=0 || load64(s+16)<0 {return 1;}
    if load64(s+16)==0x0304 {return nt13_failed(load64(s+8));}
    if load64(s+16)==0x0303 {return nt12_failed(load64(s+8));}
    return 0;
}
fn tls_client_ready(s) {
    if s<=0 {return 0;}
    if load64(s+16)==0x0304 {return nt13_ready(load64(s+8));}
    if load64(s+16)==0x0303 {return nt12_ready(load64(s+8));}
    return 0;
}
fn tls_client_version(s) {
    if !tls_client_ready(s) {return 0;}
    return load64(s+16);
}
fn tls_client_suite(s) {
    if !tls_client_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_suite(load64(s+8));}
    return nt12_suite(load64(s+8));
}
fn tls_client_alpn(s) {
    if !tls_client_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_alpn(load64(s+8));}
    return nt12_alpn(load64(s+8));
}
fn tls_client_output_size(s) {
    if s<=0 {return 0;}
    if load64(s+16)==0x0304 {return nt13_output_size(load64(s+8));}
    if load64(s+16)==0x0303 {return nt12_output_size(load64(s+8));}
    return load64(s+24);
}
// The initial flight is stored immediately after the five reserved record
// header bytes. A partial write leaves a suffix of that same record.
fn nt_first_output(h,left) {
    if !left {return 0;}
    return nt_hello_bytes(h)+nt_hello_size(h)-left;
}
fn tls_client_output(s) {
    if s<=0 {return 0;}
    if load64(s+16)==0x0304 {return nt13_output(load64(s+8));}
    if load64(s+16)==0x0303 {return nt12_output(load64(s+8));}
    return nt_first_output(load64(s),load64(s+24));
}
fn nt_first_drain(s,n) {
    if n<0 || n>load64(s+24) {return 0;}
    store64(s+24,load64(s+24)-n);
    return 1;
}
fn tls_client_drain(s,n) {
    if tls_client_failed(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_drain(load64(s+8),n);}
    if load64(s+16)==0x0303 {return nt12_drain(load64(s+8),n);}
    return nt_first_drain(s,n);
}
fn tls_client_data_size(s) {
    if !tls_client_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_data_size(load64(s+8));}
    return nt12_data_size(load64(s+8));
}
fn tls_client_data(s) {
    if !tls_client_data_size(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_data(load64(s+8));}
    return nt12_data(load64(s+8));
}
fn tls_client_consume(s,n) {
    if !tls_client_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_consume(load64(s+8),n);}
    return nt12_consume(load64(s+8),n);
}
fn tls_client_peer_closed(s) {
    if !tls_client_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_peer_closed(load64(s+8));}
    return nt12_peer_closed(load64(s+8));
}
fn tls_client_key_update_needed(s) {
    return tls_client_version(s)==0x0304 && nt13_key_update_needed(load64(s+8));
}
fn tls_client_key_update(s,request) {
    return tls_client_version(s)==0x0304 && nt13_key_update(load64(s+8),request);
}
fn tls_client_write(s,p,n) {
    if !tls_client_ready(s) || tls_client_peer_closed(s) || !cr_span(p,n)
        || cr_overlap(s,nt_client_size(),p,n) || cr_overlap(load64(s),nt_hello_alloc_size(),p,n) {return 0;}
    if load64(s+16)==0x0304 {return nt13_write(load64(s+8),p,n);}
    return nt12_write(load64(s+8),p,n);
}
fn tls_client_close(s) {
    if !tls_client_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_close(load64(s+8));}
    return nt12_close(load64(s+8));
}
fn tls_client_eof(s) {
    if tls_client_failed(s) {return 0;}
    if load64(s+16)==0x0304 {return nt13_eof(load64(s+8));}
    if load64(s+16)==0x0303 {return nt12_eof(load64(s+8));}
    nt_client_fail(s);
    return 0;
}
fn nt_engine_feed(s,p,n) {
    if load64(s+16)==0x0304 {return nt13_feed(load64(s+8),p,n);}
    return nt12_feed(load64(s+8),p,n);
}
fn nt_select_engine(s,code) {
    let h=load64(s);
    if !nt_hello_offers(h,code) {return 0;}
    let version=nt_suite_version(code);
    let engine=0;
    if version==0x0304 {engine=nt13_new(h);}
    else if version==0x0303 {engine=nt12_new(h);}
    if !engine {return 0;}
    store64(s+8,engine);
    store64(s+16,version);
    let probe=s+32;
    let count=load64(probe);
    if nt_engine_feed(s,nt_probe_wire(probe),count)!=count {return 0;}
    crypto_wipe(probe,nt_probe_size());
    return 1;
}
// Stop at an output, application or peer-close boundary. The caller retains
// any unconsumed suffix. No replay or new ClientHello after an error.
fn tls_client_feed(s,p,n) {
    if tls_client_failed(s) {return -1;}
    if !cr_span(p,n) || cr_overlap(s,nt_client_size(),p,n)
        || cr_overlap(load64(s),nt_hello_alloc_size(),p,n) {return nt_client_fail(s);}
    if !n || tls_client_output_size(s) || tls_client_data_size(s) || tls_client_peer_closed(s) {return 0;}
    let at=0;
    while at<n && !load64(s+16) {
        let code=nt_probe_byte(s+32,load8(p+at));
        if code<0 || (code && !nt_select_engine(s,code)) {return nt_client_fail(s);}
        at=at+1;
    }
    if at==n {return at;}
    let got=nt_engine_feed(s,p+at,n-at);
    if got<0 || got>n-at {return nt_client_fail(s);}
    return at+got;
}
