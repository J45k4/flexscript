import "session.flex";

// All transports return at most one complete JSON event per poll. A poll
// cannot overwrite an event until the host has accepted or rejected it.
fn cx_ready(c,p,n) {
    if n<1 || n>2097152 || net_length(p)!=n || !ws_utf8(p,n) {return cx_invalid(c);}
    if p!=cx_event(c) {net_copy(cx_event(c),p,n+1);}
    store64(c+200,1);return 1;
}
fn cx_post(c) {
    let remaining=load64(c+40)-net_now();
    if remaining<=0 {return cx_fail(c,"timeout","Codex request timed out.");}
    let opts=http_client_options();if !opts {return cx_transport_error(c);}
    store64(opts,remaining);store64(opts+24,1);
    let r=http_client_start("POST",load64(c+16),cx_http_headers(c),load64(c+136),load64(c+144),opts);
    http_client_options_free(opts);cx_drop_body(c);
    if !r {return cx_transport_error(c);}
    store64(c+96,r);store64(c+32,7);store64(c+80,1);store64(c+64,0);
    store64(c+160,0);store64(c+168,0);store64(c+176,0);store64(c+184,0);
    store64(c+192,0);store64(c+232,0);store64(c+240,0);
    return 0;
}
fn cx_media_type(value,kind) {
    if !value {return 0;}
    let i=0;while load8(kind+i) {
        if hc_lower(load8(value+i))!=load8(kind+i) {return 0;}i=i+1;
    }
    while load8(value+i)==32 || load8(value+i)==9 {i=i+1;}
    return !load8(value+i) || load8(value+i)==59;
}
fn cx_sse_line(c,p,n) {
    let used=load64(c+160);let lines=load64(c+184);let out=cx_event(c);
    if !n {
        if !lines {return 0;}
        store64(c+160,0);store64(c+184,0);store8(out+used,0);
        if net_equal(out,"[DONE]") {return cx_fail(c,"incomplete","Codex stream ended before completion.");}
        return cx_ready(c,out,used);
    }
    // SSE comments, event names, retry and id fields carry no JSON bytes.
    if n<4 || load8(p)!=100 || load8(p+1)!=97 || load8(p+2)!=116 || load8(p+3)!=97 {return 0;}
    let at=4;
    if n>4 {
        if load8(p+4)!=58 {return 0;}at=5;
        if at<n && load8(p+at)==32 {at=at+1;}
    }
    if used+(lines>0)+n-at>2097152 {return cx_invalid(c);}
    if lines {store8(out+used,10);used=used+1;}
    net_copy(out+used,p+at,n-at);store64(c+160,used+n-at);store64(c+184,lines+1);return 0;
}
// The HTTP client retains dechunked bytes. Keep independent cursors for
// scan and line start so partial lines never get rescanned between polls.
fn cx_sse(c,r) {
    let p=http_client_data(r);let n=http_client_size(r);let i=load64(c+168);
    if !i && n && load8(p)==239 {
        if n<3 {return 0;}
        if load8(p+1)==187 && load8(p+2)==191 {i=3;store64(c+176,i);}
    }
    while i<n {
        let b=load8(p+i);let start=load64(c+176);let cr=load64(c+192);
        store64(c+192,b==13);i=i+1;
        if !b || i-start>2097160 {return cx_invalid(c);}
        if b==10 || b==13 {
            store64(c+176,i);
            if !(cr && b==10) {
                let ready=cx_sse_line(c,p+start,i-start-1);
                if ready {store64(c+168,i);return ready;}
            }
        }
    }
    store64(c+168,i);return 0;
}
fn cx_http_step(c) {
    let r=load64(c+96);
    // Drain every event in the previous TLS read before asking for more.
    if load64(c+232)==1 {
        let ready=cx_sse(c,r);if ready {return ready;}
    }
    if load64(c+240) {return cx_fail(c,"incomplete","Codex stream ended before completion.");}
    if http_client_sending(r) {store64(c+72,1);}
    let result=http_client_step(r);let status=http_client_status(r);
    if status>=200 {store64(c+64,status);}
    if status==401 || status==403 || status==429 {return cx_status_error(c,status);}
    if result<0 {return cx_transport_error(c);}
    if !result && !http_client_size(r) {return 0;}
    if result {store64(c+240,1);}
    if !load64(c+232) {
        let content=http_client_header(r,"Content-Type");
        if status==200 && cx_media_type(content,"text/event-stream") {store64(c+232,1);}
        else if cx_media_type(content,"application/json") {store64(c+232,2);}
        else if status!=200 {return cx_status_error(c,status);}
        else {return cx_invalid(c);}
    }
    if load64(c+232)==1 {return cx_sse(c,r);}
    if !result {return 0;}
    return cx_ready(c,http_client_data(r),http_client_size(r));
}
