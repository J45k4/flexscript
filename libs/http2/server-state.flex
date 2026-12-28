// Per-connection and per-stream storage for the HTTP/2 server.
// Reuse the transport-free HPACK, field, address and RFC 9113 wire helpers.
import "client-fields.flex";

// Connection words by byte offset
//   0 decoder, 8 fatal error, 16 received SETTINGS, 24 SETTINGS acknowledged
//  32 peer GOAWAY, 40 peer last id, 48 highest client id, 56 body limit
//  64 budget, 72 send window, 80 peer initial window, 88 reserved bytes
//  96 peer frame limit, 104 peer list limit, 112 magic received, 120 receive window
// 128 input used, 136 continuation id, 144 HEADERS flags, 152 block length
// 160 block frames, 168 block error, 176 output start, 184 output end
// 192 send cursor, 200 locked output, 208 release after drain, 216 sent GOAWAY
// 224 active streams, 232 local reset cursor, 240 request cursor
// 256 sixteen stream pointers, 384 sixteen recent locally reset ids
// 512 output (69632), 70144 input (16393), 90112 field block (262144)
// 352256 scratch encoder (131328), separate from unfinished inbound blocks.
fn h2s_storage() {return 483584;}
fn h2s_slot(h,i) {return h+256+8*i;}
fn h2s_out(h) {return h+512+load64(h+184);}
fn h2s_room(h,n) {return n>=0 && n<=69632-load64(h+184);}
fn h2s_queue(h,n) {store64(h+184,load64(h+184)+n);return 1;}
fn h2s_input(h) {return h+70144;}
fn h2s_block(h) {return h+90112;}
fn h2s_encoder(h) {return h+352256;}

// Stream words by byte offset
//   0 id, 8 state (0 receiving, 1 ready, 2 handed out, 3 responding)
//  16 owning slot, 24 HEAD, 32 owned body, 40 body size, 48 sent
//  56 send window, 64 receive window, 72 reserved body capacity
//  80 declared length (-1 absent), 88 header length, 96 response list size
// 104 Expect 100-continue, 128 decimal scratch, 160 address scratch
// 256 canonical request headers, reused for the encoded response (65536).
fn h2s_find(h,id) {
    if !id {return 0;}
    let i=0;
    while i<16 {
        let s=load64(h2s_slot(h,i));
        if s && load64(s)==id {return s;}
        i=i+1;
    }
    return 0;
}
fn h2s_slot_for(h,s) {
    if !s {return 0;}
    let i=0;
    while i<16 {
        let slot=h2s_slot(h,i);
        if load64(slot)==s {return slot;}
        i=i+1;
    }
    return 0;
}
fn h2s_open(h,id) {
    let i=0;
    while i<16 {
        let slot=h2s_slot(h,i);
        if !load64(slot) {
            let s=cr_alloc(65792);
            if !s {return 0;}
            store64(s,id);store64(s+16,slot);store64(s+56,load64(h+80));
            store64(s+64,65535);store64(s+80,-1);
            store64(slot,s);store64(h+224,load64(h+224)+1);
            return s;
        }
        i=i+1;
    }
    return 0;
}

// A response replaces its request. At most fifteen other streams can
// each hold 1 GiB. Bound both addends before comparing to the budget.
fn h2s_total(used,prior,size,budget) {
    if prior<0 || prior>1073741824 || prior>used || used>budget || size<0 || size>1073741824 {return -1;}
    let others=used-prior;
    if others>16106127360 {return -1;}
    let next=others+size;
    if next>budget {return -1;}
    return next;
}
// Keep the previous mapping live until copying succeeds. The source can
// point into the very request being replaced. The extra NUL is never part
// of the payload. Zero capacity needs no separate mapping.
fn h2s_replace(h,s,capacity,source,n) {
    let old=load64(s+72);let p=load64(s+32);
    let next=h2s_total(load64(h+88),old,capacity,load64(h+64));
    if next<0 || n<0 || n>capacity {return 0;}
    let dst=p;
    if capacity!=old {
        dst=0;
        if capacity {
            dst=cr_alloc(capacity+1);
            if !dst {return 0;}
        }
    }
    if n && source!=dst {cr_copy(dst,source,n);}
    if dst {store8(dst+n,0);}
    if old && dst!=p {syscall(11,p,old+1,0,0,0,0);}
    store64(s+32,dst);store64(s+40,n);store64(s+72,capacity);store64(h+88,next);
    return 1;
}
// Grow geometrically, capped by both remaining budget and the stream
// limit. Never allocate on the strength of a declared length alone.
fn h2s_capacity(old,want,limit,available,end) {
    if old<0 || want<=old || want>limit || limit>1073741824 || want>available {return -1;}
    let size=old*2;
    if end || size<want {return want;}
    if size>limit {size=limit;}
    if size>available {size=available;}
    return size;
}
fn h2s_grow(h,s,want,end) {
    let old=load64(s+72);
    if want<=old {return 1;}
    let limit=load64(h+56);let expected=load64(s+80);
    if expected>=0 && expected<limit {limit=expected;}
    let available=load64(h+64)-(load64(h+88)-old);
    let size=h2s_capacity(old,want,limit,available,end);
    if size<0 {return 0;}
    return h2s_replace(h,s,size,load64(s+32),load64(s+40));
}
fn h2s_drop(h,s) {
    if s {
        let size=load64(s+72);
        if size {syscall(11,load64(s+32),size+1,0,0,0,0);}
        store64(h+88,load64(h+88)-size);store64(h+224,load64(h+224)-1);
        store64(load64(s+16),0);
        syscall(11,s,65792,0,0,0,0);
    }
    return 0;
}

