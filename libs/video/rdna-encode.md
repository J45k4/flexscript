# RDNA H.264 recording

[rdna_export.flex](rdna_export.flex) implements the
[encoder backend interface](encoder.md). The underlying
[packet encoder](rdna_encode.flex) can also accelerate an existing native
H.264 or MP4 handle. It targets Linux x86-64, a gfx1201 Radeon and ROCr HSA.
The four encoder kernels and the AVC decoder's two deblocking kernels compile
directly from Flexscript. The ordinary [CPU API](README.md) needs no GPU.
This implementation uses compute shaders and produces Constrained Baseline
H.264 with 8-bit 4:2:0 samples, a single reference and no display reordering.
For fixed-function H.264, HEVC, HDR10 or AV1 on the same GPU, select the
[VCN backend](vcn.md). Both drivers share the renderer's slot interface.

## Recording from a game

The [export adapter](rdna_export.flex) can capture a completed display
surface directly from the renderer. It keeps reconstructed references
in VRAM. Compressed macroblock records go to the CPU for slice assembly
and muxing. No full-size image needs to come back from the GPU.

```flex
import "libs/render/rdna.flex";
import "libs/video/rdna_export.flex";

// HSA is already open. Keep it open until the recording has closed.
fn begin_capture(dir,path,w,h) {
    let x=video_export_open(video_encoder_rdna(),dir,VIDEO_AVC,w,h,60,1,60,0,26,0);
    if !x || video_export_surface_type(x)!=VIDEO_SURFACE_HSA_RGBA8 || !video_export_bitrate(x,20000000) ||
       !video_export_file(x,path,0) {return video_export_abort(x);}
    return x;
}
fn capture_surface(queue,texture,w,h) {
    return video_async_surface_wait(queue,texture,w*h*4)==1;
}
fn capture_world(queue,renderer,world) {
    let w=video_async_width(queue);let h=video_async_height(queue);
    let slot=video_async_target_wait(queue);
    if !slot || !rdna_draw_into(renderer,world,w,h,slot,w*h*4) {return 0;}
    return video_async_surface(queue,slot,w*h*4)==1;
}
```

Create `queue=video_export_queue(x,4)` after `begin_capture`. Choose how
to supply each picture.

- Use `capture_surface` with an existing GPU texture. Submission copies the
  completed image into a device slot. Reuse the original texture immediately.
- Use `capture_world` to draw directly into the next free slot. Submitting
  that exact address skips the full-frame copy. A manual film shutter can use
  `rdna_resolve_into(renderer,look,cut,gain,slot,w*h*4)` after its final sample.

The slot holds tightly packed RGBA8 at the recording dimensions. Use those
same dimensions for the renderer. The producer borrows the slot until the
next accepted picture of any format, or queue shutdown. Repeated queries
return the same address without advancing the clock. Complete all rendering
and display reads before submission, and stage any manual PCM for that frame.
Never free a slot, write it after submission or submit a partial or stale slot.

`video_async_target_wait(queue)` waits for space and returns zero on failure.
`video_async_target(queue)` also returns zero if all slots are busy. Check
`video_async_failed(queue)` to distinguish a fatal error. [Orbit](../../examples/orbit/capture.flex)
uses this nonblocking call and renders into its own surface when the queue
is full, waiting only when it needs to submit the finished frame.

A private AQL queue has its own
kernarg storage and completion signal. The producer may render the next
frame concurrently. On a private queue the worker submits the picture,
encodes its audio while the GPU runs, then waits before reading the
compressed records. All 52 quantizer tables stay in VRAM, so changing QP
requires no separate transfer. See [the queue contract](async.md) for nonblocking
submission, backpressure and shutdown. Drain with `video_async_close(queue)`
then call `video_export_close(x)`. For synchronous recording call
`video_export_surface(x,texture,bytes)` directly without opening a queue.

The full CLI takes `--codec h264 --encoder rdna --kernels DIR --async 4`.
The renderer and game take `--encoder rdna --async 4` and use their kernel
directory. The previous `--rdna DIR` and `--rdna-encode` flags still work.
Existing CPU Baseline sessions may call `video_export_rdna(x,dir)` before
the first picture. Failed attachment leaves the original encoder usable.
The export adapter accepts CPU YUV and RGBA as well as textures. It
supports WAV and live PCM, bitrate control, streaming and replay.

## Sharing a packet encoder with CPU code

Build the kernels with [rdna/build.sh](rdna/build.sh). Open HSA once, then
call `video_rdna_encoder_open(dir,e)` with a handle from `video_h264_open`,
`video_mp4_open` or `video_mp4_record`. A failed attachment returns zero and
leaves the CPU encoder available. The caller owns the HSA session, encoder,
muxer and input buffers. Close the GPU handle first.

