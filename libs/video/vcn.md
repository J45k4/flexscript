# AMD VCN recording and playback

[VCN](vcn.flex) uses the AMD GPU's fixed-function video encoder. The
Flexscript driver submits AVC, HEVC or AV1 pictures to VA-API and returns an
access unit to the same [export session](export.md) used by CPU and
[RDNA compute](rdna-encode.md) encoders. Audio, bitrate feedback, streaming,
MP4 writing and replay work the same way for all three.

## Play AV1 on a mesh

The [fixed-function AV1 decoder](vcn_decode.flex) reads MP4 and IVF movies
and [live fragmented MP4](streaming.md#live-rdna-textures).
The [native AV1 parser](av1-decoding.md) identifies
tile payloads, tracks hidden pictures and resolves repeat displays.
VCN reconstructs the pictures into a pool of nine linear NV12 surfaces
shared with HSA through DRM PRIME. The [texture kernel](rdna/texture.flex)
reads the selected surface after its completion fence and writes one
stable RGBA8 or scene-linear Q12 texture. The CPU never downloads the pixels.

```sh
dir=build/video/rdna
examples/video/build.sh "$dir"
"$dir/bench" "$dir" av1.mp4 --vcn
"$dir/screen" "$dir" av1.mp4 build/video/screen.mp4 0 24 film \
    --decoder vcn --encoder vcn
```

This example path-traces a screen showing the selected 24 pictures and
records the viewport as H.264. Both the video texture and the viewport
stay in GPU memory. Compressed input and output packets pass through
the host. Omit `film` to rasterize the scene.

In a game, open the HSA session and reader as in the
[texture example](README.md#rdna-video-textures) and select the mode explicitly.

```flex
let g=video_rdna_create(r,dir,VIDEO_RDNA_LINEAR,VIDEO_DECODE_VCN,0,0);
```

Use the usual `video_rdna_next`, `video_rdna_bind` and `video_rdna_seek`
calls. Starting mid-GOP or switching between CPU and device reads replays
from the preceding key to rebuild references. This cost occurs on demand.
Close the texture before closing the reader or HSA.

This mode needs the gfx1201 HSA session, `texture.hsaco` and a matching AMD
render node with VA-API AV1 Main decode and linear DMA-BUF import. The
driver must support both the visible dimensions and padded surface height.
It accepts the native 8-bit 4:2:0 subset with one display per sample.
Additional MP4 composition reordering is excluded. On live input, attach
the texture before the first picture and keep it for the entire stream.
An unsupported configuration fails to open. After a decode error, seek
to a valid key in a file or restart a live stream. Automatic mode keeps
software AV1.
The [hardware suite](../../tests/video/rdna.sh) checks raw NV12, packed
and linear output, seeking, CPU handover, live sound and the movie
rendered on a mesh.

## Record from a game

On a Linux x86-64 machine with a supported Radeon and VA-API encode
driver, build the Orbit game and run a complete automated flight.

```sh
examples/orbit/build.sh build/orbit game
build/orbit/game --replay --ticks 2 --width 1920 --height 1080 \
    --clean --sound --encoder vcn --codec high --async 4 --bitrate 30000000 \
    --keyint 30 --capture build/orbit/Flight.mp4 \
    --instant-replay build/orbit/Last-gates.mp4 --replay-frames 180
```

The game supplies live stereo effects with `--sound`. With a live
window use `--capture-clean` to keep the HUD visible while
recording just the camera. The renderer can write into a queued device
slot. For SDR, a small [RDNA kernel](rdna/vcn_nv12.flex) converts RGBA8
to limited-range BT.709 NV12 in VRAM. For [HDR10](hdr10.md),
[`vcn_p010.flex`](rdna/vcn_p010.flex) converts linear Q12 light to
10-bit BT.2020 PQ in P010. A DRM PRIME 2 DMA-BUF
shares this allocation with the video engine for the entire recording.
Only compressed packets need to return to the CPU for muxing. The worker
waits for the previous read to finish before reusing that surface. When a
slot is unavailable, Orbit can render into its own surface and submit a
device copy. A software display or HUD can require its own readback.

The host-input path also works without ROCr or Flexscript GPU kernels.
Build the full CLI and pipe packed RGBA8 or planar YUV into it.

```sh
build/orbit/flexscript scripts/flexvideo.flex -o build/orbit/flexvideo
build/orbit/flexvideo encode --encoder vcn --width 1920 --height 1080 \
    --fps 60 --codec h264 --input yuv420p --output camera.mp4 < camera.yuv
```

## Device and session lifetime

Import [vcn.flex](vcn.flex) alongside [video.flex](../video.flex). The
device belongs to the caller. Use a zero path for automatic selection or
a render node such as `"/dev/dri/renderD128"`. The CLI equivalent is
`--device /dev/dri/renderD128`. Pass zero for `dir` to accept host memory
only. For GPU input, open HSA first and pass the kernel directory.

```flex
import "libs/video.flex";
import "libs/video/vcn.flex";

// The caller owns an open HSA session and a completed RGBA8 texture.
fn save_surface(dir,path,tex,w,h) {
    let device=video_vcn_open(0,dir);
    if !device {return 0;}
    let x=video_export_open(video_encoder_vcn(),device,VIDEO_HIGH,w,h,60,1,60,1,22,0);
    let ok=x && video_export_surface_type(x)==VIDEO_SURFACE_HSA_RGBA8 &&
           video_export_file(x,path,0) && video_export_surface(x,tex,w*h*4);
    if ok {ok=video_export_close(x);}else {video_export_abort(x);}
    video_vcn_close(device);
    return ok;
}
```

`video_vcn_vendor(device)` returns a borrowed VA vendor string. Query
`video_encoder_caps(video_encoder_vcn(),device,codec)` for supported
inputs. For a renderer queue, use [the async API](async.md) and borrow a
target with `video_async_target_wait(a)`. Join the queue, close or abort
the export, close the device, then release HSA. A request for an unavailable
driver or format fails during setup. There is no implicit software fallback.

## Requirements and limits

- The [device probe](vcn_device.flex) loads the system `libva-drm.so.2`
  and requires VA-API 1.x on an accessible AMDGPU render node. It checks
  the DRM driver, profile, encode entry point, surface format, per-picture
  QP and packed-header capabilities. No codec subprocess or C wrapper is
  involved. The static CLI remains independent of VA-API.
- Device input additionally needs ROCr, gfx1201, `vcn_nv12.hsaco` and
  DMA-BUF import. Ship `vcn_p010.hsaco` as well for direct HDR10.
  The HSA agent and DRM device must match by PCI address.
  The host path uses a mapped VA image with the driver's pitches.
- Use even dimensions, one reference and zero B pictures. The visible
  size is preserved. The encoder pads to the coded grid below. The profile,
  driver and a limit of 4096 per coded dimension constrain the size.
  Small pictures may be rejected by the driver.
- `--qp` supplies the picture quantizer. `--bitrate` uses Flexscript's
  average-rate controller. Throughput and latency depend on the scene,
  competing workloads, driver and queue depth.

| Codec | CLI | Host input | HSA target | Coded alignment |
| --- | --- | --- | --- | --- |
| [AVC Constrained Baseline or High](vcn_h264.flex) | `h264` or `high` | RGBA8 or YUV420p8 | `VIDEO_SURFACE_HSA_RGBA8` | 16 × 16 |
| [HEVC Main](vcn_hevc.flex) | `hevc` | RGBA8 or YUV420p8 | `VIDEO_SURFACE_HSA_RGBA8` | 64 × 16 |
| [HEVC Main 10](hdr10.md) | `hevc10` | YUV420p10le | `VIDEO_SURFACE_HSA_SCENE` | 64 × 16 |
| [AV1 Main](vcn_av1.flex) | `av1` | RGBA8 or YUV420p8 | `VIDEO_SURFACE_HSA_RGBA8` | 64 × 64 |

VCN AV1 QP 0 and 1 both map to quantizer index 1. For lossless planar
input, use [CPU AV1](av1-encoding.md) with fixed QP 0. Both AV1 paths
write shown frames and signal maximum parameters, level index 31.

Run `VCN=1 tests/video/rdna.sh` on a compatible machine. Set `VCN_DEVICE`
to select a node. The tests compare host, direct and mixed queued inputs
for all five profiles, check a non-aligned crop and validate decoded
pictures and rollback on failure. Run `VCN=1 tests/orbit/run.sh` to
compare scene-linear camera surfaces against host input on both renderers.
[The game benchmark](../../scripts/bench-video-game.flex)
accepts `--encoder vcn --codec high` with the same timing and replay
options as the [RDNA run](rdna-encode.md#sustained-game-capture).
