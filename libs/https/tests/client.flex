// The public options, owned response and shared HTTP/1.x codec are
// exercised without a resolver, a socket or an installed root store.
import "../../https.flex";
import "../../crypto/tests/fixtures/tls13.flex";

fn web_test_init(o,t) {
    if !o || !t || https_error(o) || https_options_limits(o,0,0,0)
        || https_options_limits(o,1,67108865,0) || https_options_limits(o,1,0,11)
        || !https_options_limits(o,1,0,0) || !https_options_limits(o,3600000,67108864,10)
        || !https_options_limits(o,30000,64,3) {return 1;}
    if !https_options_protocol(o,2) || https_options_protocol(o,0) || https_options_protocol(o,4)
        || load64(o+24)!=2 || !https_options_protocol(o,3) || https_options_tls(o,770,772,0,29)
        || https_options_tls(o,771,771,0x1301,29) || !https_options_tls(o,771,772,0,29) {return 2;}
    if !https_options_trust(o,t) || https_options_trust(o,0) || !https_error(o)
        || https_request("GET","https://server.test/",0,0,0,o) || !https_error(o)
        || !https_options_system(o) || https_error(o) || !https_options_trust(o,t) {return 3;}
    if https_get_url("http://server.test/") || https_request("GET","https://host:0/",0,0,0,o)
        || https_request("GET","https://user@example.com/",0,0,0,o)
        || https_request("GET","https://192.000.2.1/",0,0,0,o)
        || https_request("GET","https://[::1]:65536/",0,0,0,o)
        || https_request("GET","https://[1::2::3]/",0,0,0,o) {return 4;}
    let url="https://server.test/";
    if https_request("CONNECT",url,0,0,0,o) || https_request("GET /",url,0,0,0,o)
        || https_request("POST",url,0,0,1,o) || https_request("GET",url,0,"a",-1,o)
        || https_request("GET",url,"Host: server.test",0,0,o)
        || https_request("GET",url,"Content-Length: 6",0,0,o)
        || https_request("GET",url,"TE: trailers",0,0,o)
        || https_request("GET",url,"Transfer-Encoding: chunked",0,0,o)
        || https_request("GET",url,"A: v\nB: x",0,0,o)
        || https_request("GET",url,"A: v\r\n B: x",0,0,o)
        || https_request("GET",url,"A: v\r\n\r\n",0,0,o) {return 5;}
    return 0;
}
fn web_test_request(o,p) {
    let r=nh_prepare(o,"POST","HTTPS://[::1]:445?key=value#ignored","X-A:  value\t\r\nEmpty:","",0,0);
    if !r || !hc_wire(r) || load64(r+528)!=3 || !h2c_equal(load64(r+104),"::1")
        || !h2c_equal(load64(r+120),"/?key=value") || !h2c_equal(load64(r+136),"445")
        || !h2c_equal(https_url(r),"HTTPS://[::1]:445?key=value") {return 10;}
    let want="POST /?key=value HTTP/1.1\r\nHost: [::1]:445\r\nConnection: close\r\nAccept-Encoding: identity\r\nX-A:  value\t\r\nEmpty:\r\nContent-Length: 0\r\n\r\n";
    if !h2c_equal(load64(r+216),want) || load64(r+224)!=hc_length(want) {return 11;}
    let fields=load64(r+536);
    if !h2c_equal(load64(fields),"X-A") || load64(fields+8)!=3 || load64(fields+24)!=5
        || !crypto_equal(load64(fields+16),"value",5) || load64(fields+56)
        || !h2c_equal(load64(fields+64),"accept-encoding") || !h2c_equal(load64(fields+80),"identity") {return 12;}
    https_response_free(r);
    let i=0;
    while i<256 {cr_copy(p+5*i,"A:b\r\n",5);i=i+1;}
    store8(p+1280,0);
    if nh_prepare(o,"GET","https://a.test/",p,0,0,0) {return 13;}
    store8(p+1275,0);
    r=nh_prepare(o,"GET","https://a.test/",p,0,0,0);
    if !r || load64(r+528)!=256 {return 14;}
    https_response_free(r);
    return 0;
}
fn web_test_next(o,method,headers,body,loc,expected) {
    let r=nh_prepare(o,method,"https://a.test/a/b?old",headers,body,0,1);
    if !r {return 0;}
    store64(r+288,loc);
    let next=nh_next_request(o,r,method,headers);
    https_response_free(r);
    let ok=!next && !expected;
    if next && expected {ok=h2c_equal(https_url(next),expected) && https_redirect_count(next)==2;}
    https_response_free(next);
    return ok;
}
fn web_test_redirects(o) {
    return web_test_next(o,"GET","",0,"../final#x/../wrong","https://a.test/final")
        && web_test_next(o,"HEAD","",0,"?v=2/../#z","https://a.test/a/b?v=2/../")
        && web_test_next(o,"GET","",0,"#ignore/../","https://a.test/a/b?old")
        && web_test_next(o,"GET","",0,"/new/./q/%2e%2e/end","https://a.test/new/q/%2e%2e/end")
        && web_test_next(o,"GET","",0,"//b.test/new","https://b.test/new")
        && web_test_next(o,"GET","X-Key: x",0,"https://A.test:443/c","https://A.test:443/c")
        && web_test_next(o,"GET","X-Key: x",0,"https://a.test:444/c",0)
        && web_test_next(o,"GET","X-Key: x",0,"//b.test/c",0)
        && web_test_next(o,"GET","Authorization: example",0,"/c",0)
        && web_test_next(o,"HEAD","Cookie: example",0,"/c",0)
        && web_test_next(o,"GET","","","/c",0) && web_test_next(o,"POST","",0,"/c",0)
        && web_test_next(o,"GET","",0,"HTTP://a.test/",0) && web_test_next(o,"GET","",0,"file:///tmp",0);
}
fn web_test_reset(r) {
    hc_reset_response(r);
    store64(r,5);store64(r+40,0);store64(r+64,0);store64(r+296,0);store64(r+384,0);
}
fn web_test_malformed(r,text) {
    web_test_reset(r);
    return hc_decode_bytes(r,text,hc_length(text))== -1 && load64(r)==7 && load64(r+40);
}
fn web_test_response(o) {
    let r=nh_prepare(o,"GET","https://a.test/","",0,0,0);
    if !r {return 20;}
    let body=cr_alloc(65);if !body {return 21;}
    store64(r+56,body);
    let msg="HTTP/1.1 103 Hint\r\nX-Only: early\r\n\r\nHTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nX-Reply: one\r\nx-reply: two\r\n\r\n3;foo=bar\r\nabc\r\n2\r\nde\r\n0\r\nX-End: yes\r\n\r\n";
    let n=hc_length(msg);let i=0;
    while i<=n {
        web_test_reset(r);
        if hc_decode_bytes(r,msg,i)<0 || hc_decode_bytes(r,msg+i,n-i)<0 || load64(r)!=6
            || https_status(r)!=200 || https_size(r)!=5 || !h2c_equal(https_data(r),"abcde")
            || https_header_count(r)!=3 || !h2c_equal(https_header(r,"x-RePly"),"one")
            || !h2c_equal(https_header_value(r,2),"two") || https_header(r,"X-Only")
            || https_header(r,"X-End") || https_header_value(r,-1) || https_header_name(r,3) {return 22;}
        i=i+1;
    }
    if !web_test_malformed(r,"HTTP/1.1 204 X\r\nContent-Length: 1\r\n\r\n")
        || !web_test_malformed(r,"HTTP/1.1 205 X\r\nTransfer-Encoding: chunked\r\n\r\n1\r\na\r\n")
        || !web_test_malformed(r,"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n8000000000000000\r\n")
        || !web_test_malformed(r,"HTTP/1.1 200 OK\r\nContent-Length: 9223372036854775808\r\n\r\n")
        || !web_test_malformed(r,"HTTP/1.1 200 OK\r\nContent-Length: 1\r\nTransfer-Encoding: chunked\r\n\r\n")
        || !web_test_malformed(r,"HTTP/1.1 302 X\r\nLocation: /a\r\nLocation: /b\r\n\r\n")
        || !web_test_malformed(r,"HTTP/1.1 200\n\n") || !web_test_malformed(r,"HTTP/1.1 600 Unknown\r\n") {return 23;}
    web_test_reset(r);
    let info="HTTP/1.1 100 Continue\r\n\r\n";
    i=0;while i<8 {if hc_decode_bytes(r,info,hc_length(info))<0 {return 24;}i=i+1;}
    if hc_decode_bytes(r,info,hc_length(info))!= -1 {return 25;}
    https_response_free(r);
    return 0;
}
fn main() {
    let p=cr_alloc(4096);if !p {return 31;}
    let t=tls_trust_der(p,trace_root(p));let o=https_options();
    let code=web_test_init(o,t);
    if !code {code=web_test_request(o,p);}
    if !code && !web_test_redirects(o) {code=32;}
    if !code {code=web_test_response(o);}
    https_options_free(o);
    if tls_trust_count(t)!=1 {return 33;}
    tls_trust_free(t);cr_free(p,4096);
    return code;
}