```flex
import "libs/video/mp4_encode.flex";
import "libs/video/rdna_encode.flex";

fn record_surface(e,g,texture,bytes) {
    let packet=video_rdna_encoder_surface(g,texture,bytes);
    if !packet {return 0;}
    return video_mp4_sample(load64(e+120),packet,video_h264_size(e),video_h264_is_key(e));
}
```

- `video_rdna_encoder_surface(g,texture,bytes)` takes a GPU-readable, four-byte
  aligned RGBA8 display surface with no row padding. Pass at least
  `width*height*4` bytes. Alpha is ignored. Colour conversion and padding
  happen in VRAM.
- `video_rdna_encoder_yuv(g,yuv)` takes tightly packed, top-down host bytes
  in Y, Cb, Cr order. Supply `width*height*3/2` bytes, limited-range BT.709
  with centred chroma.
- Both calls finish before returning. A successful call advances one frame
  and returns a borrowed length-prefixed access unit, valid until the next
  picture or encoder close. Use the existing configuration, packet size,
  keyframe flag and Annex B writer. The GPU functions leave muxing to the
  caller. Append the packet once when using an MP4 handle. Abort an MP4
  recording if encoding or writing fails.
- `video_rdna_encoder_close(g)` releases only the attachment. Serialize calls
  on a given encoder. With the default HSA queue, complete rendering before
  submission and allow no concurrent queue user. A submitted texture can be
  reused as soon as the call returns.

## What runs on the GPU

1. [Input](rdna/encode_input.flex) extends visible edges to complete 16×16
   macroblocks. For P pictures it also computes horizontal, vertical and
   diagonal half-sample planes. The diagonal six-tap filter uses unrounded
   horizontal sums. The half planes reuse the later deblocking scratch.
2. [Motion estimation](rdna/encode_motion.flex) searches one 16×16 partition
   per macroblock. Four waves refine integer candidates, compare the winners
   with zero motion over the full tile, then test half- and quarter-sample
   positions. Vectors keep the prediction inside the coded picture.
3. [Transform](rdna/encode_transform.flex) performs prediction, the forward
   integer transform, separate DC Hadamards, quantization and decoder-exact
   inverse reconstruction. P tiles run together. IDR tiles follow diagonals
   to use reconstructed top and left edges. Intra16 evaluates DC, horizontal
   and vertical luma prediction. Chroma uses quadrant DC.
4. [Packing](rdna/encode_pack.flex) computes motion differences, P-skip,
   neighbouring CAVLC contexts and variable-length residuals. One wave
   merges the fragments into a bounded record. Dense blocks and out-of-range
   Baseline level escapes switch to PCM. Only affected neighbours need a
   second entropy pass.
5. The decoder's [strength](rdna/avc_strength.flex) and
   [filter](rdna/avc_filter.flex) passes deblock the reconstructed picture.
   The next search reads this filtered image in VRAM. Only the shared
   packet encoder mirrors it to the CPU reference slot. If a CPU frame
   advances the encoder between GPU calls, the next GPU P picture refreshes
   its reference from that slot.

The host joins skip runs across the single slice, inserts PCM alignment,
terminates the RBSP, applies emulation prevention and publishes the packet.
The CPU encoder evaluates additional partition and intra modes. Their
bitstreams can differ. The packet API uses the encoder's current QP.
`video_export_bitrate` adds per-picture feedback control to the export
session. Actual bitrate depends on content, motion and QP.

## Verification and timing

From the repository root, use a Flexscript compiler with the gfx1201 target.

```sh
dir=build/video/rdna
FLEXSCRIPT=build/orbit/flexscript libs/video/rdna/build.sh "$dir"
build/orbit/flexscript tests/video/rdna_encode.flex -o "$dir/rdna_encode"
"$dir/rdna_encode" "$dir" "$dir/encode.mp4" "$dir/encode.yuv"
build/orbit/flexscript scripts/bench-video-encode.flex -o "$dir/bench-encode"
"$dir/bench-encode" "$dir" input.mp4 120 21 60 yuv "$dir/output.mp4"
"$dir/bench-encode" "$dir" input.mp4 120 21 60 surface
"$dir/bench-encode" "$dir" input.mp4 120 26 60 queued "$dir/queued.mp4" 20000000 mix.wav
"$dir/bench-encode" "$dir" input.mp4 120 26 60 paced "$dir/paced.mp4"
"$dir/bench-encode" "$dir" input.mp4 120 26 60 paced "$dir/minute.mp4" 20000000 mix.wav --repeat 30 --slots 16
```

