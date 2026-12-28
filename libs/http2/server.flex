// Incremental HTTP/2 server for an authenticated HTTPS transport after
// ALPN selected "h2". No socket, timer, request arena or application I/O.
// One owner per connection. See server.md for buffer lifetimes and limits.
import "server-response.flex";

fn h2s_setting_error(key,value) {
    // Clients can send either value of SETTINGS_ENABLE_PUSH. This
    // implementation never initiates a stream, even when push is enabled.
    if key==2 && value==1 {return 0;}
    return h2c_setting_error(key,value);
}
fn h2s_initial_window(h,value) {
    let before=load64(h+80);let i=0;
    while i<16 {
        let s=load64(h2s_slot(h,i));
        if s {
            let next=h2c_resize(load64(s+56),before,value);
            if next== -2147483648 {return h2s_fail(h,3);}
            store64(s+56,next);
        }
        i=i+1;
    }
    store64(h+80,value);
    return 1;
}
fn h2s_apply_settings(h,p,n) {
    let i=0;
    while i<n {
        let key=(load8(p+i)<<8)|load8(p+i+1);let value=cr_load32be(p+i+2);
        let code=h2s_setting_error(key,value);
        if code {return h2s_fail(h,code);}
        if key==4 && !h2s_initial_window(h,value) {return 0;}
        if key==5 {store64(h+96,value);}
        if key==6 {store64(h+104,value);}
        i=i+6;
    }
    return 1;
}
fn h2s_settings(h,p,n,flags) {
    if flags&1 {
        if load64(h+24) {return h2s_fail(h,1);}
        store64(h+24,1);
        return 1;
    }
    if n && !h2s_apply_settings(h,p,n) {return 0;}
    store64(h+16,1);
    h2c_frame(h2s_out(h),0,4,1,0);
    return h2s_queue(h,9);
}
fn h2s_window(h,s,id,inc) {
    if id && !s {return 1;}
    let slot=h+72;
    if id {slot=s+56;}
    let next=h2c_credit(load64(slot),inc);
    if next== -2147483648 {
        let code=3;
        if !inc {code=1;}
        if !id {return h2s_fail(h,code);}
        return h2s_reset(h,s,id,code);
    }
    store64(slot,next);
    return 1;
}
fn h2s_ping(h,p,flags) {
    if flags&1 {return 1;}
    return h2s_queue(h,h2c_ping_frame(h2s_out(h),1,load64(p)));
}
fn h2s_peer_shutdown(h,last) {
    // Last-Stream-ID in a client's GOAWAY concerns server-initiated
    // streams. It does not cancel pending requests on odd stream ids.
    if last>load64(h+40) || ((last&1) && last!=0x7fffffff) {return h2s_fail(h,1);}
    store64(h+32,1);store64(h+40,last);
    return 1;
}

fn h2s_data(h,s,id,p,n,flags) {
    let prefix=h2c_prefix(0,flags);let padding=0;
    if prefix {padding=load8(p);}
    let bytes=h2c_fragment(n,prefix,padding);
    if bytes<0 {return h2s_fail(h,1);}
    // Discarding data still spends connection-level credit, padding too.
    if !s || load64(s+8) {
        if h2c_charge(h,0,n) {return h2s_fail(h,3);}
        if s {return h2s_reset(h,s,id,5);}
        if h2s_discard(h,id) {return 1;}
        return h2s_fail(h,5);
    }
    let credit=h2c_charge(h,s,n);
    if credit>0 {return h2s_fail(h,credit);}
    if credit<0 {return h2s_reset(h,s,id,-credit);}
    let used=load64(s+40);let end=flags&1;
    let code=h2s_body_error(load64(s+80),used,bytes,load64(h+56),end);
    if code {return h2s_reset(h,s,id,code);}
    if bytes {
        if !h2s_grow(h,s,used+bytes,end) {return h2s_reset(h,s,id,8);}
        let dst=load64(s+32)+used;
        cr_copy(dst,p+prefix,bytes);store8(dst+bytes,0);store64(s+40,used+bytes);
    }
    if end {
        code=h2s_finish(s);
        if code {return h2s_reset(h,s,id,code);}
    }
    return 1;
}
// Process the compression context before refusing a stream. A later
// request can reference a dynamic entry added even by a refused block.
fn h2s_complete_block(h,id) {
    let d=load64(h);let end=load64(h+144)&1;
    if !hpack_decode(d,h2s_block(h),load64(h+152)) {return h2s_fail(h,9);}
    let s=h2s_find(h,id);let trailers=s!=0;
    if !s {
        if id<=load64(h+48) {
            if h2s_discard(h,id) {return 1;}
            return h2s_fail(h,1);
        }
        store64(h+48,id);
        if load64(h+32) || load64(h+224)>=16 {return h2s_reset(h,0,id,7);}
        s=h2s_open(h,id);
        if !s {return h2s_reset(h,0,id,7);}
    }else if load64(s+8) {return h2s_reset(h,s,id,5);}
    let code=load64(h+168);
    if !code && load64(d+56)>16384 {code=11;}
    if !code {
        if trailers {
            if !end {code=1;}else {code=h2s_trailers(d);}
        }else {code=h2s_initial(s,d);}
    }
    if !code {
        code=h2s_body_error(load64(s+80),load64(s+40),0,load64(h+56),end);
        if !code && load64(s+80)>load64(h+64) {code=8;}
    }
    if !code && end {code=h2s_finish(s);}
    if code {return h2s_reset(h,s,id,code);}
    if !end && load64(s+104) && load64(s+80)!=0 {
        if load64(h+104)<42 {return h2s_reset(h,s,id,7);}
        return h2s_continue(h,id);
    }
    return 1;
}
fn h2s_headers(h,id,p,n,kind,flags) {
    let prefix=h2c_prefix(kind,flags);let padding=0;
    if kind==1 {
        store64(h+136,id);store64(h+144,flags);
        store64(h+152,0);store64(h+160,0);store64(h+168,0);
        if flags&8 {padding=load8(p);}
        if (flags&32) && h2c_id(p+prefix-5)==id {store64(h+168,1);}
    }
    let bytes=h2c_fragment(n,prefix,padding);
    if bytes<0 {return h2s_fail(h,1);}
    let used=load64(h+152);let frames=load64(h+160);
    if !h2c_block_fits(used,bytes,frames) {return h2s_fail(h,11);}
    cr_copy(h2s_block(h)+used,p+prefix,bytes);
    store64(h+152,used+bytes);store64(h+160,frames+1);
    if !(flags&4) {return 1;}
    store64(h+136,0);
    return h2s_complete_block(h,id);
}

