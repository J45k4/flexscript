# Native video and audio export

The [export session](export.flex) accepts display-order pictures, attaches
optional AAC-LC audio and handles packet reordering, MP4 timing and the
last partial audio block. Linux x86-64 CPU builds use ordinary Flexscript
and system calls. [RDNA encoding](rdna-encode.md) is optional.

| `--codec` | Flexscript constant | Picture encoder | Inputs |
| --- | --- | --- | --- |
| `h264` | `VIDEO_AVC` | [AVC Constrained Baseline](avc_encode.flex), CAVLC, I/P | CPU or gfx1201 |
| `high` | `VIDEO_HIGH` | [AVC High](avc-high.md), CABAC, I/P and up to 8 B pictures | CPU |
| `hevc` | `VIDEO_HEVC` | [HEVC Main](hevc-encoding.md), CABAC, I/P, WPP | CPU |

All three produce progressive 8-bit 4:2:0, limited-range BT.709 with centred
chroma. Input dimensions must be positive and even. The encoders pad
coded edges internally. `VIDEO_HIGH` selects an encoder. The MP4 reader
reports both H.264 profiles as `VIDEO_AVC`.

## Command line

Build a standalone CPU tool or the full CLI from the repository root.
The standalone tool has no dynamic loader or shared libraries. It supports
every CPU codec, file output, replay and streaming through pipes. The full
tool uses the system resolver for TCP names and can load ROCr on request.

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
```

- The video input is stdin. Use `rgba` for packed RGBA8, `rgba64le` for
  display-referred four-channel unsigned 16-bit input with rounding to
  8 bits, or `yuv420p` for contiguous Y, Cb, Cr bytes. Rows start at the
  top with no padding. Alpha is ignored.
- The frame rate is `--fps` divided by `--scale`, default 24/1. Omit
  `--frames` to continue until a clean EOF. With a count, the encoder
  consumes exactly that many pictures. Partial input fails the recording.
- Use `--keyint` for the IDR interval, default 48. High defaults to
  two B pictures. Use `--bframes 0` for lower latency. The closed group
  shortens automatically at a keyframe boundary or end of input.
- `--qp` selects a fixed quantizer in 0–51, default 21. Lower values
  retain more detail. `--bitrate` enables a video-only average target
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
- `--threads 0` selects up to twelve CPU workers from process affinity.
  Use `--threads 1` for serial picture coding. `--async 3` adds three
  bounded input slots and a worker handling encoding and output.
- `--audio` accepts a seekable RIFF/WAVE PCM file, mono or stereo, 8-bit
  unsigned or 16/24/32-bit signed integer, including extensible PCM.
  The source is rounded to signed 16-bit samples, trimmed or padded with
  silence to the absolute video clock. Audio starts at the beginning
  of the WAV. The encoder preserves the sample rate. See the
  [supported rates and bitrates](aac-encoding.md). The default target
  is the smaller of 128,000 and six times the sample rate per channel.
- `.mp4` selects H.264 Baseline by default. Choose `--codec high` or
  `--codec hevc` explicitly for those MP4 variants. `.h264` and `.264`
  select AVC Annex B. `.hevc`, `.h265` and `.265` select HEVC Annex B.
  Elementary output repeats parameter sets on IDRs and carries video only.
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
for Baseline or HEVC. Configure audio and any device attachment before
opening the output. Select one destination.

| Call | Destination |
| --- | --- |
| `video_export_file(x,path,0)` | MP4 with a front index when lengths are known, or a trailing index for open recording |
| `video_export_file(x,path,fragment)` | Fragmented MP4 with at most `fragment` video packets per fragment |
| `video_export_stream(x,fd,fragment,timeout)` | Borrowed blocking descriptor or connected nonblocking socket |
| `video_export_connect(x,host,service,fragment,timeout)` | Owned TCP connection |
| `video_export_buffer(x,window,bytes)` | Replay ring only |
| `video_export_annexb(x,path)` | Atomic AVC or HEVC byte stream without audio or replay |

`video_export_frame(x,rgba)` and `video_export_yuv(x,planes)` return 1
after consuming the input. `video_export_frames(x)` counts accepted pictures
and `video_export_packets(x)` counts encoded pictures. High can retain input
for future prediction. Set a CPU worker ceiling with
`video_export_threads(x,limit)` before submission. Change the bitrate target
with `video_export_bitrate(x,bps)` between pictures or after flushing the
queue. `video_export_qp(x)` reports the next input quantizer.

Call `video_export_close(x)` exactly once to drain and publish, or
`video_export_abort(x)` to discard. Both free the session. A failed
submission, missing frame, missing audio or failed write prevents file
publication. File output uses a temporary sibling and one rename. Already
sent socket or pipe data cannot be retracted. `video_export_finish(x)`
drains pictures and sound without freeing the session. Use this before
saving the last replay. Close or abort is still required.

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
four-byte NAL lengths. Before choosing a sink, call
`video_mux_reorder(m,lead)` for reordered AVC and
`video_mux_aac(m,asc,len,bps,delay,samples)` for optional sound.
The native High encoder needs one frame of lead when B pictures are on.

Choose the corresponding `video_mux_file`, `video_mux_stream` or
`video_mux_connect` sink. Submit `video_mux_video(m,p,n,key,pts)` in
decode order with presentation indices in frames and mark only IDRs
as keys. Feed raw AAC access units through `video_mux_audio(m,p,n,duration)`.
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
