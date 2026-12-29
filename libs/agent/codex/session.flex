// One caller-owned native session. Nothing in this allocation is serialized
// into the agent checkpoint. Only the account fingerprint enters the scope.
import "../../http/upgrade.flex";
import "../../websocket/handshake.flex";

// 0 mode (1 HTTP, 2 WebSocket, 3 auto), 8 timeout, 16 HTTPS URL, 24
// reserved, 32 phase (0 idle, 1 TLS, 2 upgrade write, 3 upgrade read,
// 4 create, 5 frames, 6 pong, 7 POST, 8 upgrade metadata), 40 deadline, 48 error category,
// 56 diagnostic, 64 status, 72 possibly dispatched, 80 actual transport,
// 88 HTTP for this run, 96 HTTP/TLS request, 104 codec, 112 idle since,
// 120 write offset, 128 upgrade size, 136 owned body, 144 body size,
// 152 WS bytes, 160 SSE data size, 168 scan cursor, 176 line start,
// 184 data line count, 192 CR, 200 event ready, 208 delta kind, 216
// last accepted sequence, 224 operation, 232 content type, 240 HTTP EOF.
// Inline strings: run, response id, account scope, key, headers, TLS I/O,
// scope, model, previous response id and one event/delta. No arena pointers.
fn cx_size() {return 2138112;}
fn cx_run(c) {return c+256;}
fn cx_id(c) {return c+520;}
fn cx_prefix(c) {return c+800;}
fn cx_key(c) {return c+896;}
fn cx_http_headers(c) {return c+1024;}
fn cx_ws_headers(c) {return c+9216;}
fn cx_io(c) {return c+17408;}
fn cx_scope(c) {return c+33792;}
fn cx_model(c) {return c+37896;}
fn cx_previous(c) {return c+38160;}
fn cx_event(c) {return c+38912;}
fn cx_zero(p,n) {
    let i=0;while i<n {store8(p+i,0);i=i+1;}return 0;
}
fn cx_drop_body(c) {
    if load64(c+136) {
        syscall(11,load64(c+136),load64(c+144)+1,0,0,0,0);
        store64(c+136,0);store64(c+144,0);
    }
    return 0;
}
fn cx_disconnect(c) {
    let r=load64(c+96);let w=load64(c+104);
    if r && w && !load64(c+32) && websocket_frame(w,8,0,0) {
        http_upgrade_io(r,1,websocket_output(w),websocket_output_size(w));
    }
    http_client_free(r);websocket_free(w);
    store64(c+96,0);store64(c+104,0);store64(c+112,0);
    store8(cx_previous(c),0);cx_zero(cx_io(c),16384);return 0;
}
fn codex_free(c) {
    if c {
        cx_disconnect(c);cx_drop_body(c);cx_zero(cx_http_headers(c),16384);
        syscall(11,c,cx_size(),0,0,0,0);
    }
    return 0;
}
fn codex_busy(c) {return c && load64(c+32)!=0;}
fn codex_status(c) {if !c {return 0;}return load64(c+64);}
fn codex_dispatched(c) {return c && load64(c+72)!=0;}
fn codex_problem(c) {if !c {return "auth";}return load64(c+48);}
fn codex_error(c) {if !c {return "Invalid Codex credentials or configuration.";}return load64(c+56);}
fn codex_transport(c) {
    if !c || !load64(c+80) {return "";}
    if load64(c+80)==1 {return "http";}return "websocket";
}
fn codex_timeout(c,ms) {
    if !c || codex_busy(c) || ms<1 || ms>3600000 {return 0;}
    store64(c+8,ms);return 1;
}
fn cx_fail(c,kind,message) {
    cx_disconnect(c);cx_drop_body(c);store64(c+32,0);store64(c+200,0);store64(c+208,0);
    store64(c+48,kind);store64(c+56,message);return -1;
}
fn cx_invalid(c) {return cx_fail(c,"protocol","Invalid Codex response stream.");}
fn cx_transport_error(c) {return cx_fail(c,"transport","Codex connection or verified TLS exchange failed.");}
fn cx_status_error(c,status) {
    store64(c+64,status);
    if status==401 {return cx_fail(c,"auth","Codex rejected the ChatGPT login.");}
    if status==403 {return cx_fail(c,"forbidden","Codex access denied.");}
    if status==429 {return cx_fail(c,"rate_limit","Codex usage limit reached.");}
    return cx_fail(c,"provider","Codex rejected the request.");
}
fn codex_cancel(c) {
    if !codex_busy(c) {return 0;}
    cx_fail(c,"cancelled","Codex request cancelled.");return 1;
}
fn cx_header_value(s,limit) {
    if !s || !load8(s) {return 0;}
    let i=0;while load8(s+i) {
        if i>=limit || load8(s+i)<33 || load8(s+i)>126 {return 0;}i=i+1;
    }
    return 1;
}
fn cx_fingerprint(account,out) {
    if !cx_header_value(account,256) || !ws_crypto_init() {return 0;}
    let sha=ffi_symbol(ws_crypto,"SHA256");if !sha {return 0;}
    let hash=alloc(32);if hash<=0 {return 0;}
    let ok=ffi_call(sha,account,net_length(account),hash,0,0,0);
    if ok {
        let digits="0123456789abcdef";net_copy(out,"codex/",6);
        let i=0;while i<32 {
            let b=load8(hash+i);store8(out+6+2*i,load8(digits+(b>>4)));
            store8(out+7+2*i,load8(digits+(b&15)));i=i+1;
        }
        store8(out+70,47);store8(out+71,0);
    }
    syscall(11,hash,32,0,0,0,0);return ok!=0;
}
fn cx_headers(c,token,account) {
    if !cx_header_value(token,7680) {return 0;}
    // Header lengths are bounded by 7680 + 256 + the fixed fields (<256).
    let h=cx_http_headers(c);let w=cx_ws_headers(c);cx_zero(h,16384);
    let at=ws_emit(h,0,"Authorization: Bearer ",22,8192);
    at=ws_emit(h,at,token,net_length(token),8192);
    let name="\r\nChatGPT-Account-ID: ";
    at=ws_emit(h,at,name,net_length(name),8192);
    at=ws_emit(h,at,account,net_length(account),8192);
    let common="\r\noriginator: flexscript\r\nUser-Agent: flexscript/1\r\n";
    at=ws_emit(h,at,common,net_length(common),8192);
    net_copy(w,h,at);
    let post="Content-Type: application/json\r\nAccept: text/event-stream\r\n";
    let upgrade="Accept-Encoding: identity\r\nOpenAI-Beta: responses_websockets=2026-02-06\r\n";
    return ws_emit(h,at,post,net_length(post),8192)>0 && ws_emit(w,at,upgrade,net_length(upgrade),8192)>0;
}
fn codex_client(token,account,mode) {
    if !mode {return 0;}let choice=0;
    if net_equal(mode,"http") {choice=1;}
    if net_equal(mode,"websocket") {choice=2;}
    if net_equal(mode,"auto") {choice=3;}
    if !choice {return 0;}
    let c=alloc(cx_size());if c<=0 {return 0;}
    store64(c,choice);store64(c+8,240000);
    store64(c+16,"https://chatgpt.com/backend-api/codex/responses");
    if !cx_fingerprint(account,cx_prefix(c)) || !cx_headers(c,token,account) {return codex_free(c);}
    return c;
}
// The caller authorizes the account and renews its login. Rotation always
// retires a connection authenticated with the old token.
fn codex_replace_token(c,token,account) {
    if !c || codex_busy(c) || !cx_fingerprint(account,c+928) ||
       !net_equal(c+928,cx_prefix(c)) || !cx_header_value(token,7680) {return 0;}
    cx_disconnect(c);return cx_headers(c,token,account);
}
