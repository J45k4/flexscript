import "client-fields.flex";

// Connection words by byte offset
//   0 decoder, 8 fatal error, 16 received preface, 24 SETTINGS acknowledged
//  32 GOAWAY received, 40 last accepted id, 48 peer error, 56 next id
//  64 highest opened id, 72 connection send window, 80 initial stream window
//  88 peer concurrency, 96 peer frame limit, 104 peer list limit, 112 table size
// 120 receive window, 128 input used, 136 continuation id, 144 HEADERS flags
// 152 block length, 160 block frames
// 176 output start, 184 output end, 192 scheduling cursor, 200 locked offer
// 208 outstanding ping, 216 opaque bytes, 224 local GOAWAY
// 256 sixteen stream pointers, 512 output (69632), 70144 input (16393)
// 90112 compressed header block (262144).
fn h2c_slot(h,i) {return h+256+8*i;}
fn h2c_out(h) {return h+512+load64(h+184);}
fn h2c_input(h) {return h+70144;}
fn h2c_block(h) {return h+90112;}
fn h2c_room(h,n) {return n>=0 && n<=69632-load64(h+184);}
fn h2c_queued(h,n) {store64(h+184,load64(h+184)+n);return 1;}

// Stream words by byte offset
//   0 id, 8 result (-1/0/1), 16 reset code, 24 HEAD, 32 borrowed request
//  40 request length, 48 sent, 56 send window, 64 receive window
//  72 final status, 80 expected length (-1 absent), 88 unsent block length
//  96 request list charge, 104 final field count, 112 trailer count
// 120 response limit, 128 body used, 136 reset locally, 144 informational
// count, 152 last informational status. Field arenas start at 256 and 65792.
fn h2c_payload(s) {return s+131328;}
fn h2c_find(h,id) {
    if !h || id<=0 || !(id&1) {return 0;}
    let i=0;
    while i<16 {
        let s=load64(h2c_slot(h,i));
        if s && load64(s)==id {return s;}
        i=i+1;
    }
    return 0;
}
fn h2c_live(s) {return s && !load64(s+8) && !load64(s+88);}
fn h2c_drop(slot) {
    let s=load64(slot);
    if s {
        store64(slot,0);
        syscall(11,s,131329+load64(s+120),0,0,0,0);
    }
    return 0;
}
fn h2_new() {
    let h=cr_alloc(352256);
    if !h {return 0;}
    let decoder=hpack_new(4096);
    if !decoder {syscall(11,h,352256,0,0,0,0);return 0;}
    store64(h,decoder);store64(h+40,0x7fffffff);store64(h+56,1);
    store64(h+72,65535);store64(h+80,65535);store64(h+88,0xffffffff);
    store64(h+96,16384);store64(h+104,0xffffffff);store64(h+112,4096);
    store64(h+120,65535);
    h2c_queued(h,h2c_preface(h+512));
    return h;
}
fn h2_free(h) {
    if !h {return 0;}
    let i=0;
    while i<16 {h2c_drop(h2c_slot(h,i));i=i+1;}
    hpack_free(load64(h));
    syscall(11,h,352256,0,0,0,0);
    return 0;
}
fn h2_release(h,id) {
    if !h || id<=0 {return 0;}
    let i=0;
    while i<16 {
        let slot=h2c_slot(h,i);let s=load64(slot);
        if s && load64(s)==id {
            if !load64(s+8) && !load64(h+8) {return 0;}
            h2c_drop(slot);
            return 1;
        }
        i=i+1;
    }
    return 0;
}

