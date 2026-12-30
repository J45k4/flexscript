// Synchronous convenience adapter. The codec remains independent of I/O.
import "../../lib/tls.flex";
fn websocket_tls_options(ca,cert,key) {let p=alloc(32);if p<=0 {return 0;}store64(p,ca);store64(p+8,cert);store64(p+16,key);return p;}
fn websocket_tls_options_free(p) {if p {syscall(11,p,32,0,0,0,0);}return 0;}
fn ws_tls_connect(host,service,timeout,options) {
    if !tls_init() || !net_init() {return 0;}let session=alloc(32);if session<=0 {return 0;}store64(session+16,-1);store64(session+24,net_now()+timeout);let ctx=ffi_call(tls_ctx_new,ffi_call(tls_method,0,0,0,0,0,0),0,0,0,0,0);store64(session+8,ctx);if !ctx {tls_close(session);return 0;}ffi_call(tls_ctx_verify,ctx,1,0,0,0,0);let ok=ffi_call(tls_ctx_ctrl,ctx,123,0x303,0,0,0)==1;
    if load64(options) {ok=ok && ffi_call_i32(ffi_symbol(tls_library,"SSL_CTX_load_verify_locations"),ctx,load64(options),0,0,0,0)==1;}else {ok=ok && ffi_call_i32(tls_ctx_paths,ctx,0,0,0,0,0)==1;}
    if load64(options+8) || load64(options+16) {ok=ok && load64(options+8) && load64(options+16) && ffi_call_i32(ffi_symbol(tls_library,"SSL_CTX_use_certificate_chain_file"),ctx,load64(options+8),0,0,0,0)==1 && ffi_call_i32(ffi_symbol(tls_library,"SSL_CTX_use_PrivateKey_file"),ctx,load64(options+16),1,0,0,0)==1 && ffi_call_i32(ffi_symbol(tls_library,"SSL_CTX_check_private_key"),ctx,0,0,0,0,0)==1;}
    let ssl=ffi_call(tls_new,ctx,0,0,0,0,0);store64(session,ssl);
    if !ssl || !ok {tls_close(session);return 0;}
    let name=host;if load64(options+24) {name=load64(options+24);}
    let scratch=alloc(16);if scratch<=0 {tls_close(session);return 0;}
    ok=tls_identity(ssl,name,scratch);syscall(11,scratch,16,0,0,0,0);
    let remaining=load64(session+24)-net_now();
    if !ok || remaining<=0 {tls_close(session);return 0;}
    let fd=tcp_connect(host,service,remaining);store64(session+16,fd);
    if fd<0 || !tls_attach(ssl,fd) {tls_close(session);return 0;}
    while 1 {
        let result=ffi_call_i32(tls_handshake,ssl,0,0,0,0,0);
        if result==1 {
            if ffi_call(tls_verify_result,ssl,0,0,0,0,0)==0 {return session;}
            tls_close(session);return 0;
        }
        if !tls_retry(session,result) {tls_close(session);return 0;}
    }
    return 0;
}
fn ws_stream_write(w,p,n,deadline) {let session=load64(w+168);if session {store64(session+24,deadline);return tls_write(session,p,n);}return tcp_write(load64(w+160),p,n,deadline);}
fn ws_stream_read(w,p,n,deadline) {let session=load64(w+168);if session {store64(session+24,deadline);return tls_read(session,p,n);}return tcp_read(load64(w+160),p,n,deadline);}
// TLS options=0 means plain TCP; a nonzero options record requires verified TLS.
// DNS uses the system resolver synchronously, as in tcp_connect(). No redirects.
fn websocket_connect(host,service,path,headers,timeout,limit,options) {
    if !host || !service || timeout<1 || timeout>3600000 {return 0;}let w=websocket_new(0,limit);if !w {return 0;}let start=net_now();let deadline=start+timeout;
    let scratch=alloc(32768);if scratch<=0 {websocket_free(w);return 0;}let key=scratch+32000;let size=-1;if websocket_client_key(key) {let authority=scratch+30000;let n=net_length(host);let m=net_length(service);if n<=512 && m<=16 {let at=0;let ipv6=0;let i=0;while i<n {if load8(host+i)==58 {ipv6=1;}i=i+1;}if ipv6 {store8(authority,91);at=1;}net_copy(authority+at,host,n);at=at+n;if ipv6 {store8(authority+at,93);at=at+1;}store8(authority+at,58);net_copy(authority+at+1,service,m);store8(authority+at+1+m,0);size=websocket_client_request(authority,path,key,headers,scratch,16384);}}
    let ok=size>0;if ok {if options {let session=ws_tls_connect(host,service,timeout,options);store64(w+168,session);ok=session!=0;if ok {store64(w+160,load64(session+16));}}else {let fd=tcp_connect(host,service,timeout);store64(w+160,fd);ok=fd>=0;}}
    if ok {ok=net_now()<deadline && ws_stream_write(w,scratch,size,deadline);}let used=0;let end=0;while ok && !end {let n=ws_stream_read(w,scratch+used,16384-used,deadline);if n<=0 {ok=0;}else {used=used+n;end=websocket_client_verify(scratch,used,key);if end<0 || (!end && used==16384) {ok=0;}}}if ok && used>end {ok=websocket_feed(w,scratch+end,used-end)==used-end;}
    syscall(11,scratch,32768,0,0,0,0);if !ok {websocket_free(w);ws_fail(0,"WebSocket connection, TLS verification or upgrade failed",1006);return 0;}return w;
}
// Transfer an existing TCP socket / lib/tls session to the stream adapter.
fn websocket_stream_adopt(w,fd,session) {if !w || fd<0 || load64(w+160)>=0 || (session && load64(session+16)!=fd) {return 0;}store64(w+160,fd);store64(w+168,session);return 1;}
fn websocket_stream_send(w,op,p,n,timeout) {if !w || load64(w+160)<0 || timeout<1 || !websocket_frame(w,op,p,n) {return 0;}if !ws_stream_write(w,websocket_output(w),websocket_output_size(w),net_now()+timeout) {ws_fail(w,"WebSocket write failed or timed out",1006);return 0;}return 1;}
// Returns the next data/control event. Ping is automatically answered, close is echoed.
fn websocket_stream_receive(w,timeout) {if !w || load64(w+160)<0 || timeout<1 {return -1;}let deadline=net_now()+timeout;while 1 {let event=websocket_next(w);if event {if event==9 {if !websocket_stream_send(w,10,websocket_data(w),websocket_size(w),timeout) {return -1;}}if event==8 && !load64(w+120) {if !websocket_stream_send(w,8,websocket_data(w),websocket_size(w),timeout) {return -1;}}return event;}if load64(w+112) {return 0;}let available=load64(w+8)+14-load64(w+24);let n=ws_stream_read(w,load64(w+16)+load64(w+24),available,deadline);if n<=0 {return ws_fail(w,"WebSocket read failed, ended or timed out",1006);}store64(w+24,load64(w+24)+n);}return -1;}
