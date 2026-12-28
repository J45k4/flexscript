// Pipe-only HTTP/2 server for h2.mjs. Read and write short chunks so the
// transport-facing API sees splits inside frame headers and DATA bodies.
import "../../libs/http2/server.flex";
import "../../libs/http/request.flex";

fn h2sp_flush(h) {
    let n=h2_server_output_size(h);
    while n {
        if n>397 {n=397;}
        let wrote=syscall(1,1,h2_server_output(h),n,0,0,0);
        if wrote>0 {
            if !h2_server_drain(h,wrote) {return 0;}
        }else if wrote!= -4 {return 0;}
        n=h2_server_output_size(h);
    }
    return !h2_server_failed(h);
}
fn h2sp_reply(h,s,large) {
    let req=http_request_new();
    if http_request_parse(req,h2_server_headers(s),h2_server_headers_size(s))!=200
        || !m_eq(http_request_header(req,"host"),"example.org")
        || http_request_length(req)!=h2_server_size(s) {return 0;}
    let path=http_request_path(req);let method=http_request_method(req);
    let extra="X-Peer: native\r\nSet-Cookie: id=a\r\nSet-Cookie: other=b";
    if m_eq(path,"/echo") {
        if !m_eq(method,"POST") && !m_eq(method,"PUT") {return 0;}
        if !m_eq(http_request_query(req),"part=1") || !m_eq(http_request_header(req,"cookie"),"a=1; b=2")
            || http_request_repeated(req,"cookie") || http_request_header(req,"x-finished") {return 0;}
        return h2_server_respond(h,s,200,"application/octet-stream",h2_server_body(s),h2_server_size(s),extra);
    }
    if m_eq(method,"HEAD") && m_eq(path,"/head") {
        return h2_server_respond(h,s,200,"text/plain",0,9000000,extra);
    }
    if !m_eq(method,"GET") || h2_server_size(s) {return 0;}
    if m_eq(path,"/empty") {return h2_server_respond(h,s,204,0,0,0,extra);}
    if m_eq(path,"/large") {
        cr_copy(large,"X-Large: ",9);cr_fill(large+9,97,40000);store8(large+40009,0);
        let ok=h2_server_respond(h,s,200,"text/plain","large",5,large);
        cr_fill(large,42,40010);
        return ok;
    }
    if m_eq(path,"/again") {
        let v=http_request_header(req,"x-repeated");
        if !m_eq(v,"shared across requests") {return 0;}
        let q=http_request_query(req);
        return h2_server_respond(h,s,200,"text/plain",q,m_len(q),extra);
    }
    return 0;
}
fn h2sp_run(h,w) {
    if !h2sp_flush(h) {return 2;}
    while !h2_server_done(h) {
        let n=syscall(0,0,w,503,0,0,0);
        if n== -4 {n=0;}else if n<=0 {return 3;}
        let at=0;
        while at<n && !h2_server_done(h) {
            let used=h2_server_feed(h,w+at,n-at);
            if used<=0 {return 4;}
            at=at+used;
            let s=h2_server_next(h);
            while s {
                let mark=m_mark();
                let ok=h2sp_reply(h,s,w+512);
                m_reset(mark);
                if !ok {return 5;}
                s=h2_server_next(h);
            }
            if !h2sp_flush(h) {return 6;}
        }
    }
    if h2_server_reserved(h) {return 7;}
    // Let the client read our GOAWAY before closing its writable pipe.
    let tail=syscall(0,0,w,503,0,0,0);
    while tail>0 || tail== -4 {tail=syscall(0,0,w,503,0,0,0);}
    if tail<0 {return 8;}
    return 0;
}
fn main() {
    let h=h2_server_new(500000,1000000);let w=cr_alloc(40522);
    if !h || !w {return 1;}
    let code=h2sp_run(h,w);
    h2_server_free(h);cr_free(w,40522);
    return code;
}
