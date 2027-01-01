// Real RTCPeerConnections, one offer and answer per mode. The test itself
// exchanges descriptions, just as a user or a signaling service would.
import "webrtc";

global a=0;
global b=0;
global mode=0;
global phase=0;
global packet=0;

fn main() {
    if !rtc_available() {return -1;}
    packet=alloc(RTC_MAX_MESSAGE);
    a=rtc_offer(RTC_ORDERED);return 0;
}
fn loopback() {
    if phase==6 {
        if rtc_state(a)!=RTC_FAILED {return 0;}
        if rtc_error(a)!=RTC_DESCRIPTION_ERROR {return -8;}
        rtc_close(a);return 1;
    }
    if phase==0 {
        // The outstanding createOffer must not complete into its replacement.
        rtc_close(a);a=rtc_offer(mode);phase=1;
    }
    if rtc_state(a)==RTC_FAILED {return -1000-mode*100-phase*10-rtc_error(a);}
    if rtc_state(b)==RTC_FAILED {return -2000-mode*100-phase*10-rtc_error(b);}
    if phase==1 && rtc_description(a) {
        b=rtc_answer(mode,rtc_description(a),rtc_description_size(a));
        if !b {return -2;}
        phase=2;
    }
    if phase==2 && rtc_description(b) {
        if !rtc_accept(a,rtc_description(b),rtc_description_size(b)) {return -3;}
        phase=3;
    }
    if phase==3 && rtc_state(a)==RTC_OPEN && rtc_state(b)==RTC_OPEN {
        bytes_fill(packet,0,RTC_MAX_MESSAGE);store8(packet,255);store8(packet+RTC_MAX_MESSAGE-1,123);
        if !rtc_send(a,packet,RTC_MAX_MESSAGE) {return -4;}
        store64(packet,146+mode);
        if !rtc_send(b,packet,8) {return -5;}
        phase=4;
    }
    if phase==4 && rtc_peek(a) && rtc_peek(b) {
        if rtc_receive(a,packet,8)!=8 || load64(packet)!=146+mode {return -6;}
        if rtc_receive(b,packet,RTC_MAX_MESSAGE)!=RTC_MAX_MESSAGE || load64(packet)!=255 || load8(packet+RTC_MAX_MESSAGE-1)!=123 {return -7;}
        rtc_close(a);phase=5;
    }
    if phase==5 && rtc_state(b)==RTC_CLOSED {
        rtc_close(b);mode=mode+1;
        if mode>RTC_UNRELIABLE {
            // Data-only framing passes, but the browser must reject missing
            // session fields and report the asynchronous failure to Wasm.
            let bad="v=0\r\nm=application 9 BAD\r\n";
            a=rtc_answer(RTC_ORDERED,bad,26);if !a {return -9;}
            phase=6;return 0;
        }
        a=rtc_offer(mode);phase=1;
    }
    return 0;
}
