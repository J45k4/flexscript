// RFC 9113 wire operations. All multibyte fields are in network order.
// The high bit of a received stream identifier is reserved and ignored.
import "../crypto/common.flex";

fn h2c_length(p) {return (load8(p)<<16)|(load8(p+1)<<8)|load8(p+2);}
fn h2c_id(p) {return cr_load32be(p)&0x7fffffff;}
fn h2c_frame(p,n,kind,flags,id) {
    store8(p,n>>16);store8(p+1,n>>8);store8(p+2,n);
    store8(p+3,kind);store8(p+4,flags);cr_store32be(p+5,id);
    return p+9;
}
fn h2c_option(p,key,value) {
    store8(p,key>>8);store8(p+1,key);cr_store32be(p+2,value);
    return p+6;
}
fn h2c_preface(p) {
    let magic="PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";
    let first=load64(magic);let second=load64(magic+8);let third=load64(magic+16);
    store64(p,first);store64(p+8,second);store64(p+16,third);
    let b=h2c_frame(p+24,36,4,0,0);
    h2c_option(b,1,4096);       // HPACK decoder table
    h2c_option(b+6,2,0);        // no push
    h2c_option(b+12,3,0);       // no server-initiated streams
    h2c_option(b+18,4,65535);
    h2c_option(b+24,5,16384);
    h2c_option(b+30,6,65536);
    return 69;
}
fn h2c_ping_frame(out,flags,opaque) {
    let p=h2c_frame(out,8,6,flags,0);
    store64(p,opaque);
    return 17;
}
fn h2c_word_frame(out,kind,id,value) {
    let p=h2c_frame(out,4,kind,0,id);
    cr_store32be(p,value);
    return 13;
}
fn h2c_goaway_frame(out,code) {
    let p=h2c_frame(out,8,7,0,0);
    // No push means the highest processed server stream is always zero.
    cr_store32be(p,0);cr_store32be(p+4,code);
    return 17;
}

// Inspect the nine-byte header before accepting any payload. Positive
// codes are connection errors, a negative code is a stream error (PRIORITY).
// Unknown frame types and unused flag bits are permitted outside a block.
fn h2c_sequence(started,continuing,kind,flags,id) {
    if !started {return kind==4 && !(flags&1) && !id;}
    if continuing {return kind==9 && id==continuing;}
    return kind!=9;
}
fn h2c_shape(n,kind,flags,id) {
    if n<0 || n>16384 {return 6;}
    if kind==5 {return 1;}
    if kind==4 || kind==6 || kind==7 {
        if id {return 1;}
        if kind==4 && (n%6 || ((flags&1) && n)) {return 6;}
        if kind==6 && n!=8 {return 6;}
        if kind==7 && n<8 {return 6;}
    }
    if (kind<=3 || kind==9) && !id {return 1;}
    if kind==2 && n!=5 {return -6;}
    if (kind==3 || kind==8) && n!=4 {return 6;}
    if n<h2c_prefix(kind,flags) {return 6;}
    return 0;
}
// Only DATA and the first HEADERS frame have a Pad Length octet.
// A PRIORITY prefix, if present, follows that octet.
fn h2c_prefix(kind,flags) {
    if kind==0 || kind==1 {return ((flags>>3)&1)+5*(kind==1 && (flags&32));}
    return 0;
}
fn h2c_fragment(n,prefix,padding) {
    if n<0 || n>16384 || prefix<0 || prefix>n || padding<0 || padding>n-prefix {return -1;}
    return n-prefix-padding;
}
fn h2c_block_fits(used,n,frames) {
    return used>=0 && used<=262144 && n>=0 && n<=262144-used && frames>=0 && frames<256;
}
fn h2c_take(used,total,left) {
    if used<0 || used>=total || total>16393 || left<=0 {return 0;}
    if left>total-used {return total-used;}
    return left;
}

// SETTINGS_ENABLE_PUSH=0 from a server is permitted by RFC 9113 6.5.2.
// Our encoder uses no dynamic entries, including when the peer shrinks
// its table. SETTINGS_HEADER_TABLE_SIZE therefore needs no allocation.
fn h2c_setting_error(key,value) {
    if key==2 && value!=0 {return 1;}
    if key==4 && value>0x7fffffff {return 3;}
    if key==5 && (value<16384 || value>0xffffff) {return 1;}
    return 0;
}
fn h2c_last_ok(previous,last) {
    return last>=0 && last<=previous && (!last || (last&1));
}

// A SETTINGS reduction can make a stream window negative. The lowest
// possible live value is -2^31+1. Use -2^31 only as an error sentinel.
fn h2c_resize(window,before,after) {
    if window< -2147483647 || window>2147483647 || before<0 || before>2147483647
        || after<0 || after>2147483647 {return -2147483648;}
    let next=window+after-before;
    if next< -2147483647 || next>2147483647 {return -2147483648;}
    return next;
}
fn h2c_credit(window,inc) {
    if inc<=0 || inc>2147483647 || window< -2147483647 || window>2147483647-inc {
        return -2147483648;
    }
    return window+inc;
}
fn h2c_part(left,max) {
    if left<=0 || max<16384 || max>0xffffff {return 0;}
    if left>65536 && max>=65536 {return 65536;}
    if left>max {return max;}
    return left;
}
fn h2c_header_frame(out,id,first,body,left,max) {
    let n=h2c_part(left,max);let kind=9;let flags=0;
    if first {
        kind=1;
        if !body {flags=1;}
    }
    if n==left {flags=flags|4;}
    h2c_frame(out,n,kind,flags,id);
    return n;
}
// This checked summary is used twice by the send-step proof, once per
// window. A negative window never authorizes a nonempty frame.
ensures result>=0 && (result>0)==(n>0 && window>0);
ensures !result || (result<=n && result<=window && (result==n || result==window));
fn h2c_limit(n,window) {
    if window<=0 || n<=0 {return 0;}
    if window<n {return window;}
    return n;
}
fn h2c_send_size(left,max,connection,stream) {
    return h2c_limit(h2c_limit(h2c_part(left,max),connection),stream);
}
// Debit the entire DATA payload, including any padding. A stream error
// never refunds connection credit. A null stream means discard in flight.
fn h2c_charge(h,s,n) {
    let room=load64(h+120);
    if n<0 || n>room {return 3;}
    store64(h+120,room-n);
    if s {
        let window=load64(s+64);
        if n>window {return -3;}
        store64(s+64,window-n);
    }
    return 0;
}
fn h2c_refill(out,slot,id) {
    let left=load64(slot);
    if left<0 || left>32767 {return 0;}
    store64(slot,65535);
    return h2c_word_frame(out,8,id,65535-left);
}

// One contiguous output offer, with no compaction on partial writes.
// A locked offer owns window credit or opens a stream. The receive path
// cannot observe these changes until the whole offer has been consumed.
// Inspect the currently buffered suffix without scheduling another frame.
fn h2_pending_size(h) {
    if !h {return 0;}
    return load64(h+184)-load64(h+176);
}
fn h2_drain(h,n) {
    if !h || n<0 {return 0;}
    let start=load64(h+176);let end=load64(h+184);
    if n>end-start {return 0;}
    if n==end-start {
        store64(h+176,0);store64(h+184,0);store64(h+200,0);
    }else {store64(h+176,start+n);}
    return 1;
}
