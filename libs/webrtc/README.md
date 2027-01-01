# WebRTC data channels

`import "webrtc";` gives a Flexscript application up to 16 browser peers.
Each handle carries one binary message stream. The WebAssembly module owns
peer state, message boundaries and queue limits. The browser handles ICE,
DTLS and SCTP. There is no microphone, camera, account or signaling service.

## Attach the browser device

Compile the application with `flexscript --target wasm32 game.flex -o game.wasm`.
Serve the Wasm file and the two ES modules over HTTPS or localhost. Both
modules ship in the SDK under `share/flexscript/`.

```js
import {instantiateFlexscript} from "./platform/wasm-host.js"
import {connectWebRTC} from "./libs/webrtc/web.js"

const app = await instantiateFlexscript(await (await fetch("./game.wasm")).arrayBuffer())
const device = connectWebRTC(app.instance)
app.exports.main()
function update() {
    app.exports.tick()
    device.pump()
    requestAnimationFrame(update)
}
update()
addEventListener("pagehide", () => device.close(), {once:true})
```

Attach once per instance. Pump while negotiating and after sending. Keep a
timer running if the application needs to service a background tab.
`rtc_available()` returns zero without an adapter, including on native builds
and browsers without WebRTC. No connection is opened just by attaching.

The default uses local candidates. Pass a browser `configuration` object to
`connectWebRTC(instance, {configuration, label, gatherMs, connectMs})` to
supply `iceServers` or a relay policy. Direct connections may fail across
networks. For relay support, obtain temporary TURN credentials from your
service. Keep long-lived credentials out of public pages. Both peers must
use the same label (default `flexscript`) and channel mode.

## Exchange an offer and answer

The application can copy two messages between players or send them through
an authenticated signaling service. Each description is a complete UTF-8
SDP byte span up to 32 KiB. Only one data section is accepted. Keep these
messages private because they contain network candidates and session
credentials. Confirm the other player's identity through a trusted channel.

```flex
import "webrtc";
global peer=0;
global data=0;
fn main() {data=alloc(RTC_MAX_MESSAGE);return 0;}
fn host() {peer=rtc_offer(RTC_ORDERED);return peer;}
fn join(offer,n) {peer=rtc_answer(RTC_ORDERED,offer,n);return peer;}
fn accept(answer,n) {return rtc_accept(peer,answer,n);}
fn outgoing() {return rtc_description(peer);}
fn size() {return rtc_description_size(peer);}
fn send(data,n) {return rtc_send(peer,data,n);}
fn tick() {
    // Consume this message before the next tick reuses the buffer.
    return rtc_receive(peer,data,RTC_MAX_MESSAGE);
}
fn leave() {rtc_close(peer);peer=0;return 0;}
```

1. On the host, call `host()`. When `rtc_state(peer)` becomes
   `RTC_WAITING`, copy `size()` bytes from `outgoing()` and send this offer
   to one guest. Use a fresh handle for each additional guest.
2. On the guest, call `join(offer,n)`. Once the answer is available in
   `RTC_CONNECTING`, copy it the same way and send it back to the host.
3. On the host, call `accept(answer,n)` on the original peer. Both browsers
   switch to `RTC_OPEN` when the channel opens. No separate ICE messages
   are needed. A description pointer is borrowed until the next state change.

The adapter waits up to 5 seconds for ICE gathering, then uses the candidates
already gathered. Connection timeout is 120 seconds from answer creation or
acceptance. The host can cancel an unanswered offer with `rtc_close`.
On `RTC_FAILED`, inspect `rtc_error(peer)` for a description, connection,
channel, message or receive overflow error. Release every handle, including
`RTC_CLOSED` or failed peers, with `rtc_close`. Pump once more to release
browser resources. Late callbacks cannot write to a replacement peer.

## Send and receive

Choose `RTC_ORDERED` for reliable ordered messages, `RTC_UNORDERED` for
reliable unordered messages, or `RTC_UNRELIABLE` for unordered delivery
without retransmission. Both reliable modes preserve message boundaries.

- `rtc_send(peer,p,n)` copies 1 to 16,384 bytes and returns one on success.
  Zero means invalid input, a channel that is not open or a full 8-message
  send queue. Retry important data on a later tick. Closing discards unsent data.
- `rtc_peek(peer)` returns the next message size, or zero. `rtc_receive(peer,p,cap)`
  returns the copied length, zero when empty or the negative required size
  without removing an oversized message.
- Drain the receive queue regularly. A 65th queued message, empty message,
  text frame or oversized frame fails the connection. Validate your own packet
  format before applying any remote state.

Run the native queue tests and real browser loopback from the source checkout.

```sh
flexscript tests/webrtc/browser.flex -o build/test-webrtc
build/test-webrtc build/stage2 chromium
```
