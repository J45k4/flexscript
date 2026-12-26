# Native image and movie tools

Build from the repository root on Linux x86-64. The default build produces
three freestanding executables. The two optional GPU tools use ROCr/HSA on
a `gfx1201` Radeon. All use the [Flexscript image library](../../libs/image/README.md).

```sh
examples/image/build.sh
build/image/fleximage --help
```

By default the script looks for `build/orbit/flexscript`, then `flexscript`
on PATH. Set `FLEXSCRIPT` to point to a particular compiler. Pass an output
directory to the script to override `build/image`.

## Still images

[fleximage](../../scripts/fleximage.flex) detects the input format from the
bytes and applies EXIF orientation. It executes operations from left to
right. Coordinates start at (0,0) in the top left of the current image.

```sh
tool=build/image/fleximage
photo=tests/image/restore-data/chelsea.png

# Learn a mask from a box around the eye and preserve its alpha in WebP.
"$tool" "$photo" build/image/eye-mask.png --segment 22 19 89 79
"$tool" "$photo" build/image/eye.webp --mask build/image/eye-mask.png
"$tool" "$photo" build/image/eye.png --cutout 22 19 89 79

# Restore detail, then detect boundaries.
"$tool" "$photo" build/image/detail.png --denoise 18 --super --sharpen 40
"$tool" build/image/detail.png build/image/edges.png --canny 35 90

# Fit a JPEG preview or supply a row-major correlation kernel.
"$tool" "$photo" build/image/thumb.jpg --fit 96 --quality 85
"$tool" "$photo" build/image/sharp.png --convolve 3 1 0  0 -1 0  -1 5 -1  0 -1 0
```

The suffix chooses the output. PNG is lossless. JPEG uses quality 1–100
(default 90) and drops alpha. WebP defaults to lossless quality 0. Use
`--quality 1` through `--quality 100` for lossy WebP. Saving replaces the
destination atomically after encoding succeeds, including in-place edits.
Only the default PNG image or first composited WebP canvas is read.

Use `--scribbles LABELS.png` to [learn a mask from strokes](../../libs/image/segment.md).
White marks foreground, black marks background and transparent pixels are
unlabeled. See [filters](../../libs/image/filters.md) for kernel sizes,
radii, thresholds and other parameter ranges.

### Filter a still on the Radeon

```sh
RDNA=1 examples/image/build.sh
build/image/fleximage-rdna build/image/rdna tests/image/restore-data/chelsea.png \
    build/image/detail-rdna.png --denoise 18 --super --sharpen 40
build/image/fleximage-rdna --help
```

[fleximage-rdna](../../scripts/fleximage-rdna.flex) takes a trusted kernel
directory before the input and output names. It accepts the same spatial
filters, masks, geometry, restoration and quality options as `fleximage`.
The CPU decodes and orients each input file. The tool uploads each input
once, keeps intermediate images in VRAM and downloads the finished image
for encoding. All working sizes must fit the [RDNA limits](../../libs/image/rdna.md).
Use `fleximage` for segmentation, measurements, tracking and interpolation.

## Measurements and motion

Analysis commands write JSON, one record per result. Commands reporting
multiple objects can produce no lines. Diagnostics go to stderr.

```sh
"$tool" info "$photo"
"$tool" features "$photo"
"$tool" contours build/image/eye-mask.png 128 8
"$tool" lines build/image/edges.png 128 12 6
```

For two successive images of the same size, use the commands below.
`track` takes any number of subsequent images in display order.

```sh
"$tool" match first.png next.png
"$tool" flow first.png next.png 64 54
"$tool" track first.png 22 19 89 79 next.png third.png
"$tool" first.png middle.png --interpolate next.png 32768
```

- `info` reports dimensions, alpha, Otsu level, feature count and a
  256-bin luma histogram. `features` reports positions, scores and Q15
  orientation vectors. `contours` accepts connectivity 4 or 8. Its last
  field contains the ordered vertices. `lines` lists Hough peaks.
- `match` reports [feature matches and a similarity transform](../../libs/image/features.md).
  Check the inlier count. `track` reports the latest upper-left corner,
  confidence and loss flag for each subsequent frame.
- `flow` reports displacement and confidence at one point. Divide Q16
  fields by 65536 for pixels. A cut has no reliable displacement.
  `--interpolate` takes time 0–65536. Use 32768 for a midpoint.

## Inspect a frame pair

```sh
build/image/inspect source.mp4 5 build/image/pair 2
```

