// Exercise the device boundary without networking. Run natively or in Wasm.
import "webrtc";
import "../../scripts/lib/host.flex";

fn main() {
    h_assert(!rtc_available() && !rtc_offer(RTC_ORDERED),"no device");
    rtc__attach(1);
    let s="v=0\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\n";
    let n=h_len(s);
    let bad=h_cat(s,"m=audio 9 UDP/TLS/RTP/SAVPF 0\r\n");
    h_assert(!rtc_answer(0,bad,h_len(bad)) && !rtc_answer(0,h_cat(s,s),n*2),"data section only");
    h_assert(!rtc_answer(0,s,n+1) && !rtc_answer(0,s,RTC_MAX_DESCRIPTION+1),"reject invalid sizes or NUL");
    h_assert(!rtc_offer(-1) && !rtc_offer(3),"mode");
    let id=rtc_offer(RTC_ORDERED);
    h_assert(rtc_state(id)==RTC_GATHERING && !rtc_description(id) && !rtc__opened(id),"pending");
    h_assert(!rtc_send(id,s,n) && !rtc_accept(id,s,n) && rtc__take(id)==1 && !rtc__take(id),"command once");
    bytes_copy(rtc__local(id,n),s,n);
    h_assert(rtc_state(id)==RTC_WAITING && h_equal(rtc_description(id),s) && rtc_description_size(id)==n,"offer");
    h_assert(!rtc_accept(id,bad,h_len(bad)) && rtc_accept(id,s,n) && !rtc_accept(id,s,n),"accept once");
    h_assert(!rtc_description(id) && rtc__take(id)==3 && rtc__opened(id),"connected");
    let data=h_take(RTC_MAX_MESSAGE);let out=h_take(RTC_MAX_MESSAGE);
    h_assert(!rtc_send(id,data,0) && !rtc_send(id,data,RTC_MAX_MESSAGE+1),"send bounds");
    let i=0;
    while i<RTC_TX_LIMIT*3 {
        store64(data,i+100);store8(data+RTC_MAX_MESSAGE-1,i);
        h_assert(rtc_send(id,data,RTC_MAX_MESSAGE),"send");
        store8(data,0);
        h_assert(rtc__front_size(id)==RTC_MAX_MESSAGE && load64(rtc__front(id))==i+100,"TX owns copy");
        bytes_copy(rtc__incoming(id,RTC_MAX_MESSAGE),rtc__front(id),RTC_MAX_MESSAGE);
        h_assert(rtc__sent(id) && !rtc__front(id),"drain TX");
        h_assert(rtc_receive(id,out,4)== -RTC_MAX_MESSAGE && rtc_peek(id)==RTC_MAX_MESSAGE,"short buffer");
        h_assert(rtc_receive(id,out,RTC_MAX_MESSAGE)==RTC_MAX_MESSAGE && !rtc_peek(id),"receive");
        h_assert(load64(out)==i+100 && load8(out+RTC_MAX_MESSAGE-1)==i,"binary payload");
        i=i+1;
    }
    i=0;while i<RTC_TX_LIMIT {h_assert(rtc_send(id,s,n),"fill TX");i=i+1;}
    h_assert(!rtc_send(id,s,n) && rtc_state(id)==RTC_OPEN,"TX backpressure");
    i=0;while i<RTC_RX_LIMIT {store8(rtc__incoming(id,1),i);i=i+1;}
    h_assert(!rtc__incoming(id,1) && rtc_error(id)==RTC_OVERFLOW,"bounded RX");
    h_assert(rtc_close(id) && !rtc_close(id) && rtc_state(id)==RTC_INVALID,"release");
    let guest=rtc_answer(RTC_ORDERED,s,n);
    h_assert(guest && guest!=id && !rtc__end(id,1) && !rtc__local(id,9) && !rtc__incoming(id,9),"late callbacks");
    h_assert(!rtc__remote(id) && !rtc__remote_size(id) && rtc__mode(id)== -1,"stale spans");
    h_assert(!rtc_peek(guest) && !rtc__front(guest) && rtc__take(guest)==2 && !rtc_description(guest),"fresh queues");
    bytes_copy(rtc__local(guest,n),s,n);
    h_assert(h_equal(rtc_description(guest),s) && rtc__opened(guest) && !rtc_description(guest),"answer");
    h_assert(!rtc__incoming(guest,RTC_MAX_MESSAGE+1) && rtc_state(guest)==RTC_FAILED && rtc_error(guest)==RTC_MESSAGE_ERROR,"oversize");
    rtc_close(guest);i=0;
    while i<RTC_MAX_PEERS {h_assert(rtc_offer(RTC_UNORDERED),"allocate slot");i=i+1;}
    h_assert(!rtc_offer(RTC_ORDERED),"pool exhausted");
    while i {i=i-1;h_assert(rtc_close(rtc__active(i)),"close all");}
    h_print(1,"PASS: WebRTC peer state, signaling bounds, generation isolation and binary queues\n");return 0;
}
