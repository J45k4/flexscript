// One binary RTCDataChannel per peer. The caller chooses how to exchange
// descriptions. No signaling service, browser imports or socket syscalls.
import "../lib/bytes.flex";

global RTC_ORDERED=0;
global RTC_UNORDERED=1;
global RTC_UNRELIABLE=2;

global RTC_INVALID=0;
global RTC_GATHERING=1;
global RTC_WAITING=2;
global RTC_CONNECTING=3;
global RTC_OPEN=4;
global RTC_CLOSED=5;
global RTC_FAILED=6;

global RTC_DESCRIPTION_ERROR=1;
global RTC_CONNECTION_ERROR=2;
global RTC_CHANNEL_ERROR=3;
global RTC_MESSAGE_ERROR=4;
global RTC_OVERFLOW=5;

global RTC_MAX_PEERS=16;
global RTC_MAX_DESCRIPTION=32768;
global RTC_MAX_MESSAGE=16384;
global RTC_TX_LIMIT=8;
global RTC_RX_LIMIT=64;

global rtc__enabled=0;
global rtc__slots=0;
global rtc__serial=0;

fn rtc_available() {return rtc__enabled;}
fn rtc__capacity() {return RTC_MAX_PEERS;}
fn rtc__attach(on) {rtc__enabled=on;return 1;}

// Allocate on first use and reuse the storage after close. The generation
// in each handle keeps late promise callbacks away from a reused slot.
// Header: handle, state, error, mode, operation, SDP length, answerer,
// TX read/write, RX read/write. Then SDP and two rings of (length,bytes).
fn rtc__slot(i) {
    if !rtc__slots || i<0 || i>=RTC_MAX_PEERS {return 0;}
    return load64(rtc__slots+i*8);
}
fn rtc__peer(id) {
    if id<=0 {return 0;}
    let p=rtc__slot(id%RTC_MAX_PEERS);
    if !p || load64(p)!=id {return 0;}
    return p;
}
fn rtc__active(i) {
    let p=rtc__slot(i);
    if !p || load64(p+8)>=RTC_CLOSED {return 0;}
    return load64(p);
}
fn rtc_state(id) {
    let p=rtc__peer(id);if !p {return RTC_INVALID;}
    return load64(p+8);
}
fn rtc_error(id) {
    let p=rtc__peer(id);if !p {return 0;}
    return load64(p+16);
}
fn rtc_close(id) {
    let p=rtc__peer(id);if !p {return 0;}
    store64(p,0);return 1;
}
fn rtc__end(id,reason) {
    let p=rtc__peer(id);if !p || load64(p+8)>=RTC_CLOSED {return 0;}
    let state=RTC_CLOSED;if reason {state=RTC_FAILED;}
    store64(p+8,state);store64(p+16,reason);return 1;
}
fn rtc__new(mode,answerer) {
    if !rtc_available() || mode<RTC_ORDERED || mode>RTC_UNRELIABLE {return 0;}
    if !rtc__slots {
        let table=alloc(RTC_MAX_PEERS*8);if table<=0 {return 0;}
        rtc__slots=bytes_fill(table,0,RTC_MAX_PEERS*8);
    }
    let i=0;
    while i<RTC_MAX_PEERS {
        let p=rtc__slot(i);
        if !p {
            p=alloc(96+RTC_MAX_DESCRIPTION+(RTC_TX_LIMIT+RTC_RX_LIMIT)*(8+RTC_MAX_MESSAGE));
            if p<=0 {return 0;}
            store64(rtc__slots+i*8,p);store64(p,0);
        }
        if !load64(p) {
            rtc__serial=rtc__serial+1;
            let id=rtc__serial*RTC_MAX_PEERS+i;
            bytes_fill(p,0,88);store64(p,id);store64(p+8,RTC_GATHERING);
            store64(p+24,mode);store64(p+32,1+answerer);store64(p+48,answerer);
            return id;
        }
        i=i+1;
    }
    return 0;
}

