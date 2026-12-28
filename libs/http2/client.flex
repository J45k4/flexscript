// Incremental HTTP/2 client for HTTPS after ALPN "h2". No network I/O or TLS.
// The transport owns its deadlines and drains the contiguous output
// offer before retrying any unconsumed input. See client.md.
import "client-state.flex";

fn h2c_initial_window(h,value) {
    let before=load64(h+80);let i=0;
    while i<16 {
        let s=load64(h2c_slot(h,i));
        if h2c_live(s) {
            let window=h2c_resize(load64(s+56),before,value);
            if window== -2147483648 {return h2c_fail(h,3);}
            store64(s+56,window);
        }
        i=i+1;
    }
    store64(h+80,value);
    return 1;
}
fn h2c_apply_settings(h,p,n) {
    let i=0;
    while i<n {
        let key=(load8(p+i)<<8)|load8(p+i+1);
        let value=cr_load32be(p+i+2);
        let code=h2c_setting_error(key,value);
        if code {return h2c_fail(h,code);}
        if key==1 {store64(h+112,value);}
        if key==3 {store64(h+88,value);}
        if key==4 && !h2c_initial_window(h,value) {return 0;}
        if key==5 {store64(h+96,value);}
        if key==6 {store64(h+104,value);}
        i=i+6;
    }
    return 1;
}
fn h2c_settings(h,p,n,flags) {
    if flags&1 {
        // The preface contains our only outstanding SETTINGS frame.
        if load64(h+24) {return h2c_fail(h,1);}
        store64(h+24,1);
        return 1;
    }
    if n && !h2c_apply_settings(h,p,n) {return 0;}
    store64(h+16,1);
    h2c_frame(h2c_out(h),0,4,1,0);
    return h2c_queued(h,9);
}
fn h2c_window(h,s,id,inc) {
    if id && !h2c_live(s) {return 1;}
    let slot=h+72;
    if id {slot=s+56;}
    let next=h2c_credit(load64(slot),inc);
    if next== -2147483648 {
        let code=3;
        if !inc {code=1;}
        if !id {return h2c_fail(h,code);}
        return h2c_reset(h,s,id,code);
    }
    store64(slot,next);
    return 1;
}
fn h2c_goaway(h,p) {
    let last=h2c_id(p);
    if !h2c_last_ok(load64(h+40),last) {return h2c_fail(h,1);}
    store64(h+32,1);store64(h+40,last);store64(h+48,cr_load32be(p+4));
    return h2c_refuse_pending(h,last);
}
fn h2c_ping(h,p,flags) {
    let token=load64(p);
    if flags&1 {
        if load64(h+208) && token==load64(h+216) {store64(h+208,0);}
        return 1;
    }
    return h2c_queued(h,h2c_ping_frame(h2c_out(h),1,token));
}

// Frames in flight after our RST_STREAM can still affect HPACK and the
// connection receive window. Released streams have no retained state.
fn h2c_closed(h,s) {
    if !s || load64(s+136) {return 1;}
    // The peer already closed its sending half. Escalate STREAM_CLOSED
    // instead of writing another frame on a closed stream (5.1, 5.4.1).
    if load64(s+8)>0 {h2c_stop(s,5,0);}
    return h2c_fail(h,5);
}
fn h2c_data(h,s,id,p,n,flags) {
    let prefix=h2c_prefix(0,flags);let padding=0;
    if prefix {padding=load8(p);}
    let bytes=h2c_fragment(n,prefix,padding);
    if bytes<0 {return h2c_fail(h,1);}
    if !h2c_live(s) {
        if h2c_charge(h,0,n) {return h2c_fail(h,3);}
        return h2c_closed(h,s);
    }
    let credit=h2c_charge(h,s,n);
    if credit>0 {return h2c_fail(h,credit);}
    if credit<0 {return h2c_reset(h,s,id,-credit);}
    let used=load64(s+128);let end=flags&1;
    let code=h2c_body_error(load64(s+72),load64(s+24),load64(s+80),used,bytes,load64(s+120),end);
    if code {return h2c_reset(h,s,id,code);}
    let dest=h2c_payload(s)+used;
    cr_copy(dest,p+prefix,bytes);store8(dest+bytes,0);store64(s+128,used+bytes);
    if end {return h2c_complete(h,s);}
    return 1;
}
fn h2c_headers(h,s,id,p,n,kind,flags) {
    let prefix=h2c_prefix(kind,flags);let padding=0;
    if kind==1 {
        store64(h+136,id);store64(h+144,flags);
        store64(h+152,0);store64(h+160,0);
        if flags&8 {padding=load8(p);}
    }
    let bytes=h2c_fragment(n,prefix,padding);
    if bytes<0 {return h2c_fail(h,1);}
    let used=load64(h+152);let frames=load64(h+160);
    if !h2c_block_fits(used,bytes,frames) {return h2c_fail(h,11);}
    cr_copy(h2c_block(h)+used,p+prefix,bytes);
    store64(h+152,used+bytes);store64(h+160,frames+1);
    if !(flags&4) {return 1;}
    store64(h+136,0);
    if !hpack_decode(load64(h),h2c_block(h),used+bytes) {return h2c_fail(h,9);}
    if !h2c_live(s) {return h2c_closed(h,s);}
    let end=load64(h+144)&1;
    let code=h2c_response_fields(s,load64(h),end);
    if code {return h2c_reset(h,s,id,code);}
    if end {return h2c_complete(h,s);}
    return 1;
}

