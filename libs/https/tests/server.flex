// Socket-free tests of the application adapter. Supply authenticated
// request bytes directly, with IP authorities and no SNI. Live peers
// separately check the TLS boundary, virtual hosts and stream lifecycle.
import "../server.flex";

fn web_slot(s,index) {
    let c=cr_alloc(nhs_connection_size());if !c {return 0;}
    store64(c,s);store64(c+40,1);store64(c+160,index);
    store64(nhs_slot(s,index),c);
    return c;
}
fn web_clear(s,c) {
    nhs_forget_request(c);
    nhs_charge(c,0);
    cr_free(load64(c+128),load64(c+136));
    store64(nhs_slot(s,load64(c+160)),0);
    return cr_free(c,nhs_connection_size());
}
fn web_unselected(s) {
    return !https_server_request(s) && !https_server_body(s) && !https_server_size(s)
        && !https_server_protocol(s) && !https_server_stream_id(s) && !https_server_name(s)
        && !https_server_version(s) && !https_server_suite(s) && !https_server_resumed(s)
        && !https_server_client_fingerprint(s) && !https_server_abort(s)
        && !https_server_reply(s,200,0,0,0,0);
}
fn web_two_requests(s) {
    let a=web_slot(s,0);let b=web_slot(s,63);if !a || !b {return 1;}
    let head="HEAD /two HTTP/1.1\r\nHost: [::1]:443\r\n\r\n";
    let post="POST /one?x=3 HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 4\r\nX-Test: value\r\n\r\n";
    let sentinel=m_slice("mine",4);
    let i=0;
    while i<m_len(post) {
        if !nhs_http1_input(a,post+i,1) || https_server_next(s) {return 2;}
        i=i+1;
    }
    if https_server_reserved(s)!=4 || !nhs_http1_input(a,"a",1)
        || !nhs_http1_input(b,head,m_len(head)) || !m_eq(sentinel,"mine") {return 3;}
    // Resetting caller scratch cannot recycle either request's arena.
    m_reset(0);m_take(32768);
    if https_server_next(s)!=200 || !m_eq(http_request_path(https_server_request(s)),"/two")
        || https_server_size(s) || !https_server_body(s) || https_server_protocol(s)!=1
        || https_server_stream_id(s) || https_server_poll(s,0) || https_server_next(s) {return 4;}
    if !https_server_reply(s,200,"text/plain",0,200,"X-Test: yes") || !web_unselected(s)
        || https_server_reserved(s)!=4 {return 5;}
    let expected="HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: text/plain\r\nContent-Length: 200\r\nX-Test: yes\r\n\r\n";
    if load64(b+136)!=m_len(expected) || !crypto_equal(load64(b+128),expected,m_len(expected)) {return 6;}
    let p=cr_alloc(4);if !p {return 7;}
    store8(p,97);store8(p+1,0);store8(p+2,255);store8(p+3,10);
    if !nhs_http1_input(a,p+1,3) || https_server_next(s)!=200 {return 8;}
    let req=https_server_request(s);let body=https_server_body(s);
    if !m_eq(http_request_method(req),"POST") || !m_eq(http_request_path(req),"/one")
        || !m_eq(http_request_query(req),"x=3") || !m_eq(http_request_header(req,"x-test"),"value")
        || https_server_size(s)!=4 || !crypto_equal(body,p,4) {return 9;}
    // Rejected responses leave the borrowed views and the charge intact.
    if https_server_reply(s,199,0,0,0,0) || https_server_reply(s,600,0,0,0,0)
        || https_server_reply(s,200,0,0,1,0) || https_server_reply(s,200,0,body,9,0)
        || https_server_reply(s,200,"x\r\nBad: type",body,4,0)
        || https_server_reply(s,200,0,body,4,"X: fine\r\ncontent-LENGTH: 9")
        || https_server_reply(s,200,0,body,4,"connection: x")
        || https_server_reply(s,200,0,body,4,"X: a\nb")
        || https_server_reply(s,200,0,body,4,"X: a\r\n\r\n")
        || https_server_reply(s,200,0,body,4,"Transfer-Encoding: chunked")
        || https_server_request(s)!=req || https_server_body(s)!=body
        || https_server_reserved(s)!=4 || !crypto_equal(body,p,4) {return 10;}
    if !https_server_reply(s,201,0,body,4,0) || !web_unselected(s)
        || !crypto_equal(load64(a+128)+load64(a+136)-4,p,4) {return 11;}
    web_clear(s,a);web_clear(s,b);cr_free(p,4);
    if https_server_reserved(s) || https_server_next(s) {return 12;}
    return 0;
}
fn web_status(s,text,status) {
    let c=web_slot(s,4);if !c {return 0;}
    let ok=nhs_http1_input(c,text,m_len(text)) && load64(c+40)==3 && !https_server_next(s)
        && load64(c+136)>12 && crypto_equal(load64(c+128)+9,status,3);
    web_clear(s,c);
    return ok;
}
fn web_rejections(s) {
    let prefix="POST / HTTP/1.1\r\nHost: 127.0.0.1\r\n";
    if !web_status(s,m_cat(prefix,"Content-Length: 17\r\n\r\n"),"413")
        || !web_status(s,m_cat(prefix,"Content-Length: 9\r\n\r\n"),"503")
        || !web_status(s,m_cat(prefix,"Content-Length: 1\r\n\r\nab"),"400")
        || !web_status(s,m_cat(prefix,"Content-Length: 0\r\nContent-Length: 0\r\n\r\n"),"400")
        || !web_status(s,m_cat(prefix,"Transfer-Encoding: chunked\r\n\r\n"),"400")
        || !web_status(s,m_cat(prefix,"Host: 127.0.0.1\r\n\r\n"),"400")
        || !web_status(s,m_cat(prefix,"Upgrade: other\r\n\r\n"),"501")
        || !web_status(s,m_cat(prefix,"Expect: unknown\r\n\r\n"),"417")
        || !web_status(s,"GET /%00% HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n","400")
        || !web_status(s,"GET / HTTP/1.1\r\nHost: [::1]:65536\r\n\r\n","400") {return 13;}
    let header=cr_alloc(8193);if !header {return 14;}
    cr_fill(header,65,8192);
    if !web_status(s,header,"431") {return 15;}
    cr_copy(header+8188,"\r\n\r\n",4);
    if nhs_header_byte(header,8191,10)!=8192 || nhs_header_byte(header,8192,0)!= -1 {return 16;}
    cr_free(header,8193);
    return 0;
}
fn web_limits(s) {
    if !web_unselected(0) || !web_unselected(s) || https_server_next(0)
        || https_server_port(0) || https_server_poll(s,-1) || https_server_poll(s,2147483648)
        || https_server_bind(0,"127.0.0.1",0,0,0,100) || https_server_stop(0) {return 17;}
    let a=web_slot(s,20);let b=web_slot(s,30);if !a || !b {return 18;}
    if !nhs_charge(a,3) || !nhs_charge(b,5) || nhs_room(b)!=5 || nhs_charge(a,4)
        || nhs_charge(b,-1) || https_server_reserved(s)!=8 || !nhs_charge(a,0)
        || !nhs_charge(b,8) || nhs_room(a)!=0 || https_server_reserved(s)!=8 {return 19;}
    web_clear(s,a);web_clear(s,b);
    if nhs_wire_advance(0,0,16384,16385)!= -1 || nhs_wire_advance(0,1,16384,1)!= -1
        || nhs_body_next(2,2,1)!= -1 || nhs_body_next(0,16384,16384)!=16384 {return 20;}
    return 0;
}
fn main() {
    let s=cr_alloc(nhs_size());if !s {return 21;}
    store64(s+24,16);store64(s+32,8);store64(s+48,2000);
    let rc=web_limits(s);
    if !rc {rc=web_two_requests(s);}
    if !rc {rc=web_rejections(s);}
    cr_free(s,nhs_size());m_reset(0);
    return rc;
}
