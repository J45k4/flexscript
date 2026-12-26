# Native HEVC encoding

Import [hevc_encode.flex](hevc_encode.flex) for native CPU encoding of
progressive 4:2:0 video. Choose HEVC Main for 8-bit BT.709 or Main 10 for
10-bit HDR10. Both use Flexscript and share reconstruction, filtering,
prediction and probability tables with the [native HEVC decoder](hevc.flex).
No external codec or driver is needed.

## Packets and elementary streams

```flex
import "libs/video/hevc_encode.flex";

// Write 24 tightly packed 640x360 RGBA8 pictures to an open file.
fn encode_clip(fd,frames) {
    let e=video_hevc_open(640,360,24000,1001,12,23);
    if !e {return 0;}
    let i=0;
    while i<24 {
        let p=video_hevc_frame(e,frames+i*640*360*4);
        if !p || !video_hevc_write_annexb(e,fd) {
            video_hevc_close(e);
            return 0;
        }
        i=i+1;
    }
    video_hevc_close(e);
    return 1;
}
```

| Call | Contract |
| --- | --- |
| `video_hevc_open(w,h,rate,scale,keyint,qp)` | Opens a Main encoder. The frame rate is `rate/scale`. |
| `video_hevc10_open(w,h,rate,scale,keyint,qp)` | Opens a Main 10 encoder with HDR10 signalling. Both open calls return zero for invalid parameters or allocation failure. |
| `video_hevc_config(e)`, `video_hevc_config_size(e)` | Read-only HEVCDecoderConfigurationRecord (hvcC payload) containing one complete VPS, SPS and PPS. Available before the first frame and stable until close. |
| `video_hevc_frame(e,rgba)` | Main only. Accepts `4*w*h` tightly packed RGBA8 bytes in top-down order. Ignores alpha. |
| `video_hevc_yuv(e,yuv)` | Main only. Accepts `3*w*h/2` bytes of planar 8-bit Y, Cb and Cr. |
| `video_hevc10_yuv(e,yuv420p10le)` | Main 10 only. Accepts `3*w*h` bytes of planar 10-bit Y, Cb and Cr in little-endian 16-bit words. |
| `video_hevc_size(e)`, `video_hevc_is_key(e)` | Byte length and IDR flag for the last successful packet. Both are zero before encoding or after a frame error. |
| `video_hevc_write_annexb(e,fd)` | Writes the current access unit to an open descriptor. Repeats VPS, SPS and PPS before every IDR. Returns one on success and preserves the borrowed packet. |
| `video_hevc_qp(e,qp)` | Sets the QP for subsequent pictures. The last packet and reference chain remain valid. |
| `video_hevc_set_threads(e,limit)` | Sets an inclusive worker ceiling from 1 to 12. Zero restores automatic selection. |
| `video_hevc_close(e)` | Releases encoder storage and returns zero. |

Each frame call returns one borrowed MP4 sample or zero on failure. Each
sample contains one slice NAL. Main 10 IDRs also carry a prefix SEI NAL
before the slice. Each NAL has its own four-byte big-endian length that
excludes the length field. The pointer remains valid until the next frame
call or close. Copy the sample before queueing it for later use.
The configuration and samples can be passed directly to an `hvc1` muxer.
For Annex B, call the descriptor writer after each frame instead. The
caller owns the descriptor.

Setters return one on success. Change settings only between frame calls.
An invalid setting leaves the old one in place. A failed frame invalidates
the packet and prevents further encoding on that handle. Close it once.

## HDR10 input and metadata

Supply top-down `yuv420p10le` with BT.2020 primaries, the SMPTE ST 2084
(PQ) transfer function and the BT.2020 non-constant luminance matrix.
Each plane is tightly packed. Y begins at byte zero, Cb at `2*w*h` and
Cr at `5*w*h/2`. Chroma samples are centred on each 2×2 luma footprint.
Use code values 64–940 for nominal luma and 64–960 for nominal chroma,
with neutral chroma at 512. The encoder allows headroom and footroom
within 0–1023. Nonzero upper six bits in a word or a frame call for the
wrong profile cause a frame error. Convert P010 surfaces to this planar,
low-bit-aligned layout before encoding.

```flex
import "libs/video/hevc_encode.flex";

// Write a single 1920x1080 HDR10 picture to an open file.
fn encode_hdr10(fd,yuv420p10le) {
    let e=video_hevc10_open(1920,1080,24000,1001,24,18);
    if !e {return 0;}
    let ok=video_hevc10_yuv(e,yuv420p10le) && video_hevc_write_annexb(e,fd);
    video_hevc_close(e);
    return ok;
}
```

