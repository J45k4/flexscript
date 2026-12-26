# Native AV1 decoding

[av1_decode.flex](av1_decode.flex) decodes progressive AV1 Main pictures on
the CPU in Flexscript. It covers the bitstreams produced by the
[native recorder](av1-encoding.md) and a subset of other AV1 encoders.
The decoder has no external codec, process or GPU dependency.
For playback on an RDNA texture, the optional [VCN backend](vcn.md#play-av1-on-a-mesh)
shares this sequence, frame header and tile parser with the software decoder.

## Reading pictures

```flex
import "libs/video/av1_decode.flex";

// Copy a borrowed picture into an application-owned output buffer.
fn copy_picture(decoder,packet,n,dst,w,h) {
    let yuv=video_av1_decode(decoder,packet,n);
    if !yuv {return 0;}
    bytes_copy(dst,yuv,w*h*3/2);
    return w*h*3/2;
}
```

| Call | Result |
| --- | --- |
| `video_av1_decoder_open(config,n,w,h)` | A decoder handle, or zero on an invalid or unsupported configuration or allocation failure. Copies all `n` configuration bytes. |
| `video_av1_decode(d,p,n)` | A borrowed pointer to one decoded 8-bit 4:2:0 picture, or zero on error. |
| `video_av1_full_range(d)` | One for full range or zero for limited range. |
| `video_av1_matrix(d)` | Matrix coefficients code for BT.709 (1), unspecified (2), BT.601 (5 or 6) or BT.2020 NCL (9). |
| `video_av1_primaries(d)`, `video_av1_transfer(d)` | Colour primary and transfer characteristic codes. |
| `video_av1_decoder_close(d)` | Releases decoder storage and returns zero. Accepts a zero handle. |

Open one decoder per sequence. Use it serially and close it once. Separate
handles own separate reference pictures, entropy models and working buffers.
Supply readable input for the exact byte counts given to the API. Input
can be discarded after each call.

The output has `w*h` luma bytes followed by `w*h/4` Cb bytes and
`w*h/4` Cr bytes. Each plane is top-down with no padding. Copy the
picture before the next decode or close. The returned picture is separate
from the reference pictures used for motion compensation.

## Input and recovery

Pass the `av1C` payload, starting with the four configuration bytes of the
AV1CodecConfigurationRecord followed by a size-delimited sequence header
OBU. Each subsequent decode call consumes one complete `av01` MP4 sample
in low-overhead OBU format. Omit outer MP4 sizes, container headers and
IVF timestamps. A temporal delimiter is optional. When repeated in a
sample, the sequence header payload must match the configured header.
The last OBU of a sample may omit its size. Both a complete frame OBU and
a frame header with ordered tile groups are supported. Padding and
metadata are skipped after checking their framing.

Begin at a shown keyframe and submit complete samples in decode order.
Each sample contains zero or more hidden pictures followed by exactly
one display. That display can be a newly decoded picture or a frame
header with `show_existing_frame` set. The latter selects a showable
reference by its three-bit index and needs no tile data. Showing a
hidden keyframe consumes its display permission and refreshes all eight
indexes. Each call returns just the displayed picture. There is no flush
call. For random access, start at a sample whose first picture is a
shown keyframe. Use a new handle when changing sequences.

Hidden pictures can supply pixels, motion candidates and entropy models
to later pictures in the same sample. The decoder keeps the original
eight references intact until the whole sample validates. It allocates
extra storage on demand for up to eight additional pictures and their
snapshots. A failed call restores the original reference map, order
hints and frame ID, even after a complete hidden picture or a malformed
trailing OBU.
The borrowed output buffer can be reused during any decode attempt.
Retry the original sample if available, or resume at a shown keyframe
after a missing or corrupt reference. The decoder checks bit and byte
limits, tile order and termination, and required references. It does
not authenticate data. A damaged payload can still represent a valid,
different picture.

## Supported bitstreams

- Main profile, 8-bit, three planes with 4:2:0 sampling. Supported SDR
  descriptions include BT.709, BT.601 and BT.2020 NCL. Full and limited
  range samples are returned as coded. There is no colour conversion.
- Even dimensions from 2 through 16,384, at most 16,777,216 visible luma
  samples. Coded, maximum and render dimensions must match. The
  configuration is limited to 1 MiB and a temporal unit to 64 MiB.
- A single operating point without spatial or temporal layers. Reduced
  still-picture headers, keyframes, intra-only, inter and switch pictures,
  hidden references and `show_existing_frame`, explicit or short
  reference signaling, order hints and primary-reference CDFs. A switch
  picture uses the old references and refreshes all slots. Seeking still
  requires a shown keyframe. Error-resilient streams may supply frame
  IDs. The decoder checks their progression, wraparound, reference
  deltas and the ID of an existing picture before displaying it.
  The decoder accepts up to 64 tile rows, 64 tile columns and 512 tiles
  per picture.
- 64×64 and 128×128 superblocks, uniform and explicit tile layouts,
  rectangular and split partitions, adaptive range coding, per-superblock
  quantizer and filter deltas, [segmentation](av1_dec_segment.flex) with
  per-reference maps, selected or largest transforms, square and rectangular
  DCT, ADST, flipped ADST, identity and the lossless 4×4 Walsh-Hadamard
  transform.
- DC, horizontal, vertical, directional, smooth, Paeth, filter intra,
  chroma from luma, palette prediction and intra block copy.
- Spatial and temporal motion candidates, new, nearest, near and global
  vectors, integer and subpixel interpolation, overlapped block motion
  compensation and local warping. Global models include identity,
  translation, rotation with zoom and affine transforms.
- Single and compound references, skip mode and inter-intra prediction.
  Compound blending supports averaging, distance weighting, difference
  weighting and wedge masks.
- In-loop deblocking, constrained directional enhancement (CDEF) and
  Wiener and self-guided loop restoration.

Unsupported tools include decoder model timing, dynamic sizing,
super-resolution, quantization matrices and film grain
synthesis. A sequence may enable an optional tool while particular
pictures omit it.

## Verification

Run the native self-test and the independent decoder comparison from the
repository root.

```sh
mkdir -p build/video/av1-dec
build/video/rdna/flexscript tests/video/av1_decode.flex -o build/video/av1-dec/av1_decode
build/video/av1-dec/av1_decode
build/video/rdna/flexscript tests/video/av1_encode.flex -o build/video/av1-dec/av1_encode
python3 tests/video/av1_decode.py build/video/av1-dec
```

The [native tests](../../tests/video/av1_decode.flex) embed libaom and rav1e
vectors and reference pixels or checksums from dav1d. They exercise
lossless and lossy reconstruction, palette prediction, intra block copy,
loop filters, segmented quantizers, compound and overlapped motion
prediction, local warping, self-guided restoration, reference persistence,
malformed input, recovery, split tile groups and configuration inference. The
[temporal tests](../../tests/video/av1_temporal.flex) cover hidden
pictures, repeated displays, short reference signaling, frame ID
wraparound, switch and keyframe refresh, and rollback of all eight
reference snapshots, including a failed
sample with 17 hidden pictures. The native tests need no external video
software.

The [interop test](../../tests/video/av1_decode.py) uses FFmpeg with
dav1d, libaom or both. It compares all three planes byte for byte with
each available decoder and the recorder's own reconstruction. Cases include
frame-edge padding, multiple tiles, changing quantizers, motion, predicted
global models, lossless random data and keyframe access. When the FFmpeg
libaom encoder is available, the test also uses ffprobe to read packet
boundaries from 16–64 frame `testsrc2` movies with normal encoder
lookahead. Cases cover the default speed and CPU-used settings 4 through
8. Every displayed picture is compared, including after a seek.

The [AV1 specification](https://aomediacodec.github.io/av1-spec/av1-spec.pdf)
defines the syntax, reconstruction arithmetic and numerical tables.