fn h2_failed(h) {return !h || load64(h+8)!=0;}
fn h2_error(h) {if !h {return 2;}return load64(h+8);}
fn h2_goaway(h) {return h && load64(h+32)!=0;}
fn h2_last_stream(h) {if !h {return 0;}return load64(h+40);}
fn h2_goaway_error(h) {if !h {return 0;}return load64(h+48);}
fn h2_settings_acked(h) {return h && load64(h+24)!=0;}
fn h2_ping_pending(h) {return h && load64(h+208)!=0;}
fn h2_done(h,id) {
    let s=h2c_find(h,id);
    if !s || (!load64(s+8) && h2_failed(h)) {return -1;}
    return load64(s+8);
}
fn h2c_get(h,id,offset) {
    let s=h2c_find(h,id);
    if !s {return 0;}
    return load64(s+offset);
}
fn h2_stream_error(h,id) {return h2c_get(h,id,16);}
fn h2_status(h,id) {return h2c_get(h,id,72);}
fn h2_size(h,id) {return h2c_get(h,id,128);}
fn h2_data(h,id) {
    let s=h2c_find(h,id);
    if !s {return 0;}
    return h2c_payload(s);
}
fn h2_informational_count(h,id) {return h2c_get(h,id,144);}
fn h2_informational_status(h,id) {return h2c_get(h,id,152);}
fn h2c_field(h,id,i,trailers,value) {
    let s=h2c_find(h,id);
    if !s || i<0 || i>=load64(s+104+8*trailers) {return 0;}
    return load64(h2c_fields(s,trailers)+16*i+8*value);
}
fn h2c_lookup(h,id,name,trailers) {
    let s=h2c_find(h,id);
    if !s || !name {return 0;}
    let p=h2c_fields(s,trailers);let i=0;
    while i<load64(s+104+8*trailers) {
        if h2c_matches(load64(p+16*i),name) {return load64(p+16*i+8);}
        i=i+1;
    }
    return 0;
}
fn h2_header_count(h,id) {return h2c_get(h,id,104);}
fn h2_header_name(h,id,i) {return h2c_field(h,id,i,0,0);}
fn h2_header_value(h,id,i) {return h2c_field(h,id,i,0,1);}
fn h2_header(h,id,name) {return h2c_lookup(h,id,name,0);}
fn h2_trailer_count(h,id) {return h2c_get(h,id,112);}
fn h2_trailer_name(h,id,i) {return h2c_field(h,id,i,1,0);}
fn h2_trailer_value(h,id,i) {return h2c_field(h,id,i,1,1);}
fn h2_trailer(h,id,name) {return h2c_lookup(h,id,name,1);}

// Every incoming frame is processed only with space for its control
// response, including a GOAWAY on failure. No partially emitted frame
// is ever removed, even when a stream gets cancelled mid-write.
fn h2c_fail(h,code) {
    if !load64(h+8) {
        store64(h+8,code);
        h2c_queued(h,h2c_goaway_frame(h2c_out(h),code));
    }
    return 0;
}
fn h2c_stop(s,code,local) {
    store64(s+8,-1);store64(s+16,code);store64(s+136,local);
    return 1;
}
// Neither side can open a fresh request while draining. Retain all
// completed results and let included, already-open streams finish.
fn h2c_refuse(s,last) {
    if !s || load64(s+8) || (!load64(s+88) && load64(s)<=last) {return 0;}
    return h2c_stop(s,7,1);
}
fn h2c_refuse_pending(h,last) {
    let i=0;
    while i<16 {
        h2c_refuse(load64(h2c_slot(h,i)),last);
        i=i+1;
    }
    return 1;
}
fn h2c_reset(h,s,id,code) {
    if s {
        if load64(s+136) {return 1;}
        h2c_stop(s,code,1);
        if load64(s+88) {return 1;}
    }
    return h2c_queued(h,h2c_word_frame(h2c_out(h),3,id,code));
}
fn h2c_complete(h,s) {
    // A server can finish its response before reading the whole upload.
    // Stop producing DATA and close the unused request half explicitly.
    if load64(s+48)<load64(s+40) {
        h2c_queued(h,h2c_word_frame(h2c_out(h),3,load64(s),0));
        store64(s+136,1);
    }
    store64(s+8,1);
    return 1;
}
fn h2_cancel(h,id) {
    let s=h2c_find(h,id);
    if !s || h2_failed(h) || load64(s+8) || !h2c_room(h,13) {return 0;}
    return h2c_reset(h,s,id,8);
}
fn h2_ping(h,opaque) {
    if h2_failed(h) || load64(h+208) || !cr_span(opaque,8) || !h2c_room(h,17) {return 0;}
    let token=load64(opaque);
    store64(h+208,1);store64(h+216,token);
    return h2c_queued(h,h2c_ping_frame(h2c_out(h),0,token));
}
fn h2_shutdown(h) {
    if h2_failed(h) || load64(h+224) || !h2c_room(h,17) {return 0;}
    store64(h+224,1);
    h2c_refuse_pending(h,0x7fffffff);
    return h2c_queued(h,h2c_goaway_frame(h2c_out(h),0));
}

