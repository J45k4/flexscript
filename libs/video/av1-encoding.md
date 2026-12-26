# Native AV1 encoding

[av1_encode.flex](av1_encode.flex) encodes progressive AV1 Main pictures in
Flexscript on the CPU. Input and output are in display order. Each frame
call produces one complete `av01` MP4 sample. The encoder has no external
codec, GPU or executable dependency.

## Using the encoder

```flex
import "libs/video/av1_encode.flex";

// Copy a borrowed sample into a caller-owned buffer. A zero result
// indicates an encoding error or insufficient destination capacity.
fn encode_picture(e,rgba,dst,capacity) {
    let packet=video_av1_frame(e,rgba);
    let n=video_av1_size(e);
    if !packet || n>capacity {return 0;}
    bytes_copy(dst,packet,n);
    return n;
}
```

Open one encoder per sequence, for example
`video_av1_open(1920,1080,24000,1001,48,25)` for a 23.976 fps sequence
with a keyframe every 48 pictures. Pass the configuration to the muxer
before the first frame. Use the same handle for each successive picture
and close it once after the last sample. There are no delayed pictures.

| Call | Result |
| --- | --- |
| `video_av1_open(w,h,rate,scale,interval,qp)` | An encoder handle, or zero for invalid parameters or allocation failure. |
| `video_av1_config(e)`, `video_av1_config_size(e)` | Read-only `av1C` payload and byte count. Both are stable until close. |
| `video_av1_frame(e,rgba)` | A borrowed sample from top-down RGBA8. The input must contain `4*w*h` tightly packed bytes. Alpha is ignored. |
| `video_av1_yuv(e,yuv)` | A borrowed sample from top-down planar Y, Cb and Cr, tightly packed in that order. The input must contain `3*w*h/2` bytes. |
| `video_av1_size(e)`, `video_av1_is_key(e)` | Byte count and random-access flag for the last sample. Both are zero before the first frame and after failure. |
| `video_av1_qp(e,qp)` | Sets the next picture's quantizer. Returns one on success. A rejected setting leaves the old one in place. |
| `video_av1_close(e)` | Releases all encoder storage and returns zero. |

Copy the sample before the next frame call or close. A QP change leaves
the last sample and reference chain intact. On a frame error the pointer
and size are zero, and the handle must be closed. The raw pointer APIs
cannot infer buffer length. The caller must supply readable input for the
whole picture. Do not use a handle concurrently.

## Colour, quality and limits

- Use even dimensions from 2 through 16,384. The internal luma grid rounds
  each dimension up to a multiple of eight, with at most 16,777,216 padded
  luma samples. Only the original dimensions are displayed.
- `rate` is 1 through 2,147,483,647 and `scale` is 1 through 4,294,967,295.
  The container supplies timestamps at `rate/scale` frames per second.
  The sequence header omits timing information.
- `interval` is 1 through 1,000,000. Frame zero and every multiple of
  `interval` are shown keyframes. Use 1 for independent pictures.
- Input is 8-bit limited-range BT.709 with 4:2:0 chroma. Planar Cb and Cr
  have half the luma width and height. RGB conversion averages each 2×2
  footprint before rounding chroma. AV1 signals colour codes 1/1/1 and
  `CSP_UNKNOWN` for chroma location.
- QP 0 preserves every planar sample exactly using the reversible 4×4
  Walsh-Hadamard transform. RGBA conversion still discards alpha and
  subsamples chroma. QPs 1 through 51 trade quality for smaller packets.
  With `k = qp - 1`, the AV1 base quantizer is
  `1 + 3*k + floor(k*k/25)`. Use a midrange value such as 22–30 to start.
- Encoding is single-threaded and bounded to 64 MiB per sample. This is a
  constant-quality interface. It makes no bitrate or decoder-buffer
  guarantee. The sequence uses AV1's maximum-parameters level index 31.
  A device requiring a particular numbered level may reject it.

## Bitstream and prediction

The configuration contains a four-byte AV1CodecConfigurationRecord header
followed by a size-delimited sequence header OBU. Key samples repeat that
OBU and then contain a frame OBU. Inter samples contain one frame OBU.
Each OBU has a minimal unsigned LEB128 size. Samples omit temporal
delimiters and outer length prefixes. For a raw low-overhead OBU stream,
prepend the bytes `12 00` in hexadecimal to each sample.

The encoder partitions 64×64 superblocks into square blocks. Unchanged
regions at the same QP can reuse the previous reconstruction in 8×8,
16×16, 32×32 or 64×64 skipped blocks. Changed blocks choose spatial DC
prediction or a single LAST reference. A sparse pan search, neighbouring
motion vectors and local diamond refinement select integer luma motion.
When an even pan of up to 12 pixels per axis exactly matches a majority
of 8×8 source blocks, including chroma, the encoder signals a global
LAST translation and merges matching blocks into larger skipped regions.
Other pictures use an identity global model. NEARESTMV and NEWMV reuse
or refine the first spatial predictor. Bilinear chroma prediction handles
odd luma displacements. Shown inter frames refresh reference slot zero.

Lossy blocks use an 8×8 luma DCT and two 4×4 chroma DCTs. Quantized
coefficients are reconstructed locally using the AV1 inverse rotations
and rounding rules. Each uniform tile has its own adaptive range coder.
Probability models start from the [standard default tables](av1_tables.flex)
on each tile. There is no cross-frame CDF dependency. The stream omits
segmentation, compound prediction, loop filters, restoration, super-resolution,
film grain and frame reordering.

## Verification

Run the following from the repository root with the native compiler.
The first test uses the [Flexscript decoder](av1_decode.flex). The Python
test uses FFmpeg and ffprobe for independent verification, checking both
dav1d and libaom when available.

```sh
mkdir -p build/video/av1-enc
build/video/rdna/flexscript tests/video/av1_encode.flex -o build/video/av1-enc/av1_encode
build/video/av1-enc/av1_encode
python3 tests/video/av1_encode.py build/video/av1-enc
```

Tests cover range-coder carry and termination, input and buffer errors,
arbitrary noise, every QP, frame-edge padding, multiple tiles, translated
textures, repeated pictures, changes confined to chroma, random access
and byte-for-byte reconstruction. The [AV1 specification](https://aomediacodec.github.io/av1-spec/av1-spec.pdf)
defines the syntax, transforms, entropy coding and normative tables.
