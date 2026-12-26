# HDR10 movies from scene light

The rasterizer and path tracer can return a scene-linear Rec.709 D65
surface before the SDR display curve. [Orbit](../../examples/orbit/README.md)
uses this surface for `--codec hevc10` in the film, game and replay director.
Exposure, lens effects and the shot's linear grade remain part of the image.
The SDR monitor and the movie can be shown and saved together.

```sh
examples/orbit/build.sh build/orbit game director
build/orbit/game --replay --ticks 5 --record build/orbit/Flight.fxrp
build/orbit/director --flight build/orbit/Flight.fxrp --highlights \
    --preset 4k --codec hevc10 --qp 18 --capture build/orbit/HDR.mp4
```

By default, the [RDNA converter](rdna/hdr10.flex) writes 10-bit luma and
chroma to CPU-readable memory for the native [HEVC Main 10 encoder](hevc-encoding.md).
With `--encoder vcn`, an [RDNA kernel](rdna/vcn_p010.flex) writes P010
directly into the [video engine's shared buffer](vcn.md). A clean headless
recording only returns compressed packets to the CPU.

## Colour and levels

The renderer stores RGB as unsigned Q12 with 4096 representing diffuse
white. A common per-pixel gain maps that white to 203 cd/m² and smoothly
compresses the brightest channel toward 1000 cd/m² at the end of the Q12
range. The pipeline changes primaries in linear light, applies SMPTE ST 2084
(PQ) to each channel and uses BT.2020 non-constant-luminance coefficients.
Chroma is averaged over 2×2 nonlinear pixels before rounding. Neutral chroma
is 512. Nominal black is 64 and 1000-nit white is 723.

The MP4 `nclx` box and HEVC VUI signal limited-range BT.2020/PQ/BT.2020 NCL
(9, 16, 9). The encoder writes mastering display and light-level SEI with
P3-D65 mastering primaries, 0.005–1000 cd/m², MaxCLL 1000 and MaxFALL 400.
These fixed capture defaults avoid a second decode during recording.

## Measured light levels

After capture, run the [native analyser](hdr10_master.flex) with the input
alone to print the measured MaxCLL and MaxFALL in cd/m² and the zero-based
first frame at each maximum. Supply a separate output path to write them
into the prefix SEI at every keyframe.

```sh
build/video/flexvideo-static master build/orbit/HDR.mp4
build/video/flexvideo-static master build/orbit/HDR.mp4 build/orbit/Final.mp4
```

The analyser decodes the final 10-bit pictures, uses nearest-neighbour
chroma, converts BT.2020 NCL to RGB and applies the PQ EOTF to the brightest
channel at each pixel. MaxCLL is the largest pixel value. MaxFALL is the
largest frame average of those values, including black bars. The reported
values can exceed the nominal mastering peak after chroma subsampling and
lossy compression. Display certification requires a separate review.

The output is a flat MP4. The writer copies the compressed picture slices,
mastering display data and optional AAC packets without re-encoding. It
accepts flat or fragmented native Main 10 movies with a constant frame rate,
no frame reordering and no extra tracks. It rejects input aliases and
publishes atomically after checking the whole movie.

In Flexscript, import [video.flex](../video.flex) and call
`video_hdr10_master(input,output,report)`. Pass zero for `output` to
measure only. On success it returns one and fills a 32-byte caller-owned
buffer with four 64-bit integers in order, MaxCLL, MaxFALL, MaxCLL frame
and MaxFALL frame.

## CPU and CLI inputs

Use [the CLI](export.md#command-line) with `--codec hevc10` and even
dimensions. The CPU converter and rendering kernel share the same fixed-point
[primary conversion, PQ and subsampling](hdr10_color.flex).

| CLI input | Converter mode | Source |
| --- | --- | --- |
| `scene-rgba64le` | `VIDEO_HDR_SCENE` | Orbit Q12 linear Rec.709, including highlights above 4096 |
| `linear-rgba64le` | `VIDEO_HDR_LINEAR` | Linear Rec.709 with 65535 at `--peak-nits`, 1–1000, default 1000 |
| `rgba` | `VIDEO_HDR_SRGB` | 8-bit sRGB with white at 203 cd/m² |
| `rgba64le` | `VIDEO_HDR_SRGB16` | 16-bit sRGB with white at 203 cd/m² |
| `yuv420p10le` | Direct encoder input | Limited-range BT.2020 NCL PQ with 10 bits in each little-endian 16-bit word |

All inputs are tightly packed and top-down. RGB alpha is ignored. The
sRGB modes cannot recover highlights clipped by an earlier SDR conversion.
For Orbit's resumable movie workflow use a separate linear negative with
`CODEC=hevc10 examples/orbit/native-film.sh all build/orbit/hdr-film`.

```sh
build/orbit/orbit --raw-scene --width 960 --height 400 --frames 24 |
    build/video/flexvideo-static encode --width 960 --height 400 --fps 24 \
        --codec hevc10 --input scene-rgba64le --output one-second.mp4
```

## Flexscript input and playback

`video_hdr10_open(w,h,mode,peak)` returns a converter. Pass zero for
`peak` except in linear normalized mode. The buffer returned by
`video_hdr10_convert(converter,rgba)` lasts until the next conversion or
`video_hdr10_close(converter)`. Submit its `3*w*h` bytes of planar Y, Cb,
Cr through `video_export_yuv10(x,yuv)` or `video_async_yuv10_wait(a,yuv)`
on a `VIDEO_HEVC10` export. Check `VIDEO_CAP_YUV10` for a custom driver.

For a `VIDEO_SURFACE_HSA_SCENE` export, borrow a target with
`video_async_target_wait(a)` and render with
`rdna_draw_linear_into(d,world,w,h,monitor,slot,8*w*h)` or
`rdna_resolve_linear_into(d,look,cut,gain,slot,8*w*h)`. A nonzero
`monitor` receives a separate RGBA8 preview in host memory. Hand the slot
back with `video_async_surface_wait(a,slot,8*w*h)`.

For GPU conversion to CPU-readable planes, call `rdna_draw_linear_surface` or
`rdna_resolve_linear_surface` and use `video_rdna_hdr10_open(dir,w,h)`,
`video_rdna_hdr10_yuv(c,texture,8*w*h)` and `video_rdna_capture_close(c)`.
Keep HSA open for the entire session. To add instruments, submit the
SDR monitor before and after the HUD using `video_rdna_hdr10_overlay(c,rgba,0)`
and `video_rdna_hdr10_overlay(c,rgba,1)`. Changed pixels use the composited
sRGB values. Unchanged pixels retain the scene highlights. Clear the overlay
with `video_rdna_hdr10_overlay(c,0,0)`. For a direct device recording
use `video_rdna_hdr10_composite(c,slot,8*w*h)` to apply the paired
overlay in place before submitting the writable slot.

The reader reports `VIDEO_HEVC`, `video_depth(r)==10` and
`video_is_hdr10(r)==1`. `video_read_yuv` preserves the coded PQ samples.
`video_read_frame` and `VIDEO_RDNA_RGBA8` produce an SDR preview with a
highlight shoulder. `VIDEO_RDNA_LINEAR` supplies scene-linear Rec.709
texture values with 4096 at 203 cd/m². These routes do not configure an
HDR desktop or monitor output.

[Native tests](../../tests/video/hdr10.flex) check PQ and reference levels.
[Interoperability tests](../../tests/video/av1_hdr_export.py) compare
the converter and analyser with a floating-point reference, inspect the
streams and check that mastering preserves picture and sound packets.
[RDNA tests](../../tests/video/rdna_hdr10.flex) check GPU and CPU agreement.
