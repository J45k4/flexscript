// HTTP/2 integration driver for one real TLS connection. The peer holds
// stream 1 open until stream 3 arrives on the same authenticated session.
import "https";

fn session_test(s,p) {
    let h=https_h2_client(s);
    if !h || https_h2_failed(s) || https_h2_timeout(s,0) || !https_h2_timeout(s,10000)
        || https_h2_wait(s,99) || https_h2_request(s,"GET","https://elsewhere.test/","",0,0)
        || https_h2_request(s,"GET","/hold","Host: elsewhere.test",0,0) {return 1;}
    let one=https_h2_request(s,"GET","/hold","X-Only-Here: first",0,0);
    let two=https_h2_request(s,"GET","/release",0,0,0);
    let reset=https_h2_request(s,"GET","/reset",0,0,0);
    let i=0;
    while i<260123 {store8(p+i,43*i+133);i=i+1;}
    let big=https_h2_request(s,"POST","/post","X-Test: hello",p,260123);
    if one!=1 || two!=3 || reset!=5 || big!=7 || !h2_ping(h,"abcdefgh") {return 2;}
    if !https_h2_wait(s,two) || h2_status(h,two)!=200 || h2_size(h,two)!=3
        || !crypto_equal(h2_data(h,two),"two",3) || !h2c_equal(h2_header(h,two,"X-Order"),"second") {return 3;}
    if !https_h2_wait(s,one) || h2_size(h,one)!=3 || !crypto_equal(h2_data(h,one),"one",3)
        || !h2c_equal(h2_header(h,one,"x-order"),"first") {return 4;}
    if https_h2_wait(s,reset) || h2_done(h,reset)!= -1 || h2_stream_error(h,reset)!=7
        || https_h2_failed(s) || !h2_release(h,reset) {return 5;}
    if !https_h2_wait(s,big) || h2_size(h,big)!=260123 || !crypto_equal(h2_data(h,big),p,260123)
        || !h2_release(h,big) || !h2_settings_acked(h) || h2_ping_pending(h) {return 6;}
    let cancel=https_h2_request(s,"POST","/must-not-send",0,p,100);
    if cancel!=9 || !h2_cancel(h,cancel) || https_h2_wait(s,cancel) || !h2_release(h,cancel) {return 7;}
    // More requests than the entire 16-stream table, while retaining the
    // earliest two results. HPACK context and dynamic tables evolve.
    i=0;
    while i<22 {
        let id=https_h2_request(s,"GET","/",0,0,0);
        if id!=11+2*i || !https_h2_wait(s,id) || h2_size(h,id)!=2
            || !crypto_equal(h2_data(h,id),"ok",2) || !h2_release(h,id) {return 8;}
        i=i+1;
    }
    if !https_h2_wait(s,one) || !crypto_equal(h2_data(h,two),"two",3)
        || !h2c_equal(h2_header(h,one,"x-order"),"first") || !h2_release(h,one)
        || !h2_release(h,two) || https_h2_wait(s,one) || https_h2_failed(s) {return 9;}
    return 0;
}
fn main(argc,argv) {
    if argc!=4 {return 10;}
    let path=load64(argv+8);let origin=load64(argv+16);let version=hc_decimal(load64(argv+24));
    let o=https_options();let p=cr_alloc(260123);
    if !o || !p || !https_options_ca(o,path) || !https_options_tls(o,version,version,0,29)
        || !https_options_limits(o,10000,300000,0) || !https_options_protocol(o,1)
        || https_h2_open(origin,o) || !https_error(o) || !https_options_protocol(o,3)
        || https_h2_open("https://server.test/path",o) || !https_error(o) {return 11;}
    let s=https_h2_open(origin,o);
    if !s || https_error(o) {return 12;}
    let result=session_test(s,p);
    https_h2_close(s);
    https_options_free(o);
    cr_free(p,260123);
    return result;
}
