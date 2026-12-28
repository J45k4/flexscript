// One options object can serve successive synchronous requests. Each
// request receives a fresh deadline. A loaded CA store can be reused.
import "../tls/stream.flex";

// Timeout, body limit, redirect count, ALPN offer, trust, trust ownership,
// lowest/highest version, optional suite, first group, last error.
fn https_options() {
    let o=cr_alloc(88);
    if !o {return 0;}
    store64(o,30000);store64(o+8,8388608);store64(o+24,3);
    store64(o+48,0x0303);store64(o+56,0x0304);store64(o+72,29);
    return o;
}
fn https_options_free(o) {
    if o>0 {
        if load64(o+40)==2 {tls_trust_free(load64(o+32));}
        cr_free(o,88);
    }
    return 0;
}
fn https_error(o) {
    if o<=0 {return "Missing HTTPS options";}
    return load64(o+80);
}
fn nh_error(o,message) {store64(o+80,message);return 0;}
fn nh_limits(timeout,limit,redirects) {
    return timeout>0 && timeout<=3600000 && limit>=0 && limit<=67108864 && redirects>=0 && redirects<=10;
}
fn https_options_limits(o,timeout_ms,body_limit,redirects) {
    if o<=0 {return 0;}
    if !nh_limits(timeout_ms,body_limit,redirects) {return nh_error(o,"Invalid HTTPS limits");}
    store64(o,timeout_ms);store64(o+8,body_limit);store64(o+16,redirects);
    return 1;
}
fn https_options_protocol(o,mask) {
    if o<=0 {return 0;}
    if mask<1 || mask>3 {return nh_error(o,"Invalid HTTPS protocol offer");}
    store64(o+24,mask);return 1;
}
fn https_options_tls(o,low,high,suite,group) {
    if o<=0 {return 0;}
    if !nt_policy_ok(load64(o+24),low,high,suite,group) {return nh_error(o,"Invalid TLS configuration");}
    store64(o+48,low);store64(o+56,high);store64(o+64,suite);store64(o+72,group);
    return 1;
}

// Mode 0 means automatic discovery, 1 borrowed store, 2 owned store,
// 3 explicitly configured trust source failed. Mode 3 stays closed until
// the application deliberately selects a valid source again.
fn nh_trust_mode(requested,count) {
    if !requested {return 0;}
    if count<1 || (requested!=1 && requested!=2) {return 3;}
    return requested;
}
fn nh_set_trust(o,t,requested) {
    let mode=nh_trust_mode(requested,tls_trust_count(t));
    if load64(o+40)==2 {
        if t!=load64(o+32) {tls_trust_free(load64(o+32));}
        else if mode==1 {mode=2;}
    }
    store64(o+32,t);store64(o+40,mode);
    if mode==3 {return nh_error(o,"Cannot load the configured CA store");}
    store64(o+80,0);
    return 1;
}
fn https_options_system(o) {return o>0 && nh_set_trust(o,0,0);}
fn https_options_trust(o,trust) {return o>0 && nh_set_trust(o,trust,1);}
fn https_options_ca(o,path) {return o>0 && nh_set_trust(o,tls_trust_file(path),2);}
