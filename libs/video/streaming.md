# Streaming and instant replay

The native [fragment writer](mux_fragments.flex) emits an initialization
movie and a sequence of `moof` and `mdat` pairs. Each fragment contains
complete encoded packets. No seek or total byte count is required.
Use [the export API](export.md) to choose H.264, HEVC (including HDR10)
or AV1 with optional AAC. [Orbit remote play](../../examples/orbit/remote.md)
adds paired browser input and uses low-delay H.264 over WebSocket with
optional stereo AAC-LC flight effects.

## Pipe or TCP

Build `scripts/flexvideo.flex` as `build/video/flexvideo`. Run the listener
first, then start the sender in another terminal. Both bind or connect
to loopback in this example.

```sh
build/video/flexvideo live yuv --port 9048 --timeout 60000 > received.yuv
```

```sh
build/video/flexvideo encode --width 1280 --height 720 --fps 60 \
    --codec h264 --bitrate 6000000 --keyint 60 --async 3 --fragment 3 \
    --connect 127.0.0.1 --port 9048 --timeout 10000 < input.rgba
```

The listener accepts a single connection, defaulting to `127.0.0.1`.
Use `--bind ADDRESS` only on a trusted network. This is a raw TCP byte
stream without authentication, encryption or retry. There is no HTTP
server, playlist, congestion control or automatic quality switching.
Socket timeouts are in milliseconds. Blocking standard input and output
have no timeout. The sender owns connections it opens with `--connect`.

