// Both HTTP versions use the same request validation, metadata arena,
// redirect policy and response accessors. See http/model.flex for offsets.
import "options.flex";
import "../http/wire.flex";
import "../http/response.flex";
import "../http2/client.flex";

// Extra slots: HTTP version, TLS version, cipher, ALPN, optional HTTP/2
// owner and stream id, request field count, field table, redirect count.
fn nh_response_size() {return 552;}
fn https_response_free(r) {
    if r<=0 {return 0;}
    if load64(r+512) {h2_free(load64(r+512));}
    else if load64(r+56) {syscall(11,load64(r+56),load64(r+72)+1,0,0,0,0);}
    // The metadata arena can contain request credentials.
    cr_free(load64(r+200),1048576);
    return cr_free(r,nh_response_size());
}
fn https_status(r) {if r<=0 {return 0;}return load64(r+48);}
fn https_data(r) {if r<=0 {return 0;}return load64(r+56);}
fn https_size(r) {if r<=0 {return 0;}return load64(r+64);}
fn https_url(r) {if r<=0 {return 0;}return load64(r+96);}
fn https_protocol(r) {if r<=0 {return 0;}return load64(r+480);}
fn https_tls_version(r) {if r<=0 {return 0;}return load64(r+488);}
fn https_cipher(r) {if r<=0 {return 0;}return load64(r+496);}
fn https_alpn(r) {if r<=0 {return 0;}return load64(r+504);}
fn https_redirect_count(r) {if r<=0 {return 0;}return load64(r+544);}
fn https_header_count(r) {if r<=0 {return 0;}return load64(r+464);}
fn https_header_name(r,i) {
    if i<0 || i>=https_header_count(r) {return 0;}
    return load64(load64(r+472)+16*i);
}
fn https_header_value(r,i) {
    if i<0 || i>=https_header_count(r) {return 0;}
    return load64(load64(r+472)+16*i+8);
}
fn https_header(r,name) {
    if !name {return 0;}
    let i=0;
    while i<https_header_count(r) {
        if hc_equal(https_header_name(r,i),name) {return https_header_value(r,i);}
        i=i+1;
    }
    return 0;
}

fn nh_valid_method(method) {
    let n=h2c_zlen(method,32);
    if n<1 || h2c_equal(method,"CONNECT") {return 0;}
    let i=0;
    while i<n {
        if !hc_token(load8(method+i)) {return 0;}
        i=i+1;
    }
    return n;
}
fn nh_add_identity(fields,count) {
    let offset=hc_field_offset(count,256);
    if offset<0 {return 0;}
    let row=fields+offset;
    store64(row,"accept-encoding");store64(row+8,15);
    store64(row+16,"identity");store64(row+24,8);
    return count+1;
}
fn nh_prepare(o,method,url,headers,body,n,redirects) {
    let mn=nh_valid_method(method);
    if !mn || h2c_zlen(url,16384)<1 || h2c_zlen(headers,65536)<0 || n>67108864 || !cr_span(body,n) {return 0;}
    let r=cr_alloc(nh_response_size());
    if !r {return 0;}
    let arena=cr_alloc(1048576);
    if !arena {return https_response_free(r);}
    store64(r+200,arena);
    store64(r+72,load64(o+8));store64(r+440,1);store64(r+448,load64(o+16));store64(r+456,1);
    store64(r+544,redirects);
    store64(r+400,hc_alloc(r,96));store64(r+232,hc_alloc(r,16+16384));
    store64(r+240,hc_alloc(r,8193));store64(r+472,hc_alloc(r,4096));
    store64(r+144,hc_string(r,method,mn));store64(r+416,h2c_equal(method,"HEAD"));
    store64(r+160,body);store64(r+168,n);store64(r+432,body!=0);
    let fields=hc_alloc(r,32*256);
    if !fields || !hc_url(r,url) || !tls_verify_identity(load64(r+104),hc_length(load64(r+104))) {
        return https_response_free(r);
    }
    let count=nh_add_identity(fields,hc_collect_fields(r,headers,fields,255));
    if !count {return https_response_free(r);}
    store64(r+528,count);
    store64(r+536,fields);
    hc_reset_response(r);
    return r;
}

// Caller headers may carry application-specific secrets. Even an unknown
// field prevents cross-origin forwarding. Never automatically replay a
// credentialed request, a non-GET/HEAD method or an explicit body.
fn nh_follow(remaining,safe_method,credentials,body,custom,same_origin) {
    return remaining>0 && safe_method && !credentials && !body && (!custom || same_origin);
}
fn nh_next_request(o,r,method,headers) {
    let location=load64(r+288);
    if !location || !load8(location) {return nh_error(o,"Missing redirect location");}
    let used=https_redirect_count(r);
    let remaining=load64(o+16)-used;
    if remaining<=0 {return nh_error(o,"Too many HTTPS redirects");}
    let url=hc_redirect_url(r,location);
    if !url {return nh_error(o,"Invalid redirect URL");}
    let next=nh_prepare(o,method,url,headers,0,0,used+1);
    if !next {return nh_error(o,"Invalid redirect or HTTPS downgrade");}
    let same=hc_equal(load64(r+104),load64(next+104))
        && hc_decimal(load64(r+136))==hc_decimal(load64(next+136));
    let safe=load64(r+416) || h2c_equal(method,"GET");
    if !nh_follow(remaining,safe,load64(r+424),load64(r+432),load64(r+528)>1,same) {
        https_response_free(next);
        return nh_error(o,"Refusing to forward request on redirect");
    }
    return next;
}