// Server push is disabled. Stream-bearing DATA, HEADERS, RST_STREAM
// and WINDOW_UPDATE require an already opened client stream. PRIORITY
// can name an idle stream and does not open it. Unknown extensions are
// ignored except when a CONTINUATION is mandatory.
fn h2c_idle(kind,id,last) {
    return id && (kind==0 || kind==1 || kind==3 || kind==8)
        && (!(id&1) || id>last);
}
fn h2c_check_header(h,frame) {
    let kind=load8(frame+3);let flags=load8(frame+4);let id=h2c_id(frame+5);
    if !h2c_sequence(load64(h+16),load64(h+136),kind,flags,id) {return h2c_fail(h,1);}
    let code=h2c_shape(h2c_length(frame),kind,flags,id);
    if code>0 {return h2c_fail(h,code);}
    if h2c_idle(kind,id,load64(h+64)) {return h2c_fail(h,1);}
    return 1;
}
fn h2c_dispatch(h,frame) {
    let n=h2c_length(frame);let kind=load8(frame+3);let flags=load8(frame+4);
    let id=h2c_id(frame+5);let p=frame+9;
    if kind==4 {return h2c_settings(h,p,n,flags);}
    if kind==6 {return h2c_ping(h,p,flags);}
    if kind==7 {return h2c_goaway(h,p);}
    let s=h2c_find(h,id);
    if kind==0 {return h2c_data(h,s,id,p,n,flags);}
    if kind==1 || kind==9 {return h2c_headers(h,s,id,p,n,kind,flags);}
    // RFC 9113 deprecates the RFC 7540 priority tree. Validate the wire
    // size only, and never send a reset on an idle or closed stream.
    if kind==2 && n!=5 {
        if !h2c_live(s) {return h2c_fail(h,6);}
        return h2c_reset(h,s,id,6);
    }
    if kind==3 && h2c_live(s) {return h2c_stop(s,cr_load32be(p),0);}
    if kind==8 {return h2c_window(h,s,id,h2c_id(p));}
    return 1;
}

// Return the exact consumed prefix, including partial frames. A short
// count leaves the suffix with the transport. At most one control frame
// (17 bytes) can result from any input frame. Credit updates are emitted
// separately by h2c_schedule after all queued controls have drained.
fn h2_feed(h,p,n) {
    if h2_failed(h) || !cr_span(p,n) || cr_overlap(h,352256,p,n) {return -1;}
    if load64(h+200) {return 0;}
    let at=0;let frame=h2c_input(h);
    while at<n && h2c_room(h,17) {
        let used=load64(h+128);let total=9;
        if used>=9 {total=9+h2c_length(frame);}
        let take=h2c_take(used,total,n-at);
        cr_copy(frame+used,p+at,take);
        at=at+take;used=used+take;store64(h+128,used);
        if used==9 && !h2c_check_header(h,frame) {return -1;}
        if used>=9 && used==9+h2c_length(frame) {
            store64(h+128,0);
            if !h2c_dispatch(h,frame) {return -1;}
        }
    }
    return at;
}