Open-ended pipe, TCP and replay-only sessions support up to 268,435,455
video frames, 43-bit absolute timestamps per track and 32-bit fragment
sequence numbers. At 60 fps and 48 kHz, the frame limit is over 51 days.
The [seekable file](export.md#packet-muxing-and-limits) limits still
apply to snapshots, files and recordings with a declared length.

Use `--output -` to write the same stream to stdout. This form also
works with the standalone static executable.

```sh
build/video/flexvideo-static encode --width 640 --height 360 --fps 24 \
    --frames 48 --codec high --audio mix.wav --fragment 4 --output - < shot.rgba |
  build/video/flexvideo-static live pcm > received.s16le
```

Use `live decode` for packed RGBA8 or `live yuv` for the native planar
format. These commands produce raw bytes. Frame dimensions and sound
format are available through the library. Use `--output clip.mp4
--fragment 6` for a seekable fragmented file. Playback after recording
also supports [other producers' fragmented files](fragments-read.md).

### Latency

A fragment flushes after the requested number of video packets, at the
128 MiB compressed payload cap or on finish. Socket and pipe output default
to six pictures. Use `--fragment 1` and Baseline for the earliest first
picture. A two-frame B group needs a future anchor and can therefore add
two pictures of latency. AAC requires 1,024 samples of overlap. A final
audio-only fragment can carry the drain packet. For some external fMP4
players the reported AAC track span includes priming or the raw PCM
contains padding. The final packet end time defines the audible length.

To provide an existing descriptor call
`video_export_stream(x,fd,fragment,timeout)` with a positive fragment
size. Use zero timeout for blocking writes and a positive timeout for
a connected nonblocking socket. The descriptor stays open after close
or failure. `video_export_connect(x,host,service,fragment,timeout)`
accepts the port as a string and closes the socket on shutdown.
A slow connection applies backpressure to the bounded queue. On a
timeout discard the failed session and start a fresh stream with an IDR.

### Incremental playback

[The live reader](live.flex) consumes native fragmented output without
writing a file. It borrows a blocking descriptor with timeout zero or a
connected nonblocking socket with a positive timeout. Opening reads the
initialization movie. The following example counts both tracks.

```flex
import "libs/video.flex";

fn inspect_stream(fd) {
    let s=video_live_open(fd,0);
    if !s {return 0;}
    let pictures=0;let samples=0;let event=video_live_next(s);
    while event>0 {
        if event==VIDEO_LIVE_PICTURE {pictures=pictures+1;}
        if event==VIDEO_LIVE_SOUND {
            samples=samples+video_live_bytes(s)/(2*video_live_channels(s));
        }
        // Consume video_live_data(s) before requesting the next event.
        event=video_live_next(s);
    }
    let complete=!event && pictures && (!video_live_channels(s) || samples);
    video_live_close(s);return complete;
}
```

- `video_live_next(s)` returns `VIDEO_LIVE_PICTURE`, `VIDEO_LIVE_SOUND`,
  zero at clean EOF or −1 on failure. Audio and pictures are interleaved
  by packet arrival with each track presented in order. Schedule events
  using `video_live_pts(s) / video_live_timescale(s)` in seconds.
- `video_live_data(s)` and `video_live_bytes(s)` give a borrowed YUV picture
  or interleaved S16LE samples until the next event. `video_live_rgba(s)`
  converts the current picture into a reusable RGBA8 buffer.
- `video_live_width`, `video_live_height`, `video_live_codec`,
  `video_live_depth`, `video_live_rate` and `video_live_scale` describe
  the video. `video_live_frames` returns the declared picture count or
  zero for an open-ended source. `video_live_audio_rate` and `video_live_channels` return
  zero for a silent stream. All take the live handle.
- `video_live_close(s)` releases the reader. The caller closes the descriptor.

Live input expects the native layout, one constant-rate picture track
and at most one AAC track. It requires a contiguous time base starting
at zero, a nonzero default delta, consecutive segment numbers starting
at one and tightly packed payloads. It stores one fragment index, one
compressed packet, decoder state and up to 16 reordered pictures within
256 MiB. It rejects truncated packets, skipped fragments and incomplete
declared durations. An open-ended stream ending at a complete fragment
boundary has no separate trailer to signal whether more data was intended.

### Live RDNA textures

The [screen example](../../examples/video/main.flex) accepts a fragmented
movie on stdin. The following pipeline feeds a live 48-picture cut to a
mesh and records a silent camera move past it. Set the input dimensions
to match the RGBA file.

```sh
dir=build/video/rdna
examples/video/build.sh "$dir"
"$dir/flexvideo-static" encode --width 960 --height 540 --fps 24 --frames 48 \
    --codec high --fragment 2 --output - < shot.rgba |
  "$dir/screen" "$dir" - build/video/live-screen.mp4 0 48
```

In a game, open the descriptor with `s=video_live_open(fd,timeout)` and
call `g=video_rdna_live_open(s,dir,VIDEO_RDNA_LINEAR)` with HSA already open.
Use `video_rdna_live_next(g)` to advance one event at a time.

- On `VIDEO_LIVE_PICTURE`, `video_rdna_texture(g)` is ready to sample.
  Bind it once with `video_rdna_bind(g,world,material)`. Subsequent pictures
  reuse the texture. `video_rdna_pts(g)` uses the live video timescale.
  The CPU data, byte count and RGBA accessors return zero for this event.
- On `VIDEO_LIVE_SOUND`, consume `video_live_data(s)` and
  `video_live_bytes(s)` as usual. The texture stays unchanged.
- Zero means clean EOF. A negative result indicates an error or a busy
  shared HSA queue. Finish any pending render before advancing the stream.
  A busy queue consumes no input. Decoder failures set `video_rdna_error(g)`
  and require a new stream. There is no live seek.

The [same output formats and device options](README.md#rdna-video-textures)
are available via `video_rdna_live_create(s,dir,format,mode,target,capacity)`.
Unbind the material and call `video_rdna_close(g)` before `video_live_close(s)`.
The caller still owns the file descriptor and HSA session.

For [VCN AV1 playback](vcn.md#play-av1-on-a-mesh), choose
`VIDEO_DECODE_VCN` before the first picture. It accepts native AV1
fragments in display order. The device owns all reference pictures.
Use `video_rdna_live_next(g)` for both sound and video while the texture
is attached. A second consumer is refused. Closing the texture after
playback starts ends an unfinished stream because a pipe cannot replay
the references. The example can decode and record on VCN in one process.

```sh
"$dir/flexvideo-static" encode --width 960 --height 540 --fps 24 --frames 48 \
    --codec av1 --fragment 2 --output - < shot.rgba |
  "$dir/screen" "$dir" - build/video/live-av1.mp4 0 48 --decoder vcn --encoder vcn
```

## Circular replay

```sh
build/video/flexvideo encode --width 1920 --height 1080 --fps 60 \
    --keyint 30 --async 4 --audio mix.wav --output session.mp4 \
    --replay 600 --replay-bytes 67108864 --replay-output last.mp4 < play.rgba
```

Omit `--output` to keep only the replay. A replay can also accompany a
TCP stream. The [ring](replay_ring.flex) holds compressed packets and
48 bytes of metadata per packet. `--replay` is the maximum window in
display frames. `--replay-bytes` is a hard capacity, default 64 MiB with
limits of 64 bytes to 512 MiB. Allow room for the audio, an IDR and
bitrate bursts. No raw image history is required.

Call `video_export_replay(x,frames,bytes)` to add replay to a file or
stream, or select `video_export_buffer(x,frames,bytes)` as the sole sink.
At any pause between submissions, flush the queue, query
`video_export_replay_frames(x)` and call `video_export_save(x,path)`.
The call writes an independent MP4 synchronously. Continue submitting
pictures afterwards. For a final snapshot join the queue and call
`video_export_finish(x)` before saving, then close the export.

Each [snapshot](replay.flex) begins at the first retained IDR inside
the window and ends after the last complete presentation group with
available audio. The cut may be shorter than requested. Audio retains
one overlap packet and a normal-speed edit trims to the exact sample
boundary. A packet larger than the ring evicts the history. Replay
becomes available again after a suitable keyframe. A failed save leaves
the previous clip in place and the main recording usable. Use a distinct
destination for the recording, source audio and replay.
The writer checks the source WAV's file identity and rejects replay
paths that resolve to the main output or its temporary sibling.

[Orbit](../../examples/orbit/README.md#fly-the-same-world) maps snapshots
to F9. The [stream test](../../tests/video/stream.py) checks first-picture
delivery before the next submission. Set `NETWORK=1` when running
`tests/video/run.sh` to exercise TCP loopback, timeouts and peer reset.