fn h2s_preface(out) {
    let p=h2c_frame(out,30,4,0,0);
    h2c_option(p,1,4096);h2c_option(p+6,3,16);h2c_option(p+12,4,65535);
    h2c_option(p+18,5,16384);h2c_option(p+24,6,16384);
    return 39;
}
fn h2_server_new(max_body,budget) {
    if max_body<0 || max_body>1073741824 || budget<0 {return 0;}
    let h=cr_alloc(h2s_storage());
    if !h {return 0;}
    let decoder=hpack_new(4096);
    if !decoder {syscall(11,h,h2s_storage(),0,0,0,0);return 0;}
    store64(h,decoder);store64(h+40,0x7fffffff);
    store64(h+56,max_body);store64(h+64,budget);
    store64(h+72,65535);store64(h+80,65535);store64(h+96,16384);
    store64(h+104,0xffffffff);store64(h+120,65535);
    h2s_queue(h,h2s_preface(h+512));
    return h;
}
fn h2_server_free(h) {
    if !h {return 0;}
    let i=0;
    while i<16 {h2s_drop(h,load64(h2s_slot(h,i)));i=i+1;}
    hpack_free(load64(h));
    syscall(11,h,h2s_storage(),0,0,0,0);
    return 0;
}
fn h2_server_failed(h) {return !h || load64(h+8)!=0;}
fn h2_server_error(h) {if !h {return 2;}return load64(h+8);}
fn h2_server_reserved(h) {if !h {return 0;}return load64(h+88);}
// A transport sharing a budget can grant a new ceiling before feeding
// input or accepting a response. Existing reservations cannot be revoked.
fn h2_server_budget(h,limit) {
    if h2_server_failed(h) || load64(h+216) || limit<load64(h+88) {return 0;}
    store64(h+64,limit);
    return 1;
}
fn h2_server_done(h) {
    return !h || (!load64(h+184) && (load64(h+8) || (load64(h+216) && !load64(h+224))));
}
fn h2_server_next(h) {
    if h2_server_failed(h) {return 0;}
    let i=0;
    while i<16 {
        let index=(load64(h+240)+i)&15;
        let s=load64(h2s_slot(h,index));
        if s && load64(s+8)==1 {
            store64(s+8,2);store64(h+240,(index+1)&15);
            return s;
        }
        i=i+1;
    }
    return 0;
}
fn h2_server_id(s) {if !s {return 0;}return load64(s);}
fn h2_server_headers(s) {if !s {return 0;}return s+256;}
fn h2_server_headers_size(s) {if !s {return 0;}return load64(s+88);}
fn h2_server_body(s) {if !s {return 0;}if !load64(s+32) {return "";}return load64(s+32);}
fn h2_server_size(s) {if !s {return 0;}return load64(s+40);}

fn h2s_goaway(h,code) {
    let p=h2c_frame(h2s_out(h),8,7,0,0);
    cr_store32be(p,load64(h+48));cr_store32be(p+4,code);
    store64(h+216,1);
    return h2s_queue(h,17);
}
fn h2s_fail(h,code) {
    if !load64(h+8) {
        store64(h+8,code);
        h2s_goaway(h,code);
    }
    return 0;
}
// Track recently refused/reset ids separately from completed streams.
// In-flight fragments still affect connection flow control and HPACK.
fn h2s_discard(h,id) {
    let i=0;
    while i<16 {
        if load64(h+384+i*8)==id {return 1;}
        i=i+1;
    }
    return 0;
}
fn h2s_reset(h,s,id,code) {
    let next=load64(h+232);
    store64(h+384+next*8,id);store64(h+232,(next+1)&15);
    h2s_drop(h,s);
    return h2s_queue(h,h2c_word_frame(h2s_out(h),3,id,code));
}
