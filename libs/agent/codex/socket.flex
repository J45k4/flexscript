import "http.flex";

// One response.create per exchange. Keep the original POST body only until
// the upgrade succeeds, so an unsupported upgrade can switch protocols.
fn cx_create(c) {
    let prefix="{\"type\":\"response.create\",";let k=net_length(prefix);
    let n=load64(c+144)+k-1;let p=alloc(n);if p<=0 {return cx_transport_error(c);}
    net_copy(p,prefix,k);net_copy(p+k,load64(c+136)+1,n-k);
    let ok=websocket_frame(load64(c+104),1,p,n);syscall(11,p,n,0,0,0,0);
    if !ok {return cx_fail(c,"request","Cannot frame Codex request.");}
    cx_drop_body(c);store64(c+32,4);store64(c+120,0);return 0;
}
fn cx_ws_begin(c,reuse) {
    store64(c+80,2);store64(c+152,0);
    if reuse && load64(c+104) && net_now()-load64(c+112)<45000 &&
       websocket_idle(load64(c+104)) && http_upgrade_quiet(load64(c+96)) {
        store64(c+64,101);return cx_create(c);
    }
    cx_disconnect(c);
    let r=http_upgrade_open(load64(c+16),load64(c+8));if !r {return cx_transport_error(c);}
    store64(c+96,r);store64(c+32,1);
    let w=websocket_new(0,8388608);if !w {return cx_transport_error(c);}
    store64(c+104,w);
    if !websocket_client_key(cx_key(c)) {return cx_transport_error(c);}
    let n=websocket_client_request(http_upgrade_authority(r),http_upgrade_target(r),
        cx_key(c),cx_ws_headers(c),cx_io(c),16384);
    if n<=0 {return cx_transport_error(c);}
    store64(c+128,n);store64(c+120,0);return 0;
}
fn cx_ws_write(c,phase) {
    let w=load64(c+104);let p=websocket_output(w);let n=websocket_output_size(w);
    if phase==2 {p=cx_io(c);n=load64(c+128);}
    let at=load64(c+120);let count=n-at;if count>16384 {count=16384;}
    // OpenSSL may consume bytes even when the call asks us to retry.
    if phase==4 {store64(c+72,1);}
    let sent=http_upgrade_io(load64(c+96),1,p+at,count);
    if sent==-2 {return 0;}if sent<=0 {return cx_transport_error(c);}
    at=at+sent;store64(c+120,at);
    if at==n {
        store64(c+120,0);store64(c+32,5);
        if phase==2 {store64(c+32,3);cx_zero(cx_io(c),16384);}
        if phase==6 && !codex_dispatched(c) {store64(c+32,8);}
    }
    return 0;
}
fn cx_upgrade_status(p,end) {
    let scratch=alloc(end*2+4096);if scratch<=0 {return 0;}
    let headers=ws_headers(p,end,scratch);let status=0;
    if headers {
        let line=load64(headers);
        if net_length(line)>=12 && hc_prefix(line,"HTTP/1.1 ") && (!load8(line+12) || load8(line+12)==32) {
            store8(line+12,0);status=hc_decimal(line+9);
        }
    }
    syscall(11,scratch,end*2+4096,0,0,0,0);return status;
}
fn cx_upgrade_read(c) {
    let at=load64(c+120);let p=cx_io(c);
    let n=http_upgrade_io(load64(c+96),0,p+at,16384-at);
    if n==-2 {return 0;}if n<=0 {return cx_transport_error(c);}
    at=at+n;store64(c+120,at);let end=websocket_header_size(p,at);
    if !end {return 0;}if end<0 {return cx_invalid(c);}
    let status=cx_upgrade_status(p,end);
    if status<100 || status>599 {return cx_invalid(c);}
    store64(c+64,status);
    if status!=101 {
        // This is the only fallback edge. No model payload has been sent.
        if load64(c)==3 && (status==404 || status==405 || status==426) {
            cx_disconnect(c);store64(c+88,1);return cx_post(c);
        }
        return cx_status_error(c,status);
    }
    if websocket_client_verify(p,end,cx_key(c))!=end {return cx_invalid(c);}
    // The upgrade may carry initial metadata or a ping. Drain these before
    // sending the model request. Unsolicited output cannot belong to it.
    if at>end {
        if websocket_feed(load64(c+104),p+end,at-end)!=at-end {return cx_invalid(c);}
        store64(c+152,at-end);store64(c+32,8);return 0;
    }
    return cx_create(c);
}
fn cx_frames(c) {
    let w=load64(c+104);let op=websocket_next(w);
    if op<0 || op==2 {return cx_invalid(c);}
    if op==8 {return cx_fail(c,"incomplete","Codex WebSocket closed before completion.");}
    if op==9 {
        if !websocket_frame(w,10,websocket_data(w),websocket_size(w)) {return cx_invalid(c);}
        store64(c+32,6);store64(c+120,0);return 0;
    }
    if op==10 {return 0;}
    if op==1 {return cx_ready(c,websocket_data(w),websocket_size(w));}
    let room=websocket_input_capacity(w);if room>16384 {room=16384;}
    if room<=0 {return cx_invalid(c);}
    let n=http_upgrade_io(load64(c+96),0,cx_io(c),room);
    if n==-2 {return 0;}if n<=0 {return cx_transport_error(c);}
    let total=load64(c+152)+n;
    if total>8388608 || websocket_feed(w,cx_io(c),n)!=n {return cx_invalid(c);}
    store64(c+152,total);return 0;
}
fn codex_poll(c) {
    if !codex_busy(c) {return -1;}
    let now=net_now();
    if now<0 || now>=load64(c+40) {return cx_fail(c,"timeout","Codex request timed out.");}
    if load64(c+200) {return 1;}
    store64(c+208,0);
    let phase=load64(c+32);
    if phase==7 {return cx_http_step(c);}
    if phase==1 {
        let ready=http_upgrade_step(load64(c+96));
        if ready<0 {return cx_transport_error(c);}
        if ready {store64(c+32,2);}return 0;
    }
    if phase==3 {return cx_upgrade_read(c);}
    if phase==8 && websocket_idle(load64(c+104)) {return cx_create(c);}
    if phase==5 || phase==8 {return cx_frames(c);}
    return cx_ws_write(c,phase);
}
fn codex_data(c) {if c && load64(c+200) {return cx_event(c);}return 0;}
