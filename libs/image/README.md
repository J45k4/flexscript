# Images in Flexscript

`import "image";` reads, processes and writes images on Linux x86-64.
The PNG, JPEG and WebP codecs, computer vision routines and learned filters
are Flexscript source. The CPU tools run without a dynamic loader, external
codec libraries, model downloads, subprocesses or a GPU. The optional
[RDNA module](rdna.md) uses the renderer's existing HSA session.

## Try it

Run from the repository root with a local compiler. Set `FLEXSCRIPT` to
choose a compiler other than `build/orbit/flexscript` or the one on PATH.

```sh
examples/image/build.sh
photo=tests/image/restore-data/chelsea.png
build/image/fleximage "$photo" build/image/eye.webp --cutout 22 19 89 79
build/image/fleximage "$photo" build/image/large.png --denoise 15 --super
build/image/fleximage "$photo" build/image/edges.png --canny 35 90
build/image/fleximage info "$photo"
```

See the [command and movie examples](../../examples/image/README.md) for
JSON output, tracking, frame interpolation and direct GPU export. The
[Radeon command](../../examples/image/README.md#filter-a-still-on-the-radeon)
runs a chain of spatial filters in VRAM.
For the named import in a checkout, set `export FLEXSCRIPT_LIB="$PWD/libs"`.
Applications can also import individual modules by relative path.

```flex
import "image";

// The caller owns the context and can inspect image_error(c) on failure.
fn enlarge(c,input,output) {
    let source=image_load(c,input);
    if !source {return 0;}
    let clean=image_denoise(c,source,25);
    image_free(source);
    if !clean {return 0;}
    let large=image_super_resolution(c,clean);
    image_free(clean);
    if !large {return 0;}
    let ok=image_save(c,large,output,90);
    image_free(large);
    return ok;
}
```

## Algorithms

| Guide | What it covers |
| --- | --- |
| [Filters](filters.md) | Convolution, sharpening, histograms, equalization, global, adaptive and Otsu thresholding, box, Gaussian, median and bilateral filtering, erosion, dilation, opening and closing |
| [Edges and regions](edges.md) | Sobel, Canny, connected components, ordered contours and holes, centroids, area, perimeter, convex hull, solidity and Hough lines |
| [Features and tracking](features.md) | Shi–Tomasi corners, oriented BRIEF descriptors, mutual matching, robust similarity transform, region tracking and reacquisition |
| [Segmentation](segment.md) | Learn foreground and background appearance from a box or strokes, refine the mask with a graph cut and reuse a model on another frame |
| [Restoration](restore.md) | Learned 2× reconstruction and strength-controlled denoising, reproducible native trainer and held-out evaluation |
| [Motion](motion.md) | Bidirectional optical flow, confidence, cut detection, occlusion handling, interpolation and streaming stabilization |
| [Frame inspection](../../examples/image/README.md#inspect-a-frame-pair) | Read owned pictures with `image_video_read(c,r)` and inspect motion, feature and edge overlays |
| [RDNA textures](rdna.md) | GPU filters, restoration, orientation, resize, histograms, masks, direct RGBA8 and linear Q12 surfaces |
| [Movie processing](../../examples/image/README.md#movies) | Display-order decoding, rational timing, H.264 MP4 export and AAC-LC packet copy |

Segmentation learns from the prompt on the supplied image. It has no list of
object classes. Restoration uses small trained 5×5 filters. Check the
[training data and limits](restore.md#held-out-quality) before interpreting
quality scores. Motion estimation may lose fast or heavily occluded details.

## Memory and errors

A context is mutable. Use one per concurrent worker. Image, blob and analysis
constructors return an owned handle on success or zero on failure. Read
`image_error(c)` immediately after failure for a borrowed message. Free each
owned handle once, including clones and results of identity operations.
Inputs remain caller-owned. Results outlive the context and input buffers.
The analysis guides list the release functions for their result types.

| Call | Contract |
| --- | --- |
| `image_context_scalar()` | Allocate a context that requires no executable pages. All CPU operations work in this mode. |
| `image_context()` | Also try the existing CPUID-checked x86 pixel kernels for resize and orientation. Fall back to scalar if unavailable. |
| `image_acceleration(c,enabled)` | Use 0 for scalar, 1 to request acceleration, −1 to query. Returns whether the pixel kernels are enabled. |
| `image_context_free(c)` | Release the context and any optional code page. |
| `image_create(c,w,h,alpha)` | Zeroed, tightly packed top-down RGBA8. Write all four bytes per pixel. Use alpha 255 for opaque images. |
| `image_from_rgba(c,w,h,alpha,p,stride,n)` | Copy an existing top-down RGBA8 span. Byte stride may include padding. The final row needs only its pixels. |
| `image_pixels(i)`, `image_stride(i)` | Borrowed pixel pointer and row pitch in bytes. |
| `image_width(i)`, `image_height(i)`, `image_has_alpha(i)` | Integer pixel dimensions and the declared alpha flag. |
| `image_clone(c,i)`, `image_free(i)` | Make an independent copy or release an image. |
| `image_apply_mask(c,i,mask)` | Multiply straight alpha by the same-size mask's luma and coverage. Clear RGB where the resulting alpha rounds to zero. |

Pixel colors are straight RGB. Resizing uses premultiplied samples internally
and converts the result back to straight RGBA. Most neighborhood filters
preserve the center alpha and process RGB independently. Feature detection,
restoration and motion account for coverage as described in their guides.

## Files and byte spans

| Call | Contract |
| --- | --- |
| `image_load(c,path)`, `image_load_raw(c,path)` | Read a bounded regular file, detecting the format by signature. The raw form leaves EXIF orientation unapplied. |
| `image_save(c,i,path,quality)` | Choose output by case-insensitive extension. Encode first and publish by atomic rename. Returns 1 on success. |
| `image_decode(c,p,n)`, `image_decode_oriented(c,p,n)` | Borrow encoded bytes for this call. Only the second form applies EXIF. |
| `image_orientation(p,n)` | Read the bounded EXIF orientation, defaulting to 1. |
| `image_orient(c,i,o)` | Apply an EXIF transform numbered 1–8. |
| `image_resize(c,i,w,h)` | Area reduction, center-aligned linear enlargement, per-axis Q16 weights. |
| `image_fit(c,i,side)` | Preserve aspect ratio and shrink to a longest side of 1–16384. Clone a source that fits. |
| `image_encode_png(c,i)` | Lossless RGBA8 PNG. The quality parameter to `image_save` is ignored for PNG. |
| `image_encode_jpeg(c,i,quality)` | Baseline 4:2:0 JPEG, quality 1–100. Uses the stored RGB and discards alpha. |
| `image_encode_webp(c,i,quality)` | Lossless VP8L at 0. Lossy VP8 at 1–100 with a separate lossless alpha plane if needed. |
| `image_preview(c,p,n,side,limit)` | Decode, orient, fit and try JPEG qualities 85, 70 and 50 in order. Fail if none fits the byte budget. |
| `image_blob_data(b)`, `image_blob_size(b)` | Borrowed encoded bytes and actual length. |
| `image_blob_width(b)`, `image_blob_height(b)`, `image_blob_quality(b)` | Output geometry and selected quality. |
| `image_blob_free(b)` | Release an encoded buffer. |

Each image is limited to 40 million pixels. Each encoded input or output is
limited to 64 MiB. Additional limits apply to individual operations. Resize
uses a rolling row cache and limits each axis plan and the cache to 256 MiB.
A 2× result needs four times the input pixel count.

| Codec | Supported input |
| --- | --- |
| [PNG](png.md) | All legal depths and color types, palette and color-key transparency, 16-bit samples, Adam7, native zlib and DEFLATE |
| [JPEG](jpeg.md) | 8-bit Huffman-coded sequential and progressive DCT, grayscale, RGB, YCbCr, Adobe CMYK and YCCK |
| [WebP](webp.md) | VP8, VP8L, filtered and compressed alpha, first composited animation canvas |

The still-image APIs decode the PNG default image and one WebP canvas. They
do not play animations or preserve metadata. PNG samples retain their encoded
transfer curve. No automatic ICC conversion is performed.

## Verification

```sh
tests/image/run.sh
INTEROP=1 LARGE=1 tests/image/run.sh
RDNA=1 tests/image/run.sh
```

The [runner](../../tests/image/run.sh) exercises both native compiler pipelines
and compares the trainer's output with the checked-in coefficients. Set
`PIPELINE=ir` or `PIPELINE=direct` for one. The default run is offline and
uses no reference codec. `INTEROP=1` adds Python and Pillow oracles, plus
FFmpeg, cjpeg and vpxdec when installed. `LARGE=1` enables memory pressure
and full-size fixtures, including exhaustive 4×4 masks with interoperability
enabled. `RDNA=1` requires a supported GPU and runs byte comparisons,
still image commands and two movie exports. See the [CPU benchmark](benchmark.md)
for comparison with GDK Pixbuf or [time a filter chain](rdna.md#time-the-same-filter-chain-on-cpu-and-gpu)
with and without GPU transfers.
