// Both protocols present the same HTTP request object and a separate
// binary body. Only fully authenticated, exactly framed requests reach
// the application. No application write ever targets a raw socket.
import "../tls/server.flex";
import "../http2/server.flex";
import "../http/request.flex";

// Listener: fd, TLS config, port, body cap, shared budget and usage,
// phase timeout, active count, selected connection, request and I/O cursors,
// clock, address, pollfds at +136, 64 connection pointers at +656.
fn https_server_capacity() {return 64;}
fn nhs_size() {return 1168;}
fn nhs_slot(s,i) {return s+656+8*i;}
fn nhs_events(s,i) {return s+144+8*i;}
fn https_server_port(s) {if s<=0 {return 0;}return load64(s+16);}
fn https_server_active(s) {if s<=0 {return 0;}return load64(s+56);}
fn https_server_reserved(s) {if s<=0 {return 0;}return load64(s+40);}
fn nhs_current(s) {if s<=0 {return 0;}return load64(s+64);}

// Connection, offsets in bytes
//   0 owner, 8 fd, 16 TLS, 24 HTTP/2, 32 deadline, 40 phase
//  48 wire cursor, 56 wire bytes left, 64 request, 72 request arena
//  80 selected HTTP/2 stream, 88 HTTP/1 body, 96 bytes received
// 104 charged payload bytes, 112 header size, 120 declared length
// 128 HTTP/1 response, 136 response size, 144 send cursor, 152 ready
// 160 slot, 168 runnable, 176 address scratch, 192 caller arena snapshot
// 256 wire input (16384), 16640 HTTP/1 headers (8192).
fn nhs_connection_size() {return 24832;}
fn nhs_wire(c) {return c+256;}
fn nhs_headers(c) {return c+16640;}
fn nhs_tls(c) {return load64(c+16);}
fn nhs_h2(c) {return load64(c+24);}
fn nhs_available(used,prior,budget) {
    if prior<0 || prior>used || used>budget {return -1;}
    return budget-(used-prior);
}
fn nhs_room(c) {
    let s=load64(c);
    return nhs_available(load64(s+40),load64(c+104),load64(s+32));
}
fn nhs_charge(c,amount) {
    let s=load64(c);
    // At most 64 connections, each holding at most sixteen 1 GiB
    // payloads. Bound the addends independently of a caller's budget.
    let used=load64(s+40);let prior=load64(c+104);let budget=load64(s+32);
    if prior<0 || prior>used || used>budget || used>1099511627776
        || amount<0 || amount>17179869184 {return 0;}
    let next=used-prior+amount;
    if next>budget || next>1099511627776 {return 0;}
    store64(s+40,next);
    store64(c+104,amount);
    return 1;
}
fn nhs_sync(c) {return nhs_charge(c,h2_server_reserved(nhs_h2(c)));}

// The parser uses the UI scratch arena. Isolate that arena for each live
// request so a different connection, or an application reset, cannot
// invalidate its fields. Only the single owner enters these routines.
fn nhs_isolate(c) {
    store64(c+192,m_blocks);store64(c+200,m_used);store64(c+208,m_capacity);
    return m_fresh();
}
fn nhs_forget_request(c) {
    if load64(c+72) {m_free_state(load64(c+72));}
    if load64(c+88) {syscall(11,load64(c+88),load64(c+120),0,0,0,0);}
    store64(c+64,0);store64(c+72,0);store64(c+80,0);store64(c+88,0);
    store64(c+96,0);store64(c+120,0);store64(c+152,0);
    return 0;
}
fn nhs_host(c,host) {
    let n=h2c_zlen(host,512);
    if !h2c_authority(host,n,c+176) {return 400;}
    let len=0;
    while len<n && load8(host+len)!=58 {len=len+1;}
    // Compare canonical DNS labels. An absolute DNS name with a final dot
    // must not bypass selection of a configured virtual host.
    if len && load8(host+len-1)==46 {len=len-1;}
    let t=nhs_tls(c);
    let name=tls_server_name(t);
    if name {
        if !nts_same_name(name,tls_server_name_size(t),host,len) {return 421;}
    }else if x509_dns(host,len,0) {
        // An IP/no-SNI connection cannot route into another identity.
        let h=load64(t);
        if nts_lookup(nts_config(h),host,len)!=nts_identity(h) {return 421;}
    }
    return 200;
}
fn nhs_parse(c,p,n) {
    nhs_isolate(c);
    let req=http_request_new();store64(c+64,req);
    let code=http_request_parse(req,p,n);
    store64(c+72,m_state());m_restore(c+192);
    if code!=200 {return code;}
    let method=http_request_method(req);
    if m_len(method)>32 || m_eq(method,"CONNECT") || http_request_header(req,"Upgrade") {return 501;}
    let start=m_len(method)+1;
    let end=start;
    while end<n && load8(p+end)!=32 {end=end+1;}
    if !h2s_target(p+start,end-start) {return 400;}
    return nhs_host(c,http_request_header(req,"Host"));
}
fn nhs_reason(code) {
    if code==417 {return "417 Expectation Failed";}
    if code==421 {return "421 Misdirected Request";}
    if code==501 {return "501 Not Implemented";}
    return http_status_text(code);
}