// Accept one data section only. The WebRTC implementation validates the
// rest of the SDP, including the DTLS fingerprint and ICE credentials.
fn rtc__data_only(sdp,n) {
    if sdp<=0 || n<18 || n>RTC_MAX_DESCRIPTION {return 0;}
    if load8(sdp)!=118 || load8(sdp+1)!=61 || load8(sdp+2)!=48 {return 0;}
    let i=0;let found=0;
    while i<n {
        let c=load8(sdp+i);if !c {return 0;}
        if c==109 && (!i || load8(sdp+i-1)==10 || load8(sdp+i-1)==13) && i+1<n && load8(sdp+i+1)==61 {
            if found || n-i<14 || bytes_common_prefix(sdp+i,"m=application ",14)!=14 {return 0;}
            found=1;
        }
        i=i+1;
    }
    return found;
}
fn rtc__copy_sdp(p,sdp,n) {
    bytes_copy(p+88,sdp,n);store8(p+88+n,0);store64(p+40,n);return 1;
}
fn rtc_offer(mode) {return rtc__new(mode,0);}
fn rtc_answer(mode,offer,n) {
    if !rtc__data_only(offer,n) {return 0;}
    let id=rtc__new(mode,1);
    if id {rtc__copy_sdp(rtc__peer(id),offer,n);}
    return id;
}
fn rtc_accept(id,answer,n) {
    if rtc_state(id)!=RTC_WAITING || !rtc__data_only(answer,n) {return 0;}
    let p=rtc__peer(id);rtc__copy_sdp(p,answer,n);
    store64(p+8,RTC_CONNECTING);store64(p+32,3);return 1;
}
fn rtc_description(id) {
    let p=rtc__peer(id);if !p {return 0;}
    let state=load64(p+8);
    if state==RTC_WAITING || (state==RTC_CONNECTING && load64(p+48)) {return p+88;}
    return 0;
}
fn rtc_description_size(id) {
    if !rtc_description(id) {return 0;}
    return load64(rtc__peer(id)+40);
}

// Browser adapter ABI. Commands and memory spans are consumed synchronously
// before yielding to the browser. Incoming descriptions are copied once.
fn rtc__take(id) {
    let p=rtc__peer(id);if !p {return 0;}
    let op=load64(p+32);store64(p+32,0);return op;
}
fn rtc__mode(id) {
    let p=rtc__peer(id);if !p {return -1;}
    return load64(p+24);
}
fn rtc__remote(id) {
    let p=rtc__peer(id);if !p {return 0;}
    return p+88;
}
fn rtc__remote_size(id) {
    let p=rtc__peer(id);if !p {return 0;}
    return load64(p+40);
}
fn rtc__local(id,n) {
    if rtc_state(id)!=RTC_GATHERING {return 0;}
    if n<=0 || n>RTC_MAX_DESCRIPTION {rtc__end(id,RTC_DESCRIPTION_ERROR);return 0;}
    let p=rtc__peer(id);store64(p+40,n);store8(p+88+n,0);
    store64(p+8,RTC_WAITING+load64(p+48));return p+88;
}
fn rtc__opened(id) {
    if rtc_state(id)!=RTC_CONNECTING {return 0;}
    store64(rtc__peer(id)+8,RTC_OPEN);return 1;
}

fn rtc__packet(p,index) {return p+96+RTC_MAX_DESCRIPTION+index*(8+RTC_MAX_MESSAGE);}
fn rtc_send(id,data,n) {
    if rtc_state(id)!=RTC_OPEN || data<=0 || n<=0 || n>RTC_MAX_MESSAGE {return 0;}
    let p=rtc__peer(id);let w=load64(p+64);
    if w-load64(p+56)>=RTC_TX_LIMIT {return 0;}
    let msg=rtc__packet(p,w%RTC_TX_LIMIT);
    store64(msg,n);bytes_copy(msg+8,data,n);store64(p+64,w+1);return 1;
}
fn rtc__front(id) {
    let p=rtc__peer(id);if !p || load64(p+56)==load64(p+64) {return 0;}
    return rtc__packet(p,load64(p+56)%RTC_TX_LIMIT)+8;
}
fn rtc__front_size(id) {let msg=rtc__front(id);if !msg {return 0;}return load64(msg-8);}
fn rtc__sent(id) {
    if !rtc__front(id) {return 0;}
    let p=rtc__peer(id);store64(p+56,load64(p+56)+1);return 1;
}
fn rtc__incoming(id,n) {
    if rtc_state(id)!=RTC_OPEN {return 0;}
    if n<=0 || n>RTC_MAX_MESSAGE {rtc__end(id,RTC_MESSAGE_ERROR);return 0;}
    let p=rtc__peer(id);let w=load64(p+80);
    if w-load64(p+72)>=RTC_RX_LIMIT {rtc__end(id,RTC_OVERFLOW);return 0;}
    let msg=rtc__packet(p,RTC_TX_LIMIT+w%RTC_RX_LIMIT);
    store64(msg,n);store64(p+80,w+1);return msg+8;
}
fn rtc_peek(id) {
    let p=rtc__peer(id);if !p || load64(p+72)==load64(p+80) {return 0;}
    return load64(rtc__packet(p,RTC_TX_LIMIT+load64(p+72)%RTC_RX_LIMIT));
}
// Negative required size means the message is still waiting in the ring.
fn rtc_receive(id,out,capacity) {
    let n=rtc_peek(id);if !n {return 0;}
    if out<=0 || capacity<n {return -n;}
    let p=rtc__peer(id);let r=load64(p+72);
    bytes_copy(out,rtc__packet(p,RTC_TX_LIMIT+r%RTC_RX_LIMIT)+8,n);
    store64(p+72,r+1);return n;
}
