# Play Periapsis from a browser

Build and run from the repository root on the same Linux x86-64 gfx1201
host used by the [native game](game.flex). The host uses ROCr and the
system OpenSSL 3 `libcrypto` for the
[WebSocket handshake](../../libs/websocket/README.md). The optional VCN
backend also needs the system VA-API driver. The game runs headlessly.
No display server, local game window, encoder process or web service is needed.

```sh
examples/orbit/compiler.sh build/orbit/flexscript
FLEXSCRIPT=build/orbit/flexscript examples/orbit/build.sh build/orbit remote
build/orbit/remote
```

Open the full pairing link printed in the terminal. The default listener
uses `127.0.0.1:9049`. The view waits at the starting line until you select
**Launch**, steer or boost. Fly through all eight gates. The cyan marker
points to the next gate in the current camera view.

| Action | Keyboard | Touch |
| --- | --- | --- |
| Steer | WASD or arrow keys | Drag the left stick |
| Boost | Hold Space | Hold Boost while steering |
| Change camera | V | Tap the camera name |
| New flight | R | Tap Restart |
| Mute or unmute with `--sound` | M | Tap the speaker |

Use the power button to disconnect. Leaving the page or hiding the tab
releases control. Reconnecting starts a fresh flight. Stop the host with
Ctrl+C or use `--once` to exit after the first paired connection closes.

## Play on a phone

Use a **trusted private network**. Set `--lan` to the host's own private
IPv4 address and open the printed link on the phone. For example, on a host
with address `192.168.1.23`, run

```sh
build/orbit/remote --lan 192.168.1.23 --encoder vcn --sound
```

The host binds only that address. It rejects wildcard and public addresses.
The link contains a random 128-bit key after `#`. You can also open the
address without the fragment and paste the key. Keep it private. The key
is valid until the process exits. One player can connect at a time.

**HTTP and WebSocket traffic are unencrypted**, including the pairing
credential. Anyone who can observe the connection could reuse the key.
Keep this service off public networks. The server requires the exact Host,
Origin and pairing credential before accepting a game connection. The only
public resources are the page, its stylesheet and its script.

## Video and sound settings

| Option | Default | Meaning |
| --- | --- | --- |
| `--kernels DIR` | `build/orbit/` | Directory containing the compiled kernels and all three web files |
| `--port N` | 9049 | A port from 1024 to 65535, or 0 to choose a free port |
| `--encoder NAME` | `rdna` | Radeon compute, `vcn` for the dedicated encoder, or `cpu` for software H.264 |
| `--device PATH` | Automatic | Optional AMD DRM render node for `--encoder vcn` |
| `--threads N` | 0 | Worker ceiling for `--encoder cpu` from 1 to 12, or zero for automatic selection |
| `--width W --height H` | 1280 × 720 | Even dimensions from 320 × 180 through 1920 × 1080 |
| `--fps N` | 60 | Target picture rate from 15 to 60. The flight model runs at 120 Hz |
| `--bitrate N` | 8000000 | Average target in bits per second. Zero selects fixed QP |
| `--qp N` | 25 | Initial or fixed quantizer from 0 to 51 |
| `--quality N` | 1 | Orbit scene detail from 0 to 2 |
| `--rig NAME` | `chase` | Initial camera, also `wing` or `orbit` |
| `--sound` | Off | Native 48 kHz stereo AAC-LC engine and gate effects at 160 kbit/s |

The renderer always uses the Radeon. Both GPU encoders consume its RGBA
surface directly. The CPU option uses GPU conversion to YUV. For slower
hosts or limited Wi-Fi try `--width 640 --height 360 --fps 30 --bitrate 3000000`.
The browser needs H.264 decoding via WebCodecs or MediaSource. WebCodecs is
usually available on loopback. Plain HTTP on a LAN normally uses MediaSource
or ManagedMediaSource.

Use the default video-only mode for the quickest steering response. With
`--sound`, the browser uses MediaSource or ManagedMediaSource for both
H.264 and AAC, so its audio clock controls presentation. This adds buffering
that depends on the browser and output device. Enable sound with **M** or
the speaker button after pairing. Every connection starts muted. The
[flight effects](flight-audio.flex) follow thrust, steering and the result
of each crossing. No microphone or system audio is captured.

## Transport and timing

The [game transport](../../libs/game/remote.flex) accepts a single
`/play` WebSocket with subprotocols `flex-play-v1` and `pair.KEY`. It selects
`flex-play-v1`. Every binary input is 12 bytes. Two little-endian 32-bit
integers give the next sequence number starting at one and the most recent
displayed picture number starting at zero. The remaining bytes hold signed
horizontal and vertical steering percentages in −100 to 100, a held boost
bit and a press mask with restart at bit 0 and camera at bit 1. The host
rejects gaps, stale acknowledgments, future frames and unknown bits.

The [video adapter](../../libs/video/remote.flex) wraps
`video_export_stream` with a reusable 8 MiB anonymous memory file. Each
message carries 48 bytes of little-endian metadata and one ordinary fMP4
segment. The initialization message starts with zero, fps, width and height.
The next three words give the audio rate, channel count and maximum number
of unacknowledged pictures with sound. All three are zero in video-only
mode. The payload is `ftyp` and `moov`. Each subsequent message carries one `moof`
and `mdat` pair. Its twelve 32-bit words give the picture number, input
sequence, simulation tick, signed X/Y/Z position in millimetres, speed in
millimetres per second, gates cleared, trial state, camera and the two
coordinates of the aim marker in video pixels. Trial states are waiting,
flying, missed and complete, numbered 0 through 3.

The [client](remote.js) updates the instruments from the displayed picture.
At most six video-only pictures can await acknowledgment. For audio the host
reserves one third of a second rounded up, plus two pictures, to cover
the browser's startup buffer and AAC priming. Playback begins as soon as
the browser is ready. A slow client pauses new
submissions. The host skips missed presentation slots, clears stale controls
after 500 ms and releases a client after three seconds without display
progress. MediaSource keeps only a short playback history.

## Verify

Run the integration test with a built server and the compiler used for the
build. It starts an ephemeral loopback listener and tests authorization, input
bounds, the 120 Hz trajectory, decoded camera changes, disconnects and flow
control. The second and third commands also fly all eight gates with both
a WebSocket client and keyboard input in Chromium. A separate touch
emulation session checks controls, orientation changes and reconnection.
The audio check verifies native AAC sample timing at a nonintegral number
of samples per picture, browser playback and mute controls.

```sh
FLEXSCRIPT=build/orbit/flexscript python3 tests/orbit/remote.py build/orbit
FLEXSCRIPT=build/orbit/flexscript python3 tests/orbit/remote.py build/orbit --encoder vcn --browser chromium --course
FLEXSCRIPT=build/orbit/flexscript python3 tests/orbit/remote.py build/orbit --encoder vcn --browser chromium --course --sound --fps 47
```