// Allocate an odd id only after the entire request passes validation.
// Completed streams retain their buffers until released. Reusing an
// arena slot never reuses a stream id.
fn h2c_request_ok(id,count,n,limit) {
    return id>0 && id<=0x7fffffff && (id&1) && count>=0 && count<=256
        && n>=0 && n<=67108864 && limit>=0 && limit<=67108864;
}
fn h2_request(h,method,authority,path,headers,count,body,n,limit) {
    if h2_failed(h) || load64(h+32) || load64(h+224) {return 0;}
    let id=load64(h+56);
    if !h2c_request_ok(id,count,n,limit) || !cr_span(headers,count*32) || !cr_span(body,n) {return 0;}
    let slot=0;let active=0;let i=0;
    while i<16 {
        let p=h2c_slot(h,i);let old=load64(p);
        if !old {if !slot {slot=p;}}
        else if !load64(old+8) {active=active+1;}
        i=i+1;
    }
    if !slot || active>=load64(h+88) {return 0;}
    let s=cr_alloc(131329+limit);
    if !s {return 0;}
    store64(s,id);store64(s+32,body);store64(s+40,n);
    store64(s+64,65535);store64(s+80,-1);store64(s+120,limit);
    if !h2c_request_fields(s,method,authority,path,headers,count) || load64(s+96)>load64(h+104) {
        syscall(11,s,131329+limit,0,0,0,0);
        return 0;
    }
    store64(slot,s);store64(h+56,id+2);
    return id;
}

// Serialize a complete field block in a single offer. At most four
// 9-byte headers and 65536 field bytes. No PING or reset may split it.
fn h2c_open(h,s) {
    let at=0;let left=load64(s+88);let id=load64(s);
    while left {
        let out=h2c_out(h);
        let n=h2c_header_frame(out,id,!at,load64(s+40),left,load64(h+96));
        cr_copy(out+9,h2c_fields(s,0)+at,n);
        h2c_queued(h,9+n);at=at+n;left=left-n;
    }
    store64(h+64,id);store64(s+56,load64(h+80));store64(s+88,0);
    return 1;
}
fn h2c_spend(h,s,n) {
    let sent=load64(s+48)+n;
    let end=sent==load64(s+40);
    store64(h+72,load64(h+72)-n);store64(s+56,load64(s+56)-n);
    store64(s+48,sent);
    return end;
}
fn h2c_send(h,s) {
    let sent=load64(s+48);
    let n=h2c_send_size(load64(s+40)-sent,load64(h+96),load64(h+72),load64(s+56));
    if !n {return 0;}
    let end=h2c_spend(h,s,n);
    let p=h2c_frame(h2c_out(h),n,0,end,load64(s));
    cr_copy(p,load64(s+32)+sent,n);
    return h2c_queued(h,n+9);
}
// First replenish receive credit. Open queued streams in ascending id
// order, then rotate between writable streams one DATA frame at a time.
fn h2c_schedule(h) {
    let i=0;let next=0;let active=0;
    h2c_queued(h,h2c_refill(h2c_out(h),h+120,0));
    while i<16 {
        let s=load64(h2c_slot(h,i));
        if h2c_live(s) {
            active=active+1;
            h2c_queued(h,h2c_refill(h2c_out(h),s+64,load64(s)));
        }else if s && !load64(s+8) {
            if load64(s+96)>load64(h+104) {h2c_stop(s,7,1);}
            else if !next || load64(s)<load64(next) {next=s;}
        }
        i=i+1;
    }
    if load64(h+184) {return 1;}
    if next && active<load64(h+88) {return h2c_open(h,next);}
    i=0;
    while i<16 {
        let index=(load64(h+192)+i)&15;
        let s=load64(h2c_slot(h,index));
        if h2c_live(s) && h2c_send(h,s) {store64(h+192,(index+1)&15);return 1;}
        i=i+1;
    }
    return 0;
}
fn h2_output_size(h) {
    if !h {return 0;}
    if !load64(h+184) && !load64(h+8) {
        if h2c_schedule(h) {store64(h+200,1);}
    }
    return load64(h+184)-load64(h+176);
}
fn h2_output(h) {
    if !h2_output_size(h) {return 0;}
    return h+512+load64(h+176);
}
