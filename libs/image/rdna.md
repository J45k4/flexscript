# Processing textures on AMD RDNA

Import [rdna.flex](rdna.flex) separately from the CPU image library. The
host and [twelve compute kernels](rdna/) are Flexscript. The kernels target
AMD RDNA 4 `gfx1201` on Linux x86-64 and use the renderer's ROCr/HSA
runtime. CPU images and the standalone CPU tools have no HSA dependency.

From the repository root, build the image kernels or build the complete
[video example](../../examples/image/README.md#movies).

```sh
libs/image/rdna/build.sh build/image/rdna
RDNA=1 examples/image/build.sh
```

Set `FLEXSCRIPT` to choose another compiler. Pass the directory containing
all the `im_*.hsaco` files to `image_rdna_open`. Use a trusted directory
because HSA executes the code objects.

The [still image command](../../examples/image/README.md#filter-a-still-on-the-radeon)
accepts a list of filters and downloads only the final result for saving.

## A filter chain on an existing texture

```flex
import "libs/image/rdna.flex";

// g is a session for this frame size. src and dst are device addresses.
fn clean_texture(g,src,dst,bytes) {
    return image_rdna_bind(g,src,bytes,0) &&
           image_rdna_denoise(g,20) &&
           image_rdna_unsharp_mask(g,2,96,6) &&
           image_rdna_copy(g,dst,bytes);
}
```

1. Call `hsa_open()` once if the application has no active HSA session.
   Serialize access and finish any outstanding asynchronous dispatch with
   `hsa_wait()` before entering the image library. The image passes are
   synchronous.
2. Create `g=image_rdna_open(dir,w,h)` once per working size. Each axis is
   1–16384 pixels and the product is at most 16,777,216. A newly opened
   session has no current image. An unsupported device, missing kernel or
   allocation failure gives zero.
3. Bind or upload a frame. Calls that transform the current image return 1
   on success and 0 on failure. Check every return. A failed multi-pass
   operation can leave an intermediate result. Bind or upload the next
   input before resuming.
4. Consume the result with `image_rdna_pixels(g)` directly, or copy it to a
   stable texture. Reuse the session for the next frame.
5. Finish consumers and release each session with `image_rdna_close(g)`
   before the application calls `hsa_close()`. A session frees only its own
   GPU storage and modules.

### Buffers and lifetime

The standard plane is tightly packed top-down straight RGBA8. Pass a
4-byte-aligned GPU-readable address and at least `4*w*h` bytes. Set
`alpha=1` for varying coverage and `alpha=0` for opaque pixels with A=255.
No API can verify that the supplied address actually maps this much device
memory. Keep borrowed inputs separate from writable outputs.

| Call | Effect |
| --- | --- |
| `image_rdna_width(g)`, `image_rdna_height(g)`, `image_rdna_bytes(g)` | Session dimensions and RGBA8 byte count. |
| `image_rdna_bind(g,texture,bytes,alpha)` | Borrow an existing texture without copying it. Filters leave the borrowed pixels untouched. |
| `image_rdna_upload(g,i)` | Copy a same-size owned CPU image into one of the work planes. The caller retains the image. |
| `image_rdna_pixels(g)` | Borrow the current device address, or zero before the first input. Never dereference it on the CPU. |
| `image_rdna_copy(g,dst,bytes)` | Copy the current image to writable device storage. Identical addresses are allowed. Partial overlaps are rejected. |
| `image_rdna_read(c,g)` | Explicitly download an owned CPU image. Check `image_error(c)` on failure and use `image_free` on success. |

An identity operation such as denoising with strength zero can leave a
borrowed input current. Keep the producer's texture alive and unchanged
until the session has consumed it. A pass that writes a result switches
between two owned RGBA8 planes. Treat the returned pointer as valid only
until the next mutation or close. Finish any external GPU work that reads
this storage before allowing its reuse.

## Operations

The [CPU filter guide](filters.md) defines the same kernel order, channel
constants, rounding, ranges, border behavior and morphology operations.
The image stays in VRAM throughout these passes.

| Operation | Calls |
| --- | --- |
| Tone and threshold | `image_rdna_grayscale(g)`, `image_rdna_threshold(g,level)`, `image_rdna_adaptive_threshold(g,radius,offset)`, `image_rdna_otsu(g)`, `image_rdna_equalize(g)` |
| Detail | `image_rdna_convolve(g,kernel,side,divisor,bias)`, `image_rdna_sharpen(g,amount)`, `image_rdna_unsharp_mask(g,radius,amount,threshold)` |
| Smooth and clean | `image_rdna_gaussian(g,radius)`, `image_rdna_box_blur(g,radius)`, `image_rdna_median(g,radius)`, `image_rdna_bilateral(g,radius,sigma_space,sigma_color)`, `image_rdna_morphology(g,op,radius)` |
| [Edges](edges.md) | `image_rdna_sobel(g)`, `image_rdna_canny(g,low,high)` including device-side hysteresis |
| Mask | `image_rdna_apply_mask(g,mask)` takes another same-size session and updates the current alpha. |
| [Restoration](restore.md) | `image_rdna_denoise(g,strength)` for 0–100, `image_rdna_super_resolution(g,out)` for a second session twice as wide and twice as high |
| Geometry | `image_rdna_resize(g,out)` uses the destination size. `image_rdna_orient(g,out,o)` uses EXIF 1–8. Swap output dimensions for 5–8. |

Convolution reads its signed 64-bit coefficients from the host. Geometry
and restoration that target a separate session leave the source current.
The session caches the last resize plans, display lookup table and both
sets of restoration weights. A movie can alternate denoising with 2×
reconstruction without uploading coefficients again until the denoise
strength changes. Resize limits its tiled intermediate to 16 MiB. Restoration
uses at most 8 MiB of patch storage plus coefficients. Other operations
share a scratch allocation that grows on demand, up to 8 bytes per pixel
for box and adaptive filtering.

### Measurements

- `image_rdna_bins(g,channel)` returns a borrowed GPU address for 256
  64-bit counts or zero. Consume these before the next histogram,
  equalization, Otsu operation or close on this session.
- `image_rdna_histogram(g,channel,out)` copies only the 2,048-byte result
  into the caller's host buffer.
- `image_rdna_otsu_level(g)` returns the computed threshold, or −1 on
  failure. Use `image_rdna_otsu(g)` to apply it without reading it back.

## Video and renderer integration

This function takes a reader opened with `VIDEO_RDNA_RGBA8`, a matching
image session and an export session accepting RDNA RGBA8 surfaces.
`video_rdna_next` returns the decoded display-order texture, also available
as `video_rdna_texture(reader)`. Consume it before seeking or advancing.

```flex
import "libs/image/video-rdna.flex";

fn process_frame(reader,g,exporter) {
    let src=video_rdna_next(reader);
    return src && image_rdna_bind(g,src,video_rdna_bytes(reader),0) &&
           image_rdna_denoise(g,12) &&
           video_export_surface(exporter,image_rdna_pixels(g),image_rdna_bytes(g));
}
```

For a scene material, allocate a separate 8-byte-aligned linear device
texture of `8*w*h` bytes. Each pixel has four unsigned 16-bit lanes in Q12,
where 4096 represents one. Keep it disjoint from all session storage.

- `image_rdna_to_linear(g,dst,bytes)` converts sRGB8 to linear RGBA.
  Bind that stable allocation with `scene_texture(world,mat,dst,w,h)`.
  Update it between render passes. Detach with
  `scene_untexture(world,mat,dst)` before freeing it.
- `image_rdna_from_linear(g,src,bytes,alpha,gain,curve)` makes a new
  display-referred RGBA8 plane from linear light. Use `alpha=0` for a beauty
  buffer and `alpha=1` to read Q12 coverage. Unit gain is 4096. Choose
  `COMP_TONE_FILMIC`, `COMP_TONE_REINHARD` or `COMP_TONE_CLIP`.

For [interpolation and restoration in one export](../../examples/image/README.md#interpolate-and-upscale-in-one-export),
use `image_video_enhance_rdna`. This path computes motion on the CPU and
uploads each resampled image once before applying the device filters.

Run `RDNA=1 tests/image/run.sh` to compare GPU results with the CPU on
both native pipelines, exercise scene bindings and export movies from
borrowed video textures and interpolated frames. The [GPU test](../../tests/image/rdna.flex)
includes odd dimensions, single-pixel axes, transparent inputs, tiled
resizes and every possible 16-bit display input code.

## Time the same filter chain on CPU and GPU

```sh
libs/image/rdna/build.sh build/image/rdna
build/orbit/flexscript scripts/bench-image-rdna.flex -o build/image/bench-image-rdna
build/image/bench-image-rdna build/image/rdna tests/image/restore-data/chelsea.png 9
```

The [benchmark](../../scripts/bench-image-rdna.flex) applies denoise 10,
2× reconstruction and sharpen 20 to a single decoded image. Supply a
representative frame in place of the small fixture to measure movie-sized
textures. The three paths use the CPU image API, an existing GPU texture,
and CPU pixels uploaded to the GPU with the result downloaded. Device
dispatches finish before timing stops.

Each batch has two warmups followed by five timed frames. The program
rotates the order of the three paths and reports the median of the batch
averages in microseconds per frame. The final image in every batch must
match the CPU reference byte for byte. Setup, validation, file I/O, codecs
and temporal processing are outside the measured intervals.