// Only HEADERS opens a request. Unknown extensions and well-formed
// PRIORITY on an idle stream cannot advance the highest stream id.
fn h2s_idle(kind,id,last) {
    if kind==1 {return !(id&1);}
    return id && (kind==0 || kind==3 || kind==8) && (!(id&1) || id>last);
}
fn h2s_check_header(h,frame) {
    let kind=load8(frame+3);let flags=load8(frame+4);let id=h2c_id(frame+5);
    if !h2c_sequence(load64(h+16),load64(h+136),kind,flags,id) {return h2s_fail(h,1);}
    let code=h2c_shape(h2c_length(frame),kind,flags,id);
    if code>0 {return h2s_fail(h,code);}
    if h2s_idle(kind,id,load64(h+48)) {return h2s_fail(h,1);}
    return 1;
}
fn h2s_dispatch(h,frame) {
    let n=h2c_length(frame);let kind=load8(frame+3);let flags=load8(frame+4);
    let id=h2c_id(frame+5);let p=frame+9;
    if kind==4 {return h2s_settings(h,p,n,flags);}
    if kind==6 {return h2s_ping(h,p,flags);}
    if kind==7 {return h2s_peer_shutdown(h,h2c_id(p));}
    if kind==1 || kind==9 {return h2s_headers(h,id,p,n,kind,flags);}
    let s=h2s_find(h,id);
    if kind==0 {return h2s_data(h,s,id,p,n,flags);}
    if kind==2 {
        if n!=5 {
            if !s {return h2s_fail(h,6);}
            return h2s_reset(h,s,id,6);
        }
        if s && h2c_id(p)==id {return h2s_reset(h,s,id,1);}
    }
    if kind==3 {h2s_drop(h,s);}
    if kind==8 {return h2s_window(h,s,id,h2c_id(p));}
    return 1;
}
fn h2s_magic(h,p,n) {
    let magic="PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";
    let at=load64(h+112);let i=0;
    while i<n && at<24 {
        if load8(p+i)!=load8(magic+at) {h2s_fail(h,1);return -1;}
        at=at+1;i=i+1;
    }
    store64(h+112,at);
    return i;
}
// Consume only a prefix. Preserve the partial frame and stop before any
// input that might need a control reply without 17 free bytes. A locked
// offer must leave first, in particular before spending new receive credit.
fn h2_server_feed(h,p,n) {
    if h2_server_failed(h) || !cr_span(p,n) || cr_overlap(h,h2s_storage(),p,n) {return -1;}
    if load64(h+200) || load64(h+216) {return 0;}
    let at=h2s_magic(h,p,n);
    if at<0 {return -1;}
    let frame=h2s_input(h);
    while at<n && h2s_room(h,17) {
        let used=load64(h+128);let total=9;
        if used>=9 {total=9+h2c_length(frame);}
        let take=h2c_take(used,total,n-at);
        cr_copy(frame+used,p+at,take);
        at=at+take;used=used+take;store64(h+128,used);
        if used==9 && !h2s_check_header(h,frame) {return -1;}
        if used>=9 && used==9+h2c_length(frame) {
            store64(h+128,0);
            if !h2s_dispatch(h,frame) {return -1;}
        }
    }
    return at;
}