// Validate the entire optional extra field list before constructing the
// response. Framing, connection management and content type are reserved.
fn nhs_extras(p,n) {
    let i=0;let count=0;
    while i<n {
        if count>=253 {return 0;}
        let start=i;
        while i<n && load8(p+i)!=58 {
            if !http_token_byte(load8(p+i)) {return 0;}
            i=i+1;
        }
        if i==n || i==start {return 0;}
        let name=m_slice(p+start,i-start);
        let j=0;
        while j<i-start {store8(name+j,http_ascii_lower(load8(name+j)));j=j+1;}
        if !h2s_extra_name(name) {return 0;}
        i=i+1;
        while i<n && load8(p+i)!=13 {
            if !http_valid_header_byte(load8(p+i)) {return 0;}
            i=i+1;
        }
        if i<n {
            if n-i<2 || load8(p+i+1)!=10 {return 0;}
            i=i+2;
        }
        count=count+1;
    }
    return 1;
}
fn nhs_http1_headers(code,type,n,extra) {
    let tn=0;let en=0;
    if type {tn=h2c_zlen(type,8192);}
    if extra {en=h2c_zlen(extra,65504);}
    if tn<0 || en<0 || !h2c_value(type,tn) || !nhs_extras(extra,en) {return 0;}
    let out=m_buffer();
    m_text(out,"HTTP/1.1 ");m_text(out,nhs_reason(code));
    m_text(out,"\r\nConnection: close\r\n");
    if code!=204 && code!=304 {
        if code==205 {n=0;}
        else if tn {m_text(out,"Content-Type: ");m_append(out,type,tn);m_text(out,"\r\n");}
        m_text(out,"Content-Length: ");m_text(out,m_int(n));m_text(out,"\r\n");
    }
    if en {
        m_append(out,extra,en);
        if load8(extra+en-1)!=10 {m_text(out,"\r\n");}
    }
    m_text(out,"\r\n");
    return out;
}
fn nhs_http1_reply(c,code,type,body,n,extra) {
    let head=load64(c+64) && m_eq(http_request_method(load64(c+64)),"HEAD");
    let size=h2s_payload(code,head,n);
    if size<0 || size>nhs_room(c) || !cr_span(body,size) {return 0;}
    nhs_isolate(c);
    let b=nhs_http1_headers(code,type,n,extra);
    let out=0;let total=0;
    if b {
        let header=load64(b+8);
        total=header+size;
        out=cr_alloc(total);
        if out {
            cr_copy(out,m_data(b),header);
            if size {cr_copy(out+header,body,size);}
        }
    }
    m_reset(0);m_restore(c+192);
    if !out {return 0;}
    if !nhs_charge(c,size) {return cr_free(out,total);}
    store64(c+128,out);store64(c+136,total);store64(c+40,3);
    return 1;
}
fn nhs_reply(c,code,type,body,n,extra) {
    let h=nhs_h2(c);
    if h {
        if !h2_server_budget(h,nhs_room(c))
            || !h2_server_respond(h,load64(c+80),code,type,body,n,extra) {return 0;}
        nhs_sync(c);
    }else if !nhs_http1_reply(c,code,type,body,n,extra) {return 0;}
    nhs_forget_request(c);
    store64(c+168,1);
    return 1;
}
fn nhs_reject(c,code) {
    // Error responses also fit when every payload byte is reserved.
    return nhs_reply(c,code,0,0,0,0);
}

// A complete header may straddle any TCP and TLS record boundaries.
fn nhs_header_byte(p,n,byte) {
    if n<0 || n>=8192 {return -1;}
    store8(p+n,byte);
    if n>=3 && cr_load32be(p+n-3)==0x0d0a0d0a {return n+1;}
    if n==8191 {return -1;}
    return 0;
}
fn nhs_prepare(c,remaining) {
    let code=nhs_parse(c,nhs_headers(c),load64(c+112));
    if code!=200 {return code;}
    let req=load64(c+64);
    let length=http_request_length(req);
    let status=http_body_status(load64(c+112),length,load64(c+112)+remaining,load64(load64(c)+24));
    if status && status!=200 {return status;}
    let expect=http_request_header(req,"Expect");
    if expect && (http_request_repeated(req,"Expect") || !http_header_is(expect,"100-continue")) {return 417;}
    if length {
        if length>nhs_room(c) {return 503;}
        let bytes=cr_alloc(length);
        if !bytes {return 503;}
        store64(c+88,bytes);store64(c+120,length);nhs_charge(c,length);
    }
    if expect && !status && !tls_server_write(nhs_tls(c),"HTTP/1.1 100 Continue\r\n\r\n",25) {return -1;}
    return 200;
}
fn nhs_body_next(have,size,n) {
    if have<0 || have>size || size>1073741824 || n<0 || n>16384 {return -1;}
    let next=have+n;
    if next>size {return -1;}
    return next;
}
fn nhs_http1_input(c,p,n) {
    let at=0;
    if !load64(c+64) {
        let size=load64(c+112);
        let end=0;
        while at<n && !end {
            end=nhs_header_byte(nhs_headers(c),size,load8(p+at));
            at=at+1;size=size+1;
        }
        store64(c+112,size);
        if end<0 {return nhs_reject(c,431);}
        if !end {return 1;}
        let code=nhs_prepare(c,n-at);
        if code<0 {return 0;}
        if code!=200 {return nhs_reject(c,code);}
    }
    let have=load64(c+96);let size=load64(c+120);
    let next=nhs_body_next(have,size,n-at);
    if next<0 {return nhs_reject(c,400);}
    if n>at {cr_copy(load64(c+88)+have,p+at,n-at);}
    store64(c+96,next);
    if next==size {store64(c+152,1);}
    return 1;
}
fn nhs_stream(c) {
    let stream=h2_server_next(nhs_h2(c));
    if !stream {return 0;}
    store64(c+80,stream);
    let code=nhs_parse(c,h2_server_headers(stream),h2_server_headers_size(stream));
    if code==200 && http_request_length(load64(c+64))!=h2_server_size(stream) {code=400;}
    if code!=200 {
        if !nhs_reject(c,code) {return -1;}
        return 2;
    }
    store64(c+152,1);
    return 1;
}
