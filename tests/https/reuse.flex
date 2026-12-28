// Exercise successive one-shot calls in one process. The harness limits
// descriptors and address space and keeps two independent results live.
import "https";

fn reuse_check(r,url,protocol) {
    if !r || https_status(r)!=200 || https_protocol(r)!=protocol || https_alpn(r)!=protocol
        || https_tls_version(r)!=0x0304 || !https_cipher(r) || https_redirect_count(r)!=2
        || !h2c_equal(https_url(r),url) || https_size(r)!=10 || !crypto_equal(https_data(r),"redirected",10)
        || load8(https_data(r)+10) || !h2c_equal(https_header(r,"X-PEER"),"native-test")
        || https_header(r,"absent") || https_header_name(r,-1) || https_header_value(r,https_header_count(r)) {return 0;}
    let i=0;
    while i<https_header_count(r) {
        if !https_header_name(r,i) || !https_header_value(r,i) {return 0;}
        i=i+1;
    }
    return i>=2;
}

fn main(argc,argv) {
    if argc!=6 {return 1;}
    let path=load64(argv+8);let other=load64(argv+16);
    let start=load64(argv+24);let final=load64(argv+32);let root=load64(argv+40);
    let o=https_options();let t=tls_trust_file(path);
    if !o || !t || !https_options_ca(o,path) || !https_options_limits(o,8000,10,2)
        || !https_options_protocol(o,1) {return 2;}
    let a=https_request("GET",start,0,0,0,o);
    if !reuse_check(a,final,1) || https_error(o) || !https_options_trust(o,t)
        || !https_options_protocol(o,2) {return 3;}
    let b=https_request("GET",start,0,0,0,o);
    if !reuse_check(b,final,2) || https_error(o) {return 4;}
    // Neither an unloaded explicit store nor a valid but unrelated CA may
    // silently select system roots or reuse the last successful connection.
    if https_options_trust(o,0) || https_request("GET",root,0,0,0,o) || !https_error(o)
        || !https_options_ca(o,other) || https_request("GET",root,0,0,0,o) || !https_error(o)
        || !https_options_trust(o,t) || tls_trust_count(t)!=1 {return 5;}
    let i=0;
    while i<24 {
        let protocol=1+(i&1);
        let limit=2;
        if (i&2) {limit=1;}
        if !https_options_protocol(o,protocol) || !https_options_limits(o,8000,limit,0) {return 6;}
        let r=https_request("GET",root,"",0,0,o);
        if limit==1 {
            if r || !https_error(o) {return 7;}
        }else if !r || https_error(o) || https_status(r)!=200 || https_size(r)!=2
            || !crypto_equal(https_data(r),"ok",2) || https_protocol(r)!=protocol
            || https_redirect_count(r) || !h2c_equal(https_header(r,"x-peer"),"native-test") {return 8;}
        https_response_free(r);
        i=i+1;
    }
    https_options_free(o);
    if tls_trust_count(t)!=1 {return 9;}
    tls_trust_free(t);
    if !reuse_check(a,final,1) {return 10;}
    https_response_free(a);
    if !reuse_check(b,final,2) {return 11;}
    https_response_free(b);
    return 0;
}
