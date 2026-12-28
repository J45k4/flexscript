// Transport-independent, incremental native TLS server. The first call
// retains and freezes the configuration. Drain all offered output and
// consume available application data before feeding the next wire suffix.
import "server-hello.flex";
import "server12.flex";
import "server13.flex";

// ClientHello, engine, selected version (zero pending, -1 terminal), SNI.
// Unauthenticated negotiation results stay private until client Finished.
fn nts_size() {return 280;}
fn tls_server_new(config,now) {
    let h=nts_hello_new(config,now);
    if !h {return 0;}
    let s=cr_alloc(nts_size());
    if !s {return nts_hello_free(h);}
    store64(s,h);
    return s;
}
fn nts_release(s) {
    let v=load64(s+16);
    if v==0x0304 {nts13_free(load64(s+8));}
    if v==0x0303 {nts12_free(load64(s+8));}
    nts_hello_free(load64(s));
    return 0;
}
fn tls_server_free(s) {
    if s>0 {nts_release(s);cr_free(s,nts_size());}
    return 0;
}
fn nts_fail(s) {
    nts_release(s);crypto_wipe(s,nts_size());store64(s+16,-1);
    return -1;
}
fn tls_server_failed(s) {
    if s<=0 || load64(s+16)<0 {return 1;}
    if load64(s+16)==0x0304 {return nts13_failed(load64(s+8));}
    if load64(s+16)==0x0303 {return nts12_failed(load64(s+8));}
    return 0;
}
fn tls_server_ready(s) {
    if s<=0 {return 0;}
    if load64(s+16)==0x0304 {return nts13_ready(load64(s+8));}
    if load64(s+16)==0x0303 {return nts12_ready(load64(s+8));}
    return 0;
}
fn tls_server_version(s) {
    if !tls_server_ready(s) {return 0;}
    return load64(s+16);
}
fn tls_server_suite(s) {
    if !tls_server_ready(s) {return 0;}
    return nts_suite(load64(s));
}
fn tls_server_alpn(s) {
    if !tls_server_ready(s) {return 0;}
    return nts_alpn(load64(s));
}
fn tls_server_name_size(s) {
    if !tls_server_ready(s) {return 0;}
    return nts_sni_size(load64(s));
}
fn tls_server_name(s) {
    if !tls_server_name_size(s) {return 0;}
    return s+24;
}
fn tls_server_resumed(s) {
    if !tls_server_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_resumed(load64(s+8));}
    return nts12_resumed(load64(s+8));
}
fn tls_server_client_fingerprint(s) {
    if !tls_server_ready(s) || !nts_trust(load64(s)) {return 0;}
    if load64(s+16)==0x0304 {return nts13_fingerprint(load64(s+8));}
    return nts12_fingerprint(load64(s+8));
}
fn tls_server_output_size(s) {
    if s<=0 {return 0;}
    if load64(s+16)==0x0304 {return nts13_output_size(load64(s+8));}
    if load64(s+16)==0x0303 {return nts12_output_size(load64(s+8));}
    return 0;
}
fn tls_server_output(s) {
    if !tls_server_output_size(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_output(load64(s+8));}
    return nts12_output(load64(s+8));
}
fn tls_server_drain(s,n) {
    if tls_server_failed(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_drain(load64(s+8),n);}
    if load64(s+16)==0x0303 {return nts12_drain(load64(s+8),n);}
    return !n;
}
fn tls_server_data_size(s) {
    if !tls_server_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_data_size(load64(s+8));}
    return nts12_data_size(load64(s+8));
}
fn tls_server_data(s) {
    if !tls_server_data_size(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_data(load64(s+8));}
    return nts12_data(load64(s+8));
}
fn tls_server_consume(s,n) {
    if !tls_server_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_consume(load64(s+8),n);}
    return nts12_consume(load64(s+8),n);
}
fn tls_server_peer_closed(s) {
    if !tls_server_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_peer_closed(load64(s+8));}
    return nts12_peer_closed(load64(s+8));
}
fn tls_server_key_update_needed(s) {
    return tls_server_version(s)==0x0304 && nts13_key_update_needed(load64(s+8));
}
fn tls_server_key_update(s,request) {
    return tls_server_version(s)==0x0304 && nts13_key_update(load64(s+8),request);
}
fn nts_external(s,p,n) {
    return cr_span(p,n) && !cr_overlap(s,nts_size(),p,n)
        && !cr_overlap(load64(s),nts_hello_storage(),p,n);
}
fn tls_server_write(s,p,n) {
    if !tls_server_ready(s) || n<1 || n>16384 || !nts_external(s,p,n) {return 0;}
    if load64(s+16)==0x0304 {return nts13_write(load64(s+8),p,n);}
    return nts12_write(load64(s+8),p,n);
}
fn tls_server_close(s) {
    if !tls_server_ready(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_close(load64(s+8));}
    return nts12_close(load64(s+8));
}
fn tls_server_eof(s) {
    if tls_server_failed(s) {return 0;}
    if load64(s+16)==0x0304 {return nts13_eof(load64(s+8));}
    if load64(s+16)==0x0303 {return nts12_eof(load64(s+8));}
    nts_fail(s);return 0;
}
fn nts_start(s) {
    let h=load64(s);
    if !nts_negotiate(h) {return 0;}
    let engine=0;
    if nts_version(h)==0x0304 {engine=nts13_new(h);}
    else if nts_version(h)==0x0303 {engine=nts12_new(h);}
    if !engine {return 0;}
    store64(s+8,engine);store64(s+16,nts_version(h));
    cr_copy(s+24,nts_sni(h),nts_sni_size(h));
    store8(s+24+nts_sni_size(h),0);
    return 1;
}
fn tls_server_feed(s,p,n) {
    if tls_server_failed(s) {return -1;}
    if !nts_external(s,p,n) {return nts_fail(s);}
    if !n || tls_server_output_size(s) || tls_server_data_size(s) || tls_server_peer_closed(s) {return 0;}
    let used=0;
    if !load64(s+16) {
        let h=load64(s);
        used=nts_collect(h,p,n);
        if used<0 || (nts_complete(h) && !nts_start(s)) {return nts_fail(s);}
    }else if load64(s+16)==0x0304 {
        used=nts13_feed(load64(s+8),p,n);
    }else {
        used=nts12_feed(load64(s+8),p,n);
    }
    if used<0 || used>n {return nts_fail(s);}
    return used;
}