The VPS, SPS and hvcC identify Main 10. The SPS VUI signals limited
range and H.273 colour codes 9, 16, 9. Every IDR repeats the mastering
display and content light messages in one prefix SEI, including in an
MP4 sample. The mastering display uses P3 primaries, a D65 white point
and 0.005–1,000 cd/m² luminance. MaxCLL and MaxFALL are fixed at 1,000
and 400 cd/m². These are mastering assumptions. The encoder does not
measure the clip or apply a transfer function to the input words.

## Input and limits

- Use even dimensions from 2 through 16,384. The encoder extends edge
  samples to multiples of eight and crops with the SPS conformance window.
  The padded picture can contain at most 16,777,216 luma samples.
- Main uses limited-range BT.709 with centred chroma. The RGBA converter
  averages each 2×2 footprint before rounding the chroma values. Planar
  input is already in that colour space. Both profiles expect top-down
  planes without row padding, with half-width, half-height Cb and Cr.
- The positive rate and scale are bounded by 2,147,483,647 and
  4,294,967,295 respectively. The signalled main-tier level, from 3 to
  6.2, accounts for padded dimensions, per-axis limits and luma throughput.
  The encoder rejects combinations beyond those limits.
- The IDR interval ranges from 1 through 1,000,000 pictures. An interval
  of one produces an all-intra stream. P pictures reference only their
  immediate predecessor. Decode order is display order.
- QP ranges from 0 through 51. Lower QP usually improves fidelity and
  increases packet size. QP 0 can still lose information. The packet
  encoder uses constant QP until a caller changes it, with no internal
  bitrate or buffer model. [Export sessions](export.md) can adjust QP
  for a target bitrate and raise the final level of regular MP4 files and
  replays using actual packet sizes. High-entropy input can still exceed
  profile limits. Packets are capped at 64 MiB.

## Coding tools

The encoder tests 32×32, 16×16 and 8×8 coding blocks. For each tested
split it compares squared reconstruction error and the actual CABAC
renormalization shifts of the alternatives. Each branch has private
arithmetic state, probability models and pending bytes. The winning
reconstruction supplies the next block's prediction borders.

Intra prediction searches planar, DC and angular modes. The chroma search
evaluates the derived mode and four explicit choices. Inter prediction
tests merge and skip, spatial motion-vector predictors and explicit
differences with integer search and quarter-luma-sample refinement.
Chroma uses the corresponding eighth-sample motion. A collocated vector
can seed the search. All transmitted predictors are spatial.

One full-size prediction unit per coding block uses integer cosine
transforms from 4×4 through 32×32. The 4×4 transforms are chroma only.
The encoder quantizes the prediction residual, codes significant groups,
levels and signs with HEVC CABAC, and reconstructs the quantized result.
The in-loop deblocking filter finishes before the picture becomes a
reference. Main 10 keeps the original sample precision for motion search,
prediction, distortion and reconstruction. There are no B pictures,
lookahead, SAO, tiles, PCM, transform skip, lossless bypass or hardware
acceleration.

Pictures with at least six CTU columns, two rows and 80 CTUs total use
wavefront parallel processing (WPP). The second CTU of a row passes its
CABAC contexts to the next row. Entry-point offsets count escaped bytes.
The same substreams are written with one thread or several. Native
workers respect CPU affinity and the configured ceiling. Small pictures
and systems without native thread support run serially.

## Verification

Run the native checks from the repository root. They compare the filtered
coded planes, motion map and block metadata against a separate native
decode, including cropped edges. They also cover arithmetic coding, output
bounds, QP changes, POC wrap, thread-count changes, colour and motion.

```sh
mkdir -p build/video/hevc-dev
build/video/rdna/flexscript tests/video/hevc_encode.flex -o build/video/hevc-dev/hevc_encode
build/video/hevc-dev/hevc_encode
build/video/rdna/flexscript tests/video/hevc10.flex -o build/video/hevc-dev/hevc10
build/video/hevc-dev/hevc10
```

The optional interoperability suite uses FFmpeg and ffprobe as independent
decoders and metadata readers. It checks exact YUV agreement, IDR restart,
wavefront substreams, variable QP, moving textures, compression and PSNR.
The Main 10 suite verifies the colour description, both HDR10 messages
and exact preservation of moving stripes that differ only in the two
lowest bits of each plane at QP 0.

```sh
python3 tests/video/hevc_encode.py build/video/hevc-dev
python3 tests/video/hevc10.py build/video/hevc-dev
```