The [hardware test](../../tests/video/rdna_encode.flex) checks all QPs,
all sixteen luma phases, mixed CPU/GPU prediction, crops, IDR and frame
number wrap, PCM, P-skip, and RGBA surface versus planar packet equality.
It compares every padded reference byte with an independent native decode
and saves cropped reconstruction for a second decoder. The optional
interoperability check is `ffmpeg -v error -xerror -i "$dir/encode.mp4" -pix_fmt yuv420p -f rawvideo - | cmp "$dir/encode.yuv" -`.

The [benchmark](../../scripts/bench-video-encode.flex) takes a kernel
directory, movie, maximum display frame count, QP, IDR interval, input mode
and optional MP4 output. It predecodes distinct input frames natively,
holding at most 2 GiB of host YUV or VRAM RGBA fixture data. Timing includes
dispatch, waiting, input conversion or upload, reference readback, packet
assembly and any requested sample writes. It excludes fixture preparation,
opening and closing, rendering and audio. The output is timed at 60 fps
regardless of the source frame rate. The slowest 60-frame window and the
worst single frame show different effects of contention. Concurrent
rendering and storage stalls can exceed a 16.67 ms frame budget.

Three additional modes exercise the entire export session on VRAM input.
They require an output path and optionally take a target bitrate (zero
for fixed QP) followed by a WAV file. `record` submits synchronously.
`queued` submits as fast as possible through four device slots.
`paced` schedules a frame every 1/60 s and counts submissions that run
past the next tick. Timing includes audio if present, draining and final
MP4 publication. The producer peak and 99th percentile include waiting
for a free slot. Late submissions are grouped by whether the deadline
had already passed before submission, the first attempt found a full
queue, or there was a free slot. A full queue is retried and no frame
is discarded. These are producer timings, independent of display refresh.
All modes exclude rendering and fixture preparation. After stopping the
timer the session modes reopen the file, check its timeline and report
the video bitrate and any per-channel audio sample count.

Use `--slots N` to change the queue depth in `queued` or `paced` mode.
Each 1080p slot uses about 7.9 MiB of VRAM and reserves as much host
address space. At 60 fps sixteen slots can absorb about a quarter second
of worker delay. Additional slots can increase end-to-end latency if
the recorder falls behind. For a live feed, monitor peak pending frames
alongside the number of late submissions.

Use `--repeat N` at the end of a recording command for a sustained test.
With at least 120 input frames the last example records 3,600 pictures
in one session, reusing 120 VRAM textures. The encoder, audio timeline
and rate controller run continuously across the repeats. Provide a
minute of stereo audio to exercise AAC throughout, since a shorter WAV
is padded with silence.

## Sustained game capture

[bench-video-game.flex](../../scripts/bench-video-game.flex) runs the Orbit
flight controller at 120 Hz and renders a new 1080p picture every two ticks.
The pilot restarts after each lap and switches between chase, wing and orbit
cameras. The station, recording clock, bitrate controller and replay ring
advance continuously. Supply a minute of PCM audio, or omit `--audio` to
measure video only.

```sh
examples/orbit/build.sh build/orbit game
build/orbit/flexscript scripts/bench-video-game.flex -o build/orbit/bench-game
build/orbit/bench-game --encoder rdna --async 16 --frames 3600 \
    --qp 26 --keyint 30 --bitrate 30000000 --audio mix.wav \
    --capture build/orbit/Laps.mp4 --instant-replay build/orbit/Tail.mp4 \
    --replay-frames 180
```

The timer starts before the first simulation tick and ends after the queue
drains and both files are published. It excludes program startup, opening
the renderer and recorder, and the final timeline check. This headless test
includes simulation, rasterization, submission, encoding and file output.
It measures no display refresh. The 99th percentile counts the time for
two control ticks, the draw and submission, excluding pacing sleep.
The benchmark also reports scene construction, target acquisition and
drawing, and submission separately. If Linux exposes scheduler counters,
the producer's CPU time and runnable wait cover the full timed interval.
Runnable wait measures time ready to run but waiting for a CPU. It excludes
intentional pacing sleeps and blocked device waits. The worker runs on
another thread and its scheduling counters are separate.

The direct count includes only renders into recorder-owned memory. When
all slots are busy, a frame is rendered to a separate surface and copied
into the next available slot. Use `--copy` to force this path for every
picture or `--unpaced` to measure throughput without waiting for ticks.
The resulting movies should match byte for byte with the same settings.
