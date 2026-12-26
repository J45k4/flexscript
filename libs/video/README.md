# Native Flexscript video

Import [video.flex](../video.flex) to read or write MP4, MOV and AV1 IVF files,
process individual packets or play a live stream. The codecs and containers
use ordinary Flexscript on Linux x86-64. No external codec library or
subprocess is required.

| Task | Start here |
| --- | --- |
| Record H.264, HEVC or AV1 with AAC-LC, target a bitrate or supply live PCM | [Export sessions and CLI](export.md) |
| Select a CPU or GPU encoder, query capabilities or implement a hardware driver | [Encoder backends](encoder.md) |
| Choose low latency, B pictures or HEVC Main and Main 10 | [Baseline](#native-h264-export), [High Profile](avc-high.md), [HEVC](hevc-encoding.md) |
| Encode or decode AV1 Main in MP4 and IVF | [AV1 encoder](av1-encoding.md), [AV1 decoder](av1-decoding.md) |
| Keep scene highlights in a 10-bit PQ master | [HDR10 rendering and export](hdr10.md), [measured light levels](hdr10.md#measured-light-levels) |
| Encode raw mono or stereo AAC-LC packets | [Audio encoder](aac-encoding.md) |
| Record while rendering the next picture | [Async queue](async.md), [RDNA compute](rdna-encode.md), [AMD VCN](vcn.md) |
| Edit a rolling replay or play from a browser | [Replay director](../../examples/orbit/director.md), [Remote play](../../examples/orbit/remote.md) |
| Send or receive live MP4, or keep a replay buffer | [Streaming and instant replay](streaming.md) |
| Decode a file or sample it on a mesh | [MP4 reader](#opening-an-mp4), [fragmented files](fragments-read.md), [GPU textures](#rdna-video-textures) |
| Stabilize, interpolate, denoise or upscale a movie while keeping AAC | [Image and video examples](../../examples/image/README.md#movies), [AAC packet copy](export.md#copying-an-existing-aac-track) |

Build a freestanding command-line tool with a local compiler. This example
feeds raw RGBA8 pictures from stdin, trims or pads the WAV to match and
publishes a synchronized High Profile movie on clean EOF.

```sh
mkdir -p build/video
build/orbit/flexscript scripts/flexvideo-static.flex -o build/video/flexvideo-static
build/video/flexvideo-static encode --width 1280 --height 720 --fps 24 \
  --codec high --bframes 2 --audio score.wav --async 3 --output film.mp4 < film.rgba
build/video/flexvideo-static info film.mp4
```

## Native H.264 export

The compact [Baseline encoder](avc_encode.flex) and video-only
[MP4 writer](mp4_encode.flex) run on the CPU. A renderer can submit its
final RGBA framebuffer and reuse it immediately
after each call. This example saves a contiguous array of frames at 24 fps.

```flex
import "libs/video.flex";

fn save_mp4(path,w,h,pixels,count) {
    let movie=video_mp4_open(path,w,h,24,1,48,count,21);
    if !movie {return 0;}
    let i=0;
    while i<count {
        if !video_mp4_frame(movie,pixels+i*w*h*4) {return video_mp4_abort(movie);}
        i=i+1;
    }
    return video_mp4_close(movie);
}
```

For games or live capture, open with
`video_mp4_record(path,w,h,rate,scale,interval,qp)` and call the same frame and
close functions when recording stops. The fixed-length form
`video_mp4_open(path,w,h,rate,scale,interval,frames,qp)` puts the index ahead of
the media for fast start. The open-ended form appends the index on close.
Both stream the media directly to a temporary file beside the destination.
Each MP4 can contain up to 1,000,000 frames and 4,294,967,295 media ticks.

- Use positive even dimensions. The encoder pads to 16×16 macroblocks by
  extending the visible edges and signals the original size in the SPS.
  The padded grid may contain up to 65,536 macroblocks. The selected AVC
  level also limits the grid shape and macroblocks per second.
- `rate/scale` is the frame rate, for example `24000/1001`. Every frame
  occupies exactly `scale` ticks in the MP4. `interval` is the number of
  pictures between independently decodable IDRs. Set it to one for all-intra.
- `qp` sets constant quantization from 0 to 51. Lower values retain more
  detail and usually cost more bytes. Even QP 0 can lose information.
  For an average bitrate target use [an export session](export.md).
  There is no VBV guarantee. The compact writer chooses the
  initial level by dimensions and timing. At close the integrated MP4
  writer can raise the level based on the actual average rate and bursts,
  up to Level 6.2. This does not guarantee conformance for arbitrary input.
  Raw streams keep the initial level and the packet muxer preserves its
  supplied configuration.
- `video_mp4_frame(movie,rgba)` takes `4*w*h` packed top-down RGBA8 bytes,
  ignores alpha and converts to limited-range BT.709 with centred chroma.
  `video_mp4_yuv(movie,yuv)` takes `3*w*h/2` bytes already in that colour
  space, packed Y, Cb, Cr planes with 4:2:0 sampling. No row padding.
- On a failed frame, abort or close once. A failed, empty, incomplete or
  overfilled recording never replaces the destination. A successful
  `video_mp4_close` publishes the movie with one rename. Both close and
  abort release the handle. Export is constant-rate and video-only.

### Command line

Run from the repository root with a local Flexscript compiler. These commands
encode packed input and inspect the resulting file without a GPU.

```sh
mkdir -p build/video
build/orbit/flexscript scripts/flexvideo.flex -o build/video/flexvideo
build/video/flexvideo encode --width 960 --height 540 --frames 72 \
  --fps 24 --keyint 48 --qp 21 --output build/video/shot.mp4 < shot.rgba
build/video/flexvideo info build/video/shot.mp4
build/video/flexvideo encode --input yuv420p --width 1920 --height 1080 \
  --fps 30000 --scale 1001 --output build/video/stream.h264 < shot.yuv
```

`encode` selects H.264 for `.mp4`, `.h264` and `.264`. The latter two produce
an Annex B elementary stream with SPS/PPS before every IDR. You can also
select `--codec h264` explicitly. H.264 defaults to `--input rgba --fps 24
--scale 1 --keyint 48 --qp 21 --threads 0`. Omit `--frames` to read until
EOF. A partial final input frame is an error. When a count is supplied,
only that many frames are consumed.

Use the native reader as a source to convert a 960×540, 24 fps Animation MOV
without intermediate images. Supply the original dimensions and frame rate.

```sh
build/video/flexvideo decode shot.mov |
  build/video/flexvideo encode --width 960 --height 540 --fps 24 \
    --output build/video/converted.mp4
```

### Packets, muxing and threads

The encoder emits progressive Constrained Baseline AVC with I and P
pictures, CAVLC, one reconstructed reference and in-loop deblocking.
It evaluates directional 4×4 and 16×16 intra prediction, P-skip and
quarter-pixel motion for 16×16, 16×8, 8×16 and 8×8 partitions.
Mode selection compares coded bits with reconstruction error. Extremely
dense blocks can use I_PCM. Decode order is display order.

- `video_h264_open(w,h,rate,scale,interval,qp)` gives a packet encoder.
  `video_h264_config(e)` and `video_h264_config_size(e)` expose its
  AVCDecoderConfigurationRecord until `video_h264_close(e)`.
- `video_h264_frame(e,rgba)` or `video_h264_yuv(e,yuv)` returns one
  borrowed four-byte-length-prefixed access unit, or zero on failure.
  `video_h264_size(e)` and `video_h264_is_key(e)` describe the last successful
  call. Consume the sample before the next frame or close. For a raw stream,
  `video_h264_write_annexb(e,fd)` writes it to an open file descriptor.
- The [packet muxer](mp4_write.flex) also accepts compatible pre-encoded
  samples. Use `video_mp4_mux_open(path,w,h,rate,scale,frames,config,len)` or
  `video_mp4_mux_record(path,w,h,rate,scale,config,len)`, then
  `video_mp4_sample(mux,packet,bytes,key)`. Finish with
  `video_mp4_mux_close(mux)` or `video_mp4_mux_abort(mux)`. The configuration
  must have one SPS and PPS. Supply progressive limited-range BT.709 I/P
  samples in display order with four-byte NAL lengths, no in-band parameter
  changes and `key=1` for IDRs only. The first picture must be an IDR.
  The muxer validates framing and picture headers without decoding the image.
- `video_h264_set_threads(handle,limit)` works on a packet encoder or an
  integrated MP4 writer between frames. The CLI equivalent is `--threads`.
  Zero respects CPU affinity and chooses up to 12 threads including the
  caller. One forces serial execution. Small images and systems without
  native threads use the same serial path. [Row workers](avc_rows.flex)
  wait for prediction neighbours before publishing new blocks. A single
  slice is assembled in raster order, preserving byte-for-byte output.

### Capture from an RDNA surface

For device-side motion estimation, transforms, quantization, packing
and filtering, pass [the RDNA encoder](rdna-encode.md) to
`video_export_open` or use `--encoder rdna --kernels DIR`.
A renderer can draw directly into
`video_async_target(queue)` and hand the slot to `video_async_surface`
without a full-frame copy. It can also submit an existing texture for a
device-side copy and reuse it immediately. See the [game example and
ownership rules](rdna-encode.md#recording-from-a-game).

The optional [capture adapter](rdna_capture.flex) converts a display RGBA8
surface in VRAM to planar BT.709 on the GPU. It writes 1.5 bytes per pixel
to CPU-readable memory, 62.5% less traffic than reading back RGBA8. Motion
search, H.264 compression and MP4 writing still run on the CPU. The CPU and
GPU conversions share [the same integer calculations](avc_color.flex).

Open `video_rdna_capture_open(dir,width,height)` once per recording with
an active HSA session and `capture.hsaco` in the kernel directory. Pass
the result and an open MP4 writer with the same dimensions to each draw.

```flex
import "libs/render/rdna.flex";
import "libs/video/mp4_encode.flex";
import "libs/video/rdna_capture.flex";

fn record_tick(renderer,world,capture,movie,width,height) {
    let surface=rdna_draw_surface(renderer,world,width,height);
    let yuv=video_rdna_capture_yuv(capture,surface,width*height*4);
    return yuv && video_mp4_yuv(movie,yuv);
}
```

For manual film exposures, use `rdna_resolve_surface(renderer,look,cut,gain)`
after the last shutter sample. Both surface calls return a borrowed device
address. The source must be tightly packed, top-down RGBA8 at the capture
size. The YUV pointer lasts until the next conversion or close. Finish any
pending queue work first. Abort the recording if a draw or conversion fails,
and call `video_rdna_capture_close(capture)` before closing HSA. The
[screen example](../../examples/video/main.flex) and [Orbit](../../examples/orbit/main.flex)
fall back to `rdna_draw` or `rdna_resolve` with `video_mp4_frame` when the
adapter cannot be opened.

## Opening an MP4

```flex
import "libs/video.flex";

fn main() {
    let movie=video_open("clip.mp4");
    if !movie {return 1;}
    let count=0;
    while video_next(movie) {
        let rgba=video_pixels(movie);
        // Consume video_width(movie) * video_height(movie) * 4 bytes here.
        count=count+1;
    }
    let complete=count==video_frames(movie);
    video_close(movie);
    return !complete;
}
```

`video_open` returns zero if it cannot index the first video track. A valid
handle gives access to metadata and compressed samples even when the picture
decoder does not support the stream. `video_decoder_ready(movie)` checks the
configuration. Individual samples can still use unsupported features.
`video_next` returns zero at end of stream or on failure. Compare the number
of frames consumed with `video_frames` to distinguish these cases.

| Track | Supported decoding |
| --- | --- |
| H.264 / AVC | Progressive Baseline, Main and High, 8-bit 4:2:0, CAVLC and CABAC, I/P/B pictures, weighted prediction, 4×4 and 8×8 transforms |
| H.265 / HEVC | Main and Main 10, progressive 4:2:0 |
| AV1 | [Main 8-bit 4:2:0](av1-decoding.md), one displayed picture per sample, MP4 or constant-rate IVF |
| AAC-LC | Mono or stereo raw access units in MP4 or M4A, 1024 samples per channel |

These are decoder subsets. AVC requires raster-ordered slices, one SPS/PPS
pair and short-term references. It supports picture order count types 0
and 2, sliding-window reference marking and explicit removal with MMCO 1.
Interlacing and slice groups are unsupported. For dense 8×8 residuals at
high quantization parameters, the decoder retains wide intermediate sums.
Eight synthetic cases at QP 48–51 matched scalar FFmpeg and differed from
its optimized x86 implementation when sums exceeded the signed 16-bit range.

HEVC requires one independent slice per picture, static parameter sets,
short-term references and default scaling matrices. Wavefront parallel
processing (WPP) is supported. Tiles and PCM coding units are unsupported.
In a mixed-lossless HEVC test with sample adaptive offset enabled, some
bypassed chroma samples differed from FFmpeg. The native output matched
the picture checksums embedded by x265.

Audio and video have independent handles. The caller schedules the
decoded pixels and PCM for output.

### MP4 commands

```sh
mkdir -p build/video
build/orbit/flexscript scripts/flexvideo.flex -o build/video/flexvideo
build/video/flexvideo info clip.mp4
build/video/flexvideo packet clip.mp4 0 > build/video/sample.bin
build/video/flexvideo decode clip.mp4 > build/video/decoded.rgba
build/video/flexvideo yuv clip.mp4 > build/video/decoded.yuv
build/video/flexvideo decode clip.mp4 17 > build/video/frame17.rgba
build/video/flexvideo pcm clip.mp4 > build/video/decoded.s16le
```

`decode` and `yuv` take an optional zero-based display frame number.
Without it they emit all frames in presentation order. `packet` uses a
zero-based compressed sample number in decode order. `pcm` takes an optional
starting sample per channel and emits the rest of the track. Use `info` to
check dimensions, bit depth, channel count and sample rate.

The YUV layout is tightly packed Y, U, V with 4:2:0 subsampling. Ten-bit
values occupy the low bits of little-endian 16-bit words. RGBA output uses
opaque alpha for AVC, HEVC and AV1 with nearest-neighbour chroma. The reader
uses MP4 nclx colour information ahead of stream VUI, handles BT.709 and
BT.2020 non-constant luminance, and defaults to limited-range BT.601.
For [HDR10](hdr10.md), `video_is_hdr10(r)` returns one and RGBA8 output
is tone mapped to an SDR monitor. The native YUV output preserves PQ.

### Reading samples and seeking

- `video_width(r)`, `video_height(r)`, `video_codec(r)` and `video_frames(r)`
  describe the selected track. Codec constants include `VIDEO_AVC`,
  `VIDEO_HEVC` and `VIDEO_AV1`. The borrowed `video_config(r)` and
  `video_config_size(r)` expose the avcC, hvcC or av1C payload until close.
  If a seekable AV1 movie has only four av1C bytes, the decoder looks for
  the sequence header within the first MiB of the initial sync sample.
  The original configuration and packet remain available unchanged.
  IVF gets its configuration from the first sequence header. Timestamps
  start at zero and the interval must be constant.
- `video_packet(r,i)` and `video_sample_size(r,i)` give the compressed
  sample in file format, including length-prefixed NAL units. Indices start
  at zero in decode order. The packet buffer is reused on the next read.
  Random packet access leaves the sequential decode position unchanged.
- `video_dts(r,i)`, `video_pts(r,i)`, `video_sample_duration(r,i)` and
  `video_duration(r)` use media ticks before edit lists. Divide by
  `video_timescale(r)` for seconds. `video_is_key(r,i)` reports the sync flag.
- `video_sample_index(r,frame)` and `video_frame_index(r,sample)` map
  display frames to compressed sample indices and back. Use
  `video_frame_pts(r,frame)` for the display timestamp in media ticks.
- `video_seek(r,i)` positions the next decode at display frame i, returning
  one on success. AVC and HEVC reconstruct references from a preceding
  IDR picture. This may require replay from the beginning for open GOPs.
  Animation and Apple Video replay from the start.
- `video_read_frame(r)` advances and returns RGBA directly. For AVC and
  HEVC, `video_read_yuv(r)` advances the same cursor and returns planar YUV.
  `video_depth(r)` and `video_yuv_bytes(r)` report the bit depth and buffer
  length. Frame pointers are borrowed until the next decode, seek or close.
  `video_read_open` and `video_read_close` are equivalent to `video_open`
  and `video_close`.

## RDNA video textures

Import [video/rdna.flex](rdna.flex) for a video texture that can stay bound to
a material as the movie plays. It shares the renderer's Linux AMD HSA session.
The [Flexscript kernels](rdna/) compile directly to `gfx1201` code objects.
This path needs a compatible RDNA 4 device, access to the GPU and the existing
[ROCr adapter](../../lib/hsa.flex). No external codec library, OpenGL context
or subprocess is used for playback. The CPU-only `libs/video.flex` import
remains independent of HSA.

Build the example, benchmark, CLI and matching video, raster and path
kernels together. The [build script](../../examples/video/build.sh) prepares
a compiler from the checkout using the same bootstrap as Orbit. Set
`FLEXSCRIPT` to use an existing compiler instead. If all you need is the
video kernels, run `libs/video/rdna/build.sh` with that compiler.

```sh
dir=build/video/rdna
examples/video/build.sh "$dir"
"$dir/screen" "$dir" clip.mp4 build/video/screen.mp4 0 48
"$dir/screen" "$dir" clip.mp4 build/video/film.mp4 0 12 film
```

The [example](../../examples/video/main.flex) moves the camera past a video
mesh. The optional arguments select the first display frame, frame count
and path tracing. It records the rendered viewport at 960×540 using the
first selected sample's rate. Choose `.mp4` for native H.264 at QP 19 or
`.mov` for lossless Animation. MP4 uses [GPU colour conversion](#capture-from-an-rdna-surface)
when available. The default is raster preview for up to 48 frames.
After the optional range and `film`, pass `--decoder auto|cpu|rdna|vcn`
and, for MP4, `--encoder cpu|rdna|vcn`. The two choices are independent.
The default CPU encoder accepts a readback of the colour-converted planes.
RDNA and VCN encoders take the rendered viewport directly in GPU memory.
See the [AV1 to H.264 example](vcn.md#play-av1-on-a-mesh).
For [live input](streaming.md#live-rdna-textures), use `-` and a first
frame of zero. The same material can play a pipe or a TCP stream.

```flex
import "libs/video/rdna.flex";

fn main() {
    if !hsa_open() {return 1;}
    let r=video_open("clip.mp4");
    let g=video_rdna_open(r,"build/video/rdna",VIDEO_RDNA_LINEAR);
    if !g {video_close(r);hsa_close();return 1;}
    let tex=video_rdna_next(g);
    while tex {
        // Submit work sampling tex here. Finish before updating it.
        tex=video_rdna_next(g);
    }
    let complete=video_rdna_eof(g);
    video_rdna_close(g);video_close(r);hsa_close();
    return !complete;
}
```

`video_rdna_next(g)` advances in display order. On success it returns the same
GPU address each time, ready to sample. These are top-down, tightly packed
linear memory allocations. Pass the address to another kernel or bind the
linear format to a material. Reading through a CPU pointer is invalid.

| Output | Bytes per pixel | Layout |
| --- | ---: | --- |
| `VIDEO_RDNA_RGBA8` | 4 | R, G, B, A bytes, same rounding as `video_read_frame` |
| `VIDEO_RDNA_LINEAR` | 8 | R, G, B, A in four little-endian 16-bit lanes, 4096 represents one |

SDR linear output uses the renderer's sRGB transfer lookup for RGB. Main 10
interpolates the curve at ten-bit precision before rounding to Q12. Alpha
is straight. The simple repeat sampler uses RGB and treats the surface as
opaque. HDR10 output uses the PQ EOTF and converts BT.2020 to linear
Rec.709, with 4096 at 203 nits. AV1 uses CPU picture decoding and RDNA
colour conversion in automatic mode. Select [VCN playback](vcn.md#play-av1-on-a-mesh)
to decode an AV1 movie or live stream directly into device memory.

- After the first successful frame, call `video_rdna_bind(g,world,material)`
  once on a plain scene material. Both raster and path shaders sample it at
  the mesh UVs. White base colour preserves the texture. Set emission for
  a self-lit screen. Call `video_rdna_unbind(g,world,material)` before freeing
  the texture if the world will be rendered again.
- `video_rdna_texture(g)`, `video_rdna_bytes(g)`, `video_rdna_index(g)` and
  `video_rdna_pts(g)` describe the published frame. The PTS uses the movie's
  media timescale. Before the first frame the address is zero and the index
  is −1. Schedule frames and audio on the caller's clock.
- `video_rdna_seek(g,i)` positions the next read at display index i. A zero
  from `video_rdna_next` with `video_rdna_eof(g)` leaves the last frame bound.
  If `video_rdna_error(g)` is set, seek to a valid frame to restart. A busy
  shared queue refuses a read without advancing or setting an error.
- The reader and HSA session belong to the caller. Serialize access to the
  queue and finish all rendering that uses a texture before updating or
  closing it. CPU and GPU reads on the same reader share a cursor. Close
  the GPU handle first, then the reader, and close HSA after all clients.

### Using a game clock

A 60 Hz render loop can display a 24 fps movie without decoding a new
frame on every tick. The [screen helper](../../examples/video/screen.flex)
accepts elapsed time in media ticks and accounts for the first presentation
timestamp, which can be nonzero in MP4s with reordered pictures.

```flex
// Once, with a fresh reader and VIDEO_RDNA_LINEAR output.
if !screen_tick(r,g,0) || !video_rdna_bind(g,world,material) {return 0;}

// Before each draw, with elapsed_ms measured from playback start.
if !screen_tick(r,g,elapsed_ms*video_timescale(r)/1000) {return 0;}
return rdna_draw(renderer,world,width,height,rgba,0);
```

The helper holds the last frame at EOF and catches up after a missed
tick. It assumes one consumer and a monotonic clock. For a seek, call
`video_rdna_seek(g,i)`, publish the selected frame with `video_rdna_next(g)`
and resume at its time relative to the first PTS.

### Decode selection and memory

`video_rdna_open(r,dir,format)` uses `VIDEO_DECODE_AUTO` and allocates its
own texture. To choose a mode or write into an existing allocation, use
`video_rdna_create(r,dir,format,mode,target,capacity)`. Supply zero for both
target and capacity for owned storage. A borrowed target must be GPU writable,
8-byte aligned, separate from the decoder buffers and large enough for the
full frame in bytes. Keep it alive until close and free it yourself.

| Mode | Work performed |
| --- | --- |
| `VIDEO_DECODE_AUTO` | Select accelerated AVC or HEVC at 65,536 visible pixels and above. Use CPU decoding for smaller pictures, MOV codecs or unavailable decoder kernels and scratch buffers. |
| `VIDEO_DECODE_RDNA` | Require accelerated AVC or HEVC decoding. Opening fails if the stages cannot be initialized. |
| `VIDEO_DECODE_VCN` | Require AMD VCN for AV1 Main 8-bit and convert the shared NV12 picture to a texture on RDNA. |
| `VIDEO_DECODE_CPU` | Decode on the CPU and use RDNA for the texture output. |

All modes require the GPU and the texture kernel. `video_rdna_accelerated(g)`
reports whether the decode stages are enabled. Runtime decode errors are
reported to the caller. Automatic fallback happens at open.

For AVC and HEVC the CPU handles demuxing, entropy decoding, motion vector derivation and
intra prediction. RDNA handles inter prediction, inter inverse transforms
and residual addition, deblocking, HEVC sample adaptive offset and texture
conversion. HEVC inter blocks needed early by intra neighbours are finished
on the CPU. The texture kernel reads coded planes with their original stride
and crop, including cached references decoded ahead of display. Reused
slots fall back to the CPU presentation queue. CPU reference copies remain
available for prediction and mixed reads. MOV codecs stage decoded RGBA.
AVC and HEVC need no CPU RGBA frame or final texture readback.

For large HEVC pictures encoded with WPP, the RDNA path decodes independent
rows of the bitstream in parallel. It uses up to twelve CPU threads including
the caller, limited by CPU affinity and picture dimensions. The workers run
Flexscript through the system thread functions already loaded with ROCr.
Only the caller submits GPU work. A system without worker support decodes
rows serially and keeps the RDNA reconstruction stages.

## Reading audio

```flex
import "libs/video.flex";

fn main() {
    let a=video_audio_open("clip.mp4");
    if !a {return 1;}
    while video_audio_position(a)<video_audio_samples(a) {
        let pcm=video_audio_read(a);
        if !pcm {video_audio_close(a);return 1;}
        let bytes=2*video_audio_channels(a)*video_audio_count(a);
        // Consume bytes of interleaved signed 16-bit little-endian PCM.
    }
    video_audio_close(a);
    return 0;
}
```

`video_audio_rate(a)` is in Hz. Counts and offsets are per channel. The
first sound track must contain AAC-LC with the media timescale equal to
the sample rate. The reader applies a single normal-speed edit to remove
encoder delay and trailing padding. It supports a shortened last block.
HE-AAC, multichannel audio and complex edits are unsupported.

`video_audio_read(a)` returns a borrowed pointer valid until the next read,
seek or close. `video_audio_seek(a,i)` positions the next read at sample i.
The decoder consumes skipped access units to preserve overlap and noise
state. Backward seeking replays from the beginning. A zero return before
the configured end indicates a decoding error.

## MOV codecs

| CLI | Library constant | Pixel representation | Compression |
| --- | --- | --- | --- |
| `qtrle` (default) | `VIDEO_QTRLE` | Lossless RGBA8, including alpha | QuickTime Animation, 32-bit ARGB literals, runs and unchanged spans |
| `rpza` | `VIDEO_RPZA` | Lossy RGB555, decoded alpha is 255 | Apple Video, 4×4 solid, palette, direct and unchanged blocks |

Use Animation to retain exact renderer output or transparency. Apple Video
trades colour precision for smaller packets and can show banding on gradients.
Both codecs accept odd dimensions and use previous frames for compression.

### Encoding Orbit footage

Build from the repository root with a local Flexscript compiler. With Orbit
already built, this example records one second of its packed RGBA8 output.

```sh
mkdir -p build/video
build/orbit/flexscript scripts/flexvideo.flex -o build/video/flexvideo
build/orbit/orbit --raster --raw --time 5600 --grid 32 \
  --width 480 --height 200 --fps 24 --frames 24 |
  build/video/flexvideo encode --codec qtrle --width 480 --height 200 \
    --fps 24 --frames 24 --output build/video/orbit.mov
build/video/flexvideo decode build/video/orbit.mov > build/video/decoded.rgba
```

Frames are tightly packed, top-down RGBA8 with no row padding. Use Orbit's
`--raw` mode. The encoder reads the declared number of frames from stdin.
The default rate is 24 fps and the default keyframe interval is 48 frames.
For 23.976 fps use `--fps 24000 --scale 1001`. Set `--keyint 1` for all
independent frames. Short input fails and leaves the destination unchanged.
The decoder writes raw frames in sample order to stdout.

### Packet and writer APIs

The packet API works without a container. Allocate `4*w*h` bytes for each
RGBA buffer. The caller owns all buffers and must keep the destination
separate from the inputs.

- `video_bound(codec,w,h)` returns the maximum encoded bytes for this encoder,
  or zero for unsupported parameters.
- `video_encode(codec,w,h,rgba,prev,out,capacity)` returns the packet length or
  zero on error. Supply at least the bound for capacity. Pass the previous
  source frame as `prev`, or zero to force an independent frame.
- `video_decode(codec,w,h,packet,n,prev,rgba)` returns one on success. Use the
  previous **decoded** frame as `prev`, or zero for an independent frame.
  Discard the destination if decoding fails.

For movies, the writer owns the reference frame and packet storage. This
example takes a pointer to a contiguous array of RGBA frames.

```flex
import "libs/video.flex";

fn save_movie(path,w,h,pixels,count) {
    let v=video_mov_open(path,VIDEO_QTRLE,w,h,24000,1001,48,count);
    if !v {return 0;}
    let i=0;
    while i<count {
        if !video_mov_frame(v,pixels+i*w*h*4) {return video_mov_abort(v);}
        i=i+1;
    }
    return video_mov_close(v);
}
```

`video_mov_open(path,codec,w,h,rate,scale,interval,frames)` returns a handle
or zero. The playback rate is rate divided by scale. Each successful
`video_mov_frame` consumes one frame and allows immediate reuse of the input
buffer. Finish once with `video_mov_close` or `video_mov_abort`. Both release
the handle. Only a successful close with the full frame count publishes the
movie via a rename beside the destination.

## Scope and tests

The [export session](export.md) produces constant-rate video with optional
AAC in ordinary or fragmented MP4. The compact MP4 and MOV writers are
video-only. For pipes and TCP, use [live playback](streaming.md).
The seekable reader accepts [fragmented MP4](fragments-read.md) or a flat
movie with one sample description for the selected track, a single `mdat`
and at most 32 MiB of movie metadata. It reads
`stco` or `co64` offsets, multiple chunks, `stsz` sizes, `stts` and `ctts` timing
and optional `stss` sync samples. It supports metadata before or after media
and interleaved audio. It does not apply video edit lists or display rotation.
AVC, HEVC and AV1 packets are limited to 64 MiB each. Picture storage is capped
at 256 MiB for AVC and 512 MiB for HEVC or AV1. The presentation queue holds up to 16 pictures within
a separate 256 MiB budget. Only pictures decoded ahead of display are copied.

Dimensions are limited to 16,384 per axis and 16,777,216 pixels. For RPZA
the worst-case packet must also fit its 24-bit length field. Seekable files support
up to one million frames. The file writer requires the frame count times scale
to fit 32 bits. Memory use grows with frame size and sample table length.
For long captures, [streaming and replay-only recording](streaming.md)
use a rolling index and wider clocks.

Run `tests/video/run.sh` for native checks and bidirectional interoperability
tests with Python 3.9+, FFmpeg with libx264, libx265, libaom, dav1d and AAC, and ffprobe.
Use `INTEROP=0` for native tests alone, `NETWORK=1` to include loopback
TCP streaming, or `FLEXSCRIPT=/path/to/flexscript` to choose a compiler.

Run `tests/video/rdna.sh` on gfx1201 for the hardware suite, or set `RDNA=1`
when running the main suite. Add `VCN=1` for [hardware recording](vcn.md)
with AVC Baseline and High, HEVC Main and Main 10, and AV1 Main.
The hardware script accepts extra movie paths.
It checks motion, transforms, filters, uncropped YUV samples, colour precision, presentation order,
seeking, fallback, borrowed targets and both renderers. It also checks
GPU capture against CPU conversion of the same pixels, deblocked device
references, queued capture and mixed PCM, RGBA, YUV and VRAM input.
With `INTEROP=0`
it assembles short AVC High and HEVC Main 10 movies from built-in packets
and runs the native fixtures without FFmpeg. For end-to-end timings, build
the example as above and run

```sh
"$dir/bench" "$dir" clip.mp4 120
```

Omit the frame count to measure the whole movie. The benchmark excludes
opening files and loading modules. It times the same
display frames through CPU decode, CPU decode with staged upload, GPU output
with CPU decode, accelerated RGBA8 and automatic linear output. It includes
reference transfers and the wait for each completed texture. The slowest
24-frame window shows local drops in throughput. Rendering and playback
scheduling are outside the measurement.
