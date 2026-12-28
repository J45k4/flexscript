// One authenticated origin per HTTP/2 session. Applications may queue
// several requests, wait for any id and keep independent response views.
import "message.flex";

fn nh_open_stream(o,r,trust,deadline,mask) {
    return nt_stream_open(load64(r+104),hc_decimal(load64(r+136)),-1,trust,deadline,mask,
        load64(o+48),load64(o+56),load64(o+64),load64(o+72));
}
fn nh_h2_flush(c,h) {
    let n=h2_output_size(h);
    while n>0 {
        if !tls_stream_write(c,h2_output(h),n) || !h2_drain(h,n) {return 0;}
        n=h2_output_size(h);
    }
    return !h2_failed(h);
}
// Receiving a final frame may queue a PING or SETTINGS acknowledgement,
// a reset of an unfinished upload, or a GOAWAY. Send just the bytes already
// queued, without scheduling a new upload. Keep completed results on EOF.
fn nh_h2_controls(c,h) {
    let n=h2_pending_size(h);
    if n {return tls_stream_write(c,h2_output(h),n) && h2_drain(h,n);}
    return 1;
}

// A read can contain frames for multiple streams. Retain the unconsumed
// suffix across calls and report 1 complete, -1 stream error or 0 fatal.
fn nh_h2_exchange(c,h,id,input) {
    let at=load64(input);let have=load64(input+8);let buf=input+16;
    while !h2_failed(h) && !h2_done(h,id) {
        if !nh_h2_flush(c,h) {return 0;}
        if !h2_done(h,id) {
            if at==have {
                have=tls_stream_read(c,buf,16384);at=0;
                if have<=0 {return 0;}
            }
            let used=h2_feed(h,buf+at,have-at);
            at=nt_pending_advance(at,have-at,used);
            if at<0 {
                nh_h2_controls(c,h);
                return 0;
            }
        }
    }
    store64(input,at);store64(input+8,have);
    nh_h2_controls(c,h);
    if h2_failed(h) {return 0;}
    return h2_done(h,id);
}

// Session words are the private request workspace, TLS stream, HTTP/2
// client, optional owned system trust store and a terminal I/O error flag.
fn https_h2_client(s) {if s<=0 {return 0;}return load64(s+16);}
fn https_h2_failed(s) {
    return s<=0 || load64(s+32)!=0 || !nt_stream_live(load64(s+8)) || h2_failed(load64(s+16));
}
fn https_h2_close(s) {
    if s<=0 {return 0;}
    let c=load64(s+8);let h=load64(s+16);
    if !https_h2_failed(s) && h2_shutdown(h) {nh_h2_controls(c,h);}
    tls_stream_close(c);
    h2_free(h);
    https_response_free(load64(s));
    tls_trust_free(load64(s+24));
    return cr_free(s,40);
}
fn nh_h2_open(origin,o) {
    store64(o+80,0);
    if !(load64(o+24)&2) {return nh_error(o,"HTTP/2 disabled in options");}
    if load64(o+40)==3 {return nh_error(o,"Cannot load the configured CA store");}
    let deadline=sn_deadline(sn_now(),load64(o));
    let r=nh_prepare(o,"GET",origin,"",0,0,0);
    if !r || !h2c_equal(load64(r+120),"/") {
        https_response_free(r);return nh_error(o,"Expected an HTTPS origin without a path or query");
    }
    let s=cr_alloc(40);
    if !s {https_response_free(r);return nh_error(o,"Cannot allocate HTTP/2 session");}
    store64(s,r);
    let trust=load64(o+32);
    if !load64(o+40) {trust=tls_trust_system();store64(s+24,trust);}
    if !trust {https_h2_close(s);return nh_error(o,"Cannot load the TLS trust store");}
    let c=nh_open_stream(o,r,trust,deadline,2);
    store64(s+8,c);
    if !c || tls_stream_alpn(c)!=2 {
        https_h2_close(s);return nh_error(o,"Authenticated HTTP/2 connection failed");
    }
    let h=h2_new();store64(s+16,h);
    if !h {https_h2_close(s);return nh_error(o,"Cannot allocate HTTP/2 client");}
    return s;
}
fn https_h2_open(origin,options) {
    if options {return nh_h2_open(origin,options);}
    let o=https_options();if !o {return 0;}
    let s=nh_h2_open(origin,o);
    https_options_free(o);
    return s;
}
fn https_h2_timeout(s,timeout_ms) {
    return !https_h2_failed(s) && tls_stream_timeout(load64(s+8),timeout_ms);
}

// Only the body is borrowed after submission. h2_request synchronously
// consumes every field, including the origin bound to this connection.
fn https_h2_request(s,method,target,headers,body,n) {
    if https_h2_failed(s) {return 0;}
    if !headers {headers="";}
    if h2c_zlen(headers,65536)<0 {return 0;}
    let r=load64(s);let fields=load64(r+536);
    let saved=load64(r+208);
    let count=nh_add_identity(fields,hc_collect_fields(r,headers,fields,255));
    let id=0;
    if count {
        id=h2_request(load64(s+16),method,load64(r+112),target,fields,count,body,n,load64(r+72));
    }
    crypto_wipe(load64(r+200)+saved,load64(r+208)-saved);
    crypto_wipe(fields,8192);
    store64(r+208,saved);store64(r+152,0);store64(r+424,0);
    return id;
}
fn https_h2_wait(s,id) {
    if s<=0 {return 0;}
    let h=load64(s+16);
    if h2_done(h,id) {return h2_done(h,id)==1;}
    if https_h2_failed(s) {return 0;}
    let result=nh_h2_exchange(load64(s+8),h,id,load64(load64(s)+232));
    if !result {store64(s+32,1);}
    return result==1;
}
