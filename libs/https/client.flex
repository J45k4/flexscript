// One authenticated connection per hop. Only negotiated h2 is spoken as
// HTTP/2. Absence of ALPN permits HTTP/1.1 only when it was offered.
import "session.flex";

fn nh_protocol(offer,selected) {
    if offer<1 || offer>3 {return 0;}
    if selected==2 && (offer&2) {return 2;}
    if (selected==0 || selected==1) && (offer&1) {return 1;}
    return 0;
}
fn nh_http1(r,c) {
    if !hc_wire(r) {return hc_decode_error(r,"HTTP request metadata limit exceeded");}
    let body=cr_alloc(load64(r+72)+1);
    if !body {return hc_decode_error(r,"Cannot allocate HTTP response");}
    store64(r+56,body);
    if !tls_stream_write(c,load64(r+216),load64(r+224))
        || !tls_stream_write(c,load64(r+160),load64(r+168)) {
        return hc_decode_error(r,"HTTP request write failed");
    }
    store64(r,5);
    let p=load64(r+232);
    while load64(r)==5 {
        let n=tls_stream_read(c,p,16384);
        if n<0 {return hc_decode_error(r,"TLS read failed before HTTP response completed");}
        if !n {
            if load64(r+256)==7 {return hc_decode_done(r);}
            return hc_decode_error(r,"Truncated HTTP response");
        }
        if hc_decode_bytes(r,p,n)<0 {return -1;}
    }
    return 1;
}

// Retain the H2 owner until response release. This also keeps every field
// and binary response byte alive without a second body-sized allocation.
fn nh_h2_result(r,h,id) {
    let count=h2_header_count(h,id);
    if count<0 || count>256 {return hc_decode_error(r,"Too many HTTP/2 fields");}
    let i=0;
    while i<count {
        let name=h2_header_name(h,id,i);
        let value=h2_header_value(h,id,i);
        if !name || !value {return hc_decode_error(r,"Missing HTTP/2 field");}
        if hc_equal(name,"content-encoding") {
            if load64(r+304) || !hc_equal(value,"identity") {return hc_decode_error(r,"Unsupported HTTP content encoding");}
            store64(r+304,1);
        }else if hc_equal(name,"location") {
            if load64(r+288) {return hc_decode_error(r,"Duplicate HTTP Location");}
            store64(r+288,value);
        }
        let pair=load64(r+472)+16*i;
        store64(pair,name);store64(pair+8,value);
        i=i+1;
    }
    let status=h2_status(h,id);
    store64(r+48,status);store64(r+464,count);
    store64(r+56,h2_data(h,id));store64(r+64,h2_size(h,id));
    if hc_redirect_status(status) && load64(r+448) {store64(r,8);return 1;}
    return hc_decode_done(r);
}
fn nh_http2(r,c) {
    let h=h2_new();
    if !h {return hc_decode_error(r,"Cannot allocate HTTP/2 connection");}
    store64(r+512,h);
    let id=h2_request(h,load64(r+144),load64(r+112),load64(r+120),
        load64(r+536),load64(r+528),load64(r+160),load64(r+168),load64(r+72));
    if !id {return hc_decode_error(r,"Invalid or oversized HTTP/2 request");}
    store64(r+520,id);
    if nh_h2_exchange(c,h,id,load64(r+232))!=1 {
        return hc_decode_error(r,"Incomplete or rejected HTTP/2 stream");
    }
    return nh_h2_result(r,h,id);
}
fn nh_exchange(o,r,trust,deadline) {
    let mask=load64(o+24);
    let c=nh_open_stream(o,r,trust,deadline,mask);
    if !c {return hc_decode_error(r,"Connection or TLS server authentication failed");}
    let protocol=nh_protocol(mask,tls_stream_alpn(c));
    store64(r+480,protocol);store64(r+488,tls_stream_version(c));
    store64(r+496,tls_stream_suite(c));store64(r+504,tls_stream_alpn(c));
    let result=0;
    if protocol==2 {result=nh_http2(r,c);}
    else if protocol==1 {result=nh_http1(r,c);}
    else {result=hc_decode_error(r,"No permitted application protocol");}
    tls_stream_close(c);
    // Caller-owned request bytes need only live until https_request returns.
    store64(r+160,0);
    return result;
}
fn nh_execute(o,method,url,headers,body,n) {
    if load64(o+40)==3 {return nh_error(o,"Cannot load the configured CA store");}
    store64(o+80,0);
    let deadline=sn_deadline(sn_now(),load64(o));
    if deadline<0 {return nh_error(o,"Invalid HTTPS deadline");}
    if !headers {headers="";}
    let r=nh_prepare(o,method,url,headers,body,n,0);
    if !r {return nh_error(o,"Invalid HTTPS request or insufficient memory");}
    let trust=load64(o+32);
    if !load64(o+40) {trust=tls_trust_system();}
    if !trust {
        https_response_free(r);
        return nh_error(o,"Cannot load the TLS trust store");
    }
    while r {
        if nh_exchange(o,r,trust,deadline)<0 {
            if !sn_left(sn_now(),deadline) {nh_error(o,"HTTPS deadline exceeded");}
            else {nh_error(o,load64(r+40));}
            r=https_response_free(r);
        }else if load64(r)==8 {
            let next=nh_next_request(o,r,method,headers);
            https_response_free(r);
            r=next;
        }else {
            if !load64(o+40) {tls_trust_free(trust);}
            return r;
        }
    }
    if !load64(o+40) {tls_trust_free(trust);}
    return 0;
}
// Return an owned response for any completed HTTP status. Errors return
// zero and leave a static description in https_error(options) when supplied.
fn https_request(method,url,headers,body,n,options) {
    if options {return nh_execute(options,method,url,headers,body,n);}
    let o=https_options();
    if !o {return 0;}
    let r=nh_execute(o,method,url,headers,body,n);
    https_options_free(o);
    return r;
}
fn https_get_url(url) {return https_request("GET",url,0,0,0,0);}
