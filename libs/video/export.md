# Native video and audio export

The [export session](export.flex) accepts display-order pictures, attaches
optional AAC-LC audio and handles packet reordering, MP4 timing and the
last partial audio block. Linux x86-64 CPU builds use ordinary Flexscript
and system calls. [RDNA compute](rdna-encode.md) and [AMD VCN](vcn.md)
are optional hardware backends.

| `--codec` | Flexscript constant | Picture encoder | Backends |
| --- | --- | --- | --- |
| `h264` | `VIDEO_AVC` | [AVC Constrained Baseline](avc_encode.flex), CAVLC, I/P | CPU, RDNA, VCN |
| `high` | `VIDEO_HIGH` | [AVC High](avc-high.md), CABAC, I/P, up to 8 B pictures on CPU | CPU, VCN |
| `hevc` | `VIDEO_HEVC` | [HEVC Main](hevc-encoding.md), CABAC, I/P | CPU, VCN |
| `hevc10` | `VIDEO_HEVC10` | [HEVC Main 10 HDR10](hdr10.md), 10-bit PQ, I/P | CPU, VCN |
| `av1` | `VIDEO_AV1` | [AV1 Main](av1-encoding.md), 8-bit, shown key and inter pictures | CPU, VCN |

All produce progressive 4:2:0. SDR uses 8-bit limited-range BT.709.
HDR10 uses 10-bit limited-range BT.2020 with PQ. Use positive even
dimensions. The encoders pad coded edges internally. The MP4 reader
reports both H.264 profiles as `VIDEO_AVC` and both HEVC profiles as
`VIDEO_HEVC`. Check `video_depth(r)` and `video_is_hdr10(r)`.

Choose the codec and [encoder backend](encoder.md) independently.
`video_export_create(...)` defaults to CPU. Use
`video_export_open(backend,device,codec,w,h,rate,scale,interval,frames,qp,bframes)`
for a specific driver. Check `video_export_backend(x)` for the active name.

## Command line

Build a standalone CPU tool or the full CLI from the repository root.
The standalone tool has no dynamic loader or shared libraries. It supports
every CPU codec, file output, replay and streaming through pipes. The full
tool uses the system resolver for TCP names and can load ROCr or VA-API on request.

```sh
mkdir -p build/video
compiler=build/orbit/flexscript
"$compiler" scripts/flexvideo-static.flex -o build/video/flexvideo-static
"$compiler" scripts/flexvideo.flex -o build/video/flexvideo

build/video/flexvideo-static encode --width 1920 --height 1080 \
    --fps 24000 --scale 1001 --frames 240 --input rgba \
    --codec high --bframes 2 --keyint 48 --qp 19 --async 3 \
    --audio mix.wav --audio-bitrate 256000 --output cut.mp4 < cut.rgba
build/video/flexvideo-static info cut.mp4
build/video/flexvideo-static encode --width 1920 --height 1080 \
    --fps 60 --input yuv420p --codec hevc --bitrate 12000000 \
    --output recording.mp4 < recording.yuv
build/video/flexvideo-static encode --width 1280 --height 720 \
    --fps 30 --input yuv420p --codec av1 --qp 0 --output reference.ivf < input.yuv
build/video/flexvideo encode --width 3840 --height 2160 --fps 24 \
    --encoder vcn --codec hevc10 --input yuv420p10le --output master.mp4 < master.pq
build/video/flexvideo-static master master.mp4 delivery.mp4
```