[inspect.flex](inspect.flex) reads frames 5 and 7 in this example. Frame
indices start at zero. The optional final argument is the gap in frames,
default 1. The output directory receives six PNGs. `first.png` and
`next.png` are the endpoints. `middle.png` estimates the frame halfway
between them, without looking at any intervening picture. `edges.png`
contains Canny edges, `features.png` marks Shi–Tomasi corners and
`flow.png` shows sufficiently confident motion vectors over the first
frame. Each dot marks the end of one displacement in pixels.

Import [video-read.flex](../../libs/image/video-read.flex) to use
`image_video_read(c,r)` with an open `video_open` reader. It advances one
picture in display order and returns a new owned RGBA image, including
alpha from QuickTime Animation. It returns zero at end of input or on
failure. Use `video_frames(r)` to bound the reads. The image survives
subsequent reads, seeking and closing the reader. Release with `image_free`.

## Movies

### CPU interpolation and stabilization

```sh
# Double the frame rate, keeping the duration and audio.
build/image/enhance source.mp4 smooth.mp4 2
# Stabilize with an eight-frame smoothing period and 5% crop per edge.
build/image/enhance source.mp4 stable.mp4 1 8 50
```

[enhance.flex](enhance.flex) calls
[`image_video_enhance(c,input,output,factor,smoothing,crop)`](../../libs/image/video.flex).
The defaults are 2, 1 and 0. The output has `factor` times as many frames
(1–8) on a constant rational clock spanning the original video duration.
Presentation timestamps place each sample between the correct display
frames, including variable-rate input. The final exposure is held until
the end. Hard cuts switch to the nearest source frame. One bidirectional
flow field is reused for all intermediate times in a pair.

[Stabilization](../../libs/image/motion.md) runs before interpolation.
Smoothing 1 passes camera motion through. Larger periods up to 240 reduce
jitter and can lag a deliberate pan. Crop is 0–200 parts per thousand on
each edge, resampled to the input dimensions. With very fast motion or
occlusion, inspect interpolated details for artifacts.

### GPU texture filtering and 2× reconstruction

```sh
RDNA=1 examples/image/build.sh
build/image/texture build/image/rdna source.mp4 detail.mp4 10 20 2
```

[texture.flex](texture.flex) opens HSA, calls
[`image_video_rdna(c,input,output,dir,denoise,sharpen,scale)`](../../libs/image/video-rdna.flex)
and closes HSA. The arguments after the file names are denoise strength
0–100 (default 20), sharpen amount 0–256 (default 32) and size multiplier
1 or 2 (default 1). The order is denoise, optional 2× reconstruction, then
sharpen. This path requires constant frame rate and preserves frame count.
Both working sizes must fit the [RDNA limits](../../libs/image/rdna.md).
The build places both video and image kernels in the same directory.

The image passes borrow each decoded RGBA8 texture and submit the result
to the RDNA H.264 encoder without a full-frame RGBA download between
those stages. Codec work also runs on the host. See the [texture API](../../libs/image/rdna.md#video-and-renderer-integration)
to filter frames in a game or feed a scene material.

### Interpolate and upscale in one export

```sh
# Double the resolution and frame rate without encoding an intermediate movie.
build/image/texture build/image/rdna source.mp4 smooth-detail.mp4 10 20 2 2
# Also stabilize with an eight-frame smoothing period and 5% crop per edge.
build/image/texture build/image/rdna source.mp4 stable-detail.mp4 10 20 2 2 8 50
```

Supplying the rate multiplier after the size multiplier selects
[`image_video_enhance_rdna(c,input,output,dir,denoise,sharpen,scale,factor,smoothing,crop)`](../../libs/image/video-rdna.flex).
It uses the CPU reader, stabilization and optical flow with the timing rules
of `enhance`, including variable-rate input. Each output sample is uploaded
once. The Radeon applies the spatial filters and feeds the H.264 encoder
directly. A rate multiplier of 1 enables stabilization or constant-rate
conversion without increasing the frame count. Omit the rate multiplier
to use the original decoded GPU textures.

### Output and failure handling

Both tools write an SDR H.264 MP4 with even dimensions, at most 1,000,000
output frames and a rate the [encoder](../../libs/video/README.md#native-h264-export)
can represent. HDR10 input passes through the SDR display conversion.
Use files supported by the [native reader](../../libs/video/README.md#opening-an-mp4).
The first audio track, when present, must be supported mono or stereo
AAC-LC. The tools [copy its compressed packets](../../libs/video/export.md#copying-an-existing-aac-track)
with the audio edit and priming information. Additional tracks, subtitles
and container metadata are omitted.

The library calls return 1 for a published file or 0 on failure. Read
`image_error(c)` for the diagnostic. An unsupported input, failed frame or
failed finalization leaves the previous destination in place.