- Both tools can [measure HDR10 light levels](hdr10.md#measured-light-levels)
  with `master INPUT.mp4`. Add a separate output path to store MaxCLL and
  MaxFALL in the video without re-encoding.
- Both tools accept `--encoder cpu`, the default. The full tool also
  supports `--encoder rdna --kernels DIR` with `--codec h264` and
  `--encoder vcn` with an optional `--device /dev/dri/renderD128`.
  `--rdna DIR` is the original shorthand. An unavailable or incompatible
  encoder fails before opening the destination.
- The video input is stdin. Use `rgba` for packed RGBA8, `rgba64le` for
  display-referred four-channel unsigned 16-bit input with rounding to
  8 bits, or `yuv420p` for contiguous Y, Cb, Cr bytes. Rows start at the
  top with no padding. Alpha is ignored. For [HDR10](hdr10.md), choose
  `yuv420p10le` for preconverted PQ, `linear-rgba64le` with `--peak-nits`
  for normalized linear light, or `scene-rgba64le` for Orbit Q12.
  On this path `rgba` and `rgba64le` are sRGB with 203-nit white.
- The frame rate is `--fps` divided by `--scale`, default 24/1. Omit
  `--frames` to continue until a clean EOF. With a count, the encoder
  consumes exactly that many pictures. Partial input fails the recording.
- Use `--keyint` for the keyframe interval, default 48. CPU High defaults to
  two B pictures. VCN requires zero. Use `--bframes 0` for lower latency. The closed group
  shortens automatically at a keyframe boundary or end of input.
- `--qp` selects a fixed quantizer in 0–51, default 21. Lower values
  retain more detail. Fixed QP 0 with CPU AV1 and planar 8-bit input
  preserves every sample. VCN AV1 is lossy at every QP.
  `--bitrate` enables a video-only average target
  in bits per second and uses that QP as the starting point. The
  [controller](bitrate.flex) estimates inter and intra cost separately,
  amortizes IDRs over the group and limits the rate of QP changes.
  Very short clips, static images or saturated quantizers may miss the
  target. There is no hard per-frame limit or VBV guarantee.
- Before publishing a regular MP4 or a replay the exporter checks the
  actual packet sizes and can raise the signalled AVC or HEVC level to
  cover the average bitrate and bursts. A short replay is evaluated
  independently. Fragmented output and Annex B keep the initial level
  because their headers have already been sent. The packet muxer preserves
  externally supplied configurations.
- On encoders supporting worker limits, `--threads 0` selects up to twelve
  CPU workers from process affinity. Use `--threads 1` for serial picture
  coding. CPU AV1 uses one picture worker. `--async 3` adds three
  bounded input slots and a worker handling encoding and output.
- `--audio` accepts a seekable RIFF/WAVE PCM file, mono or stereo, 8-bit
  unsigned or 16/24/32-bit signed integer, including extensible PCM.
  The source is rounded to signed 16-bit samples, trimmed or padded with
  silence to the absolute video clock. Audio starts at the beginning
  of the WAV. The encoder preserves the sample rate. See the
  [supported rates and bitrates](aac-encoding.md). The default target
  is the smaller of 128,000 and six times the sample rate per channel.
- `.mp4` selects H.264 Baseline by default. Choose a codec explicitly
  for the other MP4 variants. `.h264` and `.264`
  select AVC Annex B. `.hevc`, `.h265` and `.265` select HEVC Annex B.
  Elementary output repeats parameter sets on IDRs and carries video only.
  `.ivf` selects AV1 video only. Use MP4 for AV1 with audio or replay.
- See [streaming and replay](streaming.md) for `--fragment`, `--connect`,
  `--replay` and the live receiver. See [the film script](../../examples/orbit/native-film.sh)
  for a complete render, native finish and decode check.

## Recording in Flexscript

```flex
import "libs/video.flex";

fn save_cut(path,wav,w,h,pixels,count) {
    let x=video_export_create(VIDEO_HIGH,w,h,24000,1001,48,count,21,2);
    if !x || !video_export_bitrate(x,8000000) ||
       !video_export_wav(x,wav,192000) || !video_export_file(x,path,0) {
        return video_export_abort(x);
    }
    let i=0;
    while i<count {
        if !video_export_frame(x,pixels+i*w*h*4) {return video_export_abort(x);}
        i=i+1;
    }
    return video_export_close(x);
}
```

`video_export_create(codec,w,h,rate,scale,keyint,frames,qp,bframes)` returns
a handle or zero. Pass `frames=0` for an unknown count and `bframes=0`
for all modes except CPU High. Configure audio and any device attachment before
opening the output. Select one destination.

| Call | Destination |
| --- | --- |
| `video_export_file(x,path,0)` | MP4 with a front index when lengths are known, or a trailing index for open recording |
| `video_export_file(x,path,fragment)` | Fragmented MP4 with at most `fragment` video packets per fragment |
| `video_export_stream(x,fd,fragment,timeout)` | Borrowed blocking descriptor or connected nonblocking socket |
| `video_export_connect(x,host,service,fragment,timeout)` | Owned TCP connection |
| `video_export_buffer(x,window,bytes)` | Replay ring only |
| `video_export_annexb(x,path)` | Atomic AVC or HEVC byte stream without audio or replay |
| `video_export_ivf(x,path)` | Atomic AV1 IVF, constant-rate video only |

`video_export_frame(x,rgba)`, `video_export_yuv(x,planes)`,
`video_export_yuv10(x,planes)` and
`video_export_surface(x,handle,bytes)` return 1 after consuming the input.
Check the [input capabilities and surface type](encoder.md#choose-a-backend)
before submitting a device handle. `video_export_frames(x)` counts accepted
pictures and `video_export_packets(x)` counts encoded pictures. An encoder
can delay packets for future prediction. Set a CPU worker ceiling with
`video_export_threads(x,limit)` before submission. Change the bitrate target
with `video_export_bitrate(x,bps)` between pictures or after flushing the
queue. `video_export_qp(x)` reports the next input quantizer or `-1` when
the driver controls the bitrate.

Call `video_export_close(x)` exactly once to drain and publish, or
`video_export_abort(x)` to discard. Both free the session. A failed
submission, missing frame, missing audio or failed write prevents file
publication. File output uses a temporary sibling and one rename. Already
sent socket or pipe data cannot be retracted. `video_export_finish(x)`
drains pictures and sound without freeing the session. Use this before
saving the last replay. Close or abort is still required.

### Copying an existing AAC track

Import [copy_audio.flex](copy_audio.flex) when re-encoding pictures while
keeping an existing mono or stereo AAC-LC track. Use a synchronous regular
MP4 export. The caller owns the video reader, audio reader and export.

1. Check `video_has_audio_track(r)` on the video reader. If true, open
   `a=video_audio_open(path)` on the same file. A zero result means the
   first audio track is unsupported.
2. Call `video_export_aac_begin(x,a)` before `video_export_file(x,path,0)`.
   Use this instead of attaching a PCM or WAV encoder.
3. After each submitted picture call `video_export_aac_sync(x,a,0)` to
   interleave complete packets through the current video time.
4. Call `video_export_aac_sync(x,a,1)` before `video_export_close(x)` to
   include the remaining audio through its original edit end. Check every
   return value. Abort an open export on failure. Close the audio reader
   with `video_audio_close(a)`.

Use the same audio handle throughout. Packet reads leave the PCM cursor
unchanged. This preserves the compressed bytes, configuration, supported
encoder delay and audio length, even when the audio ends before or after
the video. It does not stretch sound to a new duration. See the
[movie adapters](../image/video-output.flex) for a complete example.

### Supplying live PCM

Instead of a WAV, use `video_export_audio(x,hz,channels,bps,samples)` before
selecting the destination. `samples` counts PCM frames per channel, or zero
for an unknown length. Call `video_export_pcm(x,pcm,count)` with interleaved
signed 16-bit little-endian data in arbitrary chunks on the owner thread.
The application controls track length. For synchronized sound,
`video_samples_at(i,rate,scale,hz)` rounds the absolute start of picture
`i` to the nearest sample, avoiding cumulative drift.

The [async queue](async.md) can also take live audio. After opening the
destination, create `a=video_export_queue(x,3)`. For every picture, first
submit `video_async_samples(a)` sample frames. The count varies by one
on fractional boundaries. Split a block across calls if necessary.

```flex
// pcm contains at least video_async_samples(a) interleaved sample frames.
fn record_tick_av(a,pcm,rgba) {
    let count=video_async_samples(a);
    if count<0 || video_async_pcm_wait(a,pcm,count)!=1 {return 0;}
    return video_async_frame_wait(a,rgba)==1;
}
```

`video_async_pcm` has the same nonblocking results as a picture
submission. Successful calls copy the input and reserve the next slot.
The picture publishes the two together. A partial audio block cannot be
published. When switching to queued capture mid-recording, PCM must
already end at the next picture boundary. The queue allows up to 1 MiB
of PCM per slot. With WAV audio the worker supplies the samples itself.

The queue borrows the export. Flush it before taking a snapshot or
retargeting the bitrate. Join it with `video_async_close(a)` before
`video_export_close(x)`. On failure, abort the queue first and then
the export. The simple `video_async_open(movie,slots)` interface for a
video-only MP4 owns its movie and closes it itself.

## Packet muxing and limits

Use [mux.flex](mux.flex) with pre-encoded access units. Create an output
with `video_mux_create(codec,w,h,rate,scale,frames,config,len)` using
`VIDEO_AVC` or `VIDEO_HEVC` and a compatible avcC or hvcC record with
four-byte NAL lengths. For `VIDEO_AV1`, pass an av1C record including
a size-delimited sequence header. Before choosing a sink, call
`video_mux_reorder(m,lead)` for reordered AVC and
`video_mux_aac(m,asc,len,bps,delay,samples)` for optional sound.
The native High encoder needs one frame of lead when B pictures are on.

Choose the corresponding `video_mux_file`, `video_mux_stream` or
`video_mux_connect` sink. Submit `video_mux_video(m,p,n,key,pts)` in
decode order with presentation indices in frames. Mark only IDRs or shown
AV1 keyframes as keys. Each AV1 sample contains one complete frame OBU,
preceded on keys by the matching sequence OBU. Omit temporal delimiters.
Feed raw AAC access units through `video_mux_audio(m,p,n,duration)`.
Each duration is 1,024 samples apart from the final valid tail. Include
the initial priming packet. The muxer offsets composition timestamps
by the lead and writes normal-speed edits for video and priming.
Call `video_mux_close(m)` to publish or `video_mux_abort(m)` on error.

Seekable file output supports up to one million samples per track and 32-bit
media and movie durations. AAC counts include priming and drain. Packet
sizes are limited to 64 MiB for video and 768 bytes per channel for AAC.
Ordinary MP4 reserves at most 32 MiB for metadata and uses 64-bit media
offsets. The fragmented path bounds each media payload to 128 MiB.
Open-ended [live streams and replay-only sessions](streaming.md) have
separate limits because they keep no whole-movie index.
See [the end-to-end tests](../../tests/video/export.flex) for exact
timing, partial blocks, synchronous and queued use and failure handling.
