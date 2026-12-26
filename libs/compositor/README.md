# Flexscript compositor

Import [compositor.flex](compositor.flex) from a host program. This library runs
on the CPU using ordinary Flexscript, byte primitives, UTF-8 validation and Linux
x86-64 syscalls. The core has no graphics context or OCIO runtime dependency.
The optional [scanline reader](read.flex) loads libz for ZIP and ZIPS. PNG
export uses the [native Flexscript encoder](../image/png.md). The GPU bridge is separate from the CPU operations.

## Renderer bridge

This example is a standalone source file when placed in `build/comp-test/`.

```flex
import "../../libs/compositor/compositor.flex";

fn main() {
    let rgb=alloc(16);let rgba=alloc(8);let ids=alloc(16);
    if rgb<=0 || rgba<=0 || ids<=0 {return 1;}
    store64(rgb,comp_pack(12288,4096,2048));store64(ids,7);
    store64(rgb+8,comp_pack(128,256,512));
    if !comp_exr("build/comp-test/example.exr",2,1,rgb,0,0,0,ids,0) {return 2;}
    if !comp_display(2,1,rgb,rgba,4096) {return 3;}
    return 0;
}
```

`comp_exr(path,w,h,beauty,depth,normals,albedo,ids,motion)` writes linear
Rec.709/D65 pixels. Pass zero for any omitted guide. `comp_display(w,h,beauty,rgba,exposure)`
writes exactly `4*w*h` bytes of opaque RGBA8. Exposure is a linear Q12 gain.
Use 4096 for unity or 8192 for one stop brighter. Both return nonzero on success.

Planes are tightly packed **host memory**, row-major from the top left. Each
pixel occupies one 64-bit word except in the byte display output. The renderer
must finish device readback before calling this library. Each dimension is
1–65,536 with at most 268,435,456 pixels. The caller owns all image buffers,
is responsible for their lengths and must keep inputs stable while in use.
Use disjoint buffers unless an operation explicitly supports in-place use.
The API cannot validate the extent or lifetime of a raw pointer.

| Plane | Graph type | Encoding | Bridge EXR channels |
| --- | --- | --- | --- |
| Beauty | `COMP_RGB` | Unsigned Q12 R, G, B in 16-bit lanes starting at bits 0, 16, 32 | `R G B`, opaque `A` |
| Albedo | `COMP_RGB` | Same as beauty | `Albedo.R .G .B` |
| Depth | `COMP_DEPTH` | Q16 distance, zero for sky | `Z`, including zero for sky |
| Normal | `COMP_NORMALS` | Signed Q14 X, Y, Z in the same three lanes | `N.X .Y .Z` |
| Object | `COMP_IDS` | Positive integer, zero for unassigned | `ObjectID`, optional `ObjectIDHigh`, `CryptoObject00.R .G .B .A` |
| Motion | `COMP_MOTION` | Signed Q16 pixels per frame, X in low 32 bits and Y in high 32 bits | `Motion.X .Y` |
| Alpha or mask | `COMP_MASK` | One Q12 coverage, 0–4096 | Add as a custom `COMP_EXR_Q12` channel |

`comp_pack` clamps each RGB lane to 0–65535 (scene light below 16).
`comp_r`, `comp_g`, `comp_b`, `comp_motion_x` and `comp_motion_y` unpack words.
For signed offsets or normals, pack the lanes with
`(x&65535)|((y&65535)<<16)|((z&65535)<<32)`.
Negative RGB or values beyond the packed range require a different working format.
Packed operations quantize at pass boundaries. EXR export preserves the
available linear range without a display transform.

## Reusable node graph

A graph borrows its inputs and LUTs. Create the topology once, bind the next
frame's planes with `comp_graph_bind(g,source,plane)`, and run a chosen output.
This example brightens a selected object under a feathered mask and then adds glare.

```flex
fn finish_frame(w,h,beauty,ids,out) {
    let g=comp_graph_create(w,h,8);
    if !g {return 0;}
    let base=comp_graph_source(g,COMP_RGB,beauty);
    let objects=comp_graph_source(g,COMP_IDS,ids);
    let key=comp_node_id_mask(g,objects,7);
    let soft=comp_node_blur(g,key,2);
    let bright=comp_node_exposure(g,base,6144);
    let ok=0;
    if base && objects && key && soft && bright {
        let combined=comp_node_mix(g,base,bright,soft,4096,COMP_OVER);
        let final=comp_node_glare(g,combined,4096,768,12);
        ok=final && comp_graph_run(g,final,out);
    }
    comp_graph_free(g);
    return ok;
}
```

- `comp_graph_create(w,h,capacity)` accepts 1–4096 nodes including sources.
  A constructor returns a positive ID local to the graph, or zero on failure.
  Only earlier nodes of compatible types may be connected. Check constructor
  results, especially where a zero edge means an optional input.
- `comp_graph_type(g,id)` reports the plane type. `comp_graph_set(g,id,slot,value)`
  changes a non-edge parameter by zero-based position in the constructor.
  For `comp_node_glare` the slots are threshold, gain and radius. Numeric ranges
  are checked when the operation runs.
- `comp_graph_run(g,id,out)` evaluates reachable nodes once, retaining a temporary
  only until its final consumer. The final copy makes an exact alias with a
  source safe. A failed evaluation leaves the destination unchanged.
  Inspect `comp_graph_error(g)` and `comp_graph_failed_node(g)` before retrying.
- `comp_graph_bytes(g)` counts pooled image storage. Individual filters may
  use extra scratch. `comp_graph_trim(g)` releases the pool while retaining
  nodes. `comp_graph_free(g)` releases the entire graph. Use different graph
  instances for concurrent evaluation.

### Operations

The direct calls below return nonzero on success. A corresponding node uses
`comp_node_` plus the operation suffix, replaces `w,h` with the graph, uses
input IDs in place of pointers and omits the output. Exceptions are listed below.
Pixel-local operations, blur and glare allow an exact input/output alias.

| Direct call | Behavior |
| --- | --- |
| `comp_exposure(w,h,src,dst,gain)` | Nonnegative linear gain in Q12, saturating at the packed limit. |
| `comp_grade(w,h,src,dst,slope,offset,saturation,contrast,pivot)` | Packed RGB Q12 slopes and signed 16-bit Q12 offsets, Rec.709 luminance-based saturation, contrast around a Q12 pivot. Unity is 4096 for slopes, saturation and contrast. |
| `comp_id_mask(w,h,ids,dst,id)` | Binary selection, including background ID zero. |
| `comp_object_mask(w,h,ids,weights,ids2,weights2,dst,id)` | Pick a positive ID from fractional coverage ranks. The second pair may be zero. |
| `comp_depth_mask(w,h,z,dst,near,far,feather)` | Q16 interval with smooth outer falloff. Sky is excluded. |
| `comp_normal_mask(w,h,n,dst,axis,lo,hi)` | Smooth key by dot product with a packed Q14 unit axis and Q14 cosine bounds. |
| `comp_luma_mask(w,h,src,dst,lo,hi)` | Smooth Rec.709 luminance key in Q12. Equal bounds request a hard threshold. |
| `comp_invert_mask(w,h,mask,dst)` | Complementary coverage. |
| `comp_mask_combine(w,h,left,right,dst,op)` | `COMP_MASK_UNION`, `COMP_MASK_INTERSECT` or `COMP_MASK_SUBTRACT` using independent coverage. |
| `comp_mix(w,h,back,front,mask,dst,opacity,mode)` | Straight RGB layers, optional mask and Q12 opacity. Modes are `COMP_OVER`, `COMP_ADD`, `COMP_MULTIPLY`, `COMP_SUBTRACT`, `COMP_DIFFERENCE`. |
| `comp_over(w,h,back,back_a,front,front_a,dst,dst_a)` | Porter-Duff source-over with **premultiplied** colors. Zero back alpha pointer means opaque. Output alpha is optional. The RGB node is `comp_node_over(g,back,front,front_a)`. |
| `comp_z_merge(w,h,a,az,b,bz,dst,out_z)` | Opaque nearest surface. Ties keep A and sky is infinitely distant. Optional depth output. The RGB node is `comp_node_z_merge(g,a,az,b,bz)`. |
| `comp_blur(w,h,src,dst,radius)` | Separable box on RGB or masks, clipped and renormalized at the border. |
| `comp_glare(w,h,src,dst,threshold,gain,radius)` | Colored luminance excess diffused with two separable boxes and added in linear light. Q12 threshold and gain, pixel radius. |
| `comp_dof(w,h,src,depth,dst,focus,aperture)` | Screen-space disk gather with Q16 focal distance, radius 0–32 pixels at infinity and a near/far split. Cost grows with disk area. |
| `comp_distort(w,h,src,dst,k1,k2)` | Inverse radial sampling with signed Q16 coefficients in ±4, bilinear filtering and black outside the frame. |
| `comp_motion_blur(w,h,src,motion,dst,shutter,samples)` | Symmetric shutter 0–4 frames in Q12, 1–64 temporal taps. Edge samples clamp. |

`comp_temporal(w,h,current,previous,motion,depth,previous_z,ids,previous_ids,dst,weight,tolerance)`
samples history at the current pixel **minus** its motion, matching the renderer's
current-minus-previous vectors, positive Y down. A zero motion pointer means
static pixels. Supply depth and IDs as matching pairs or omit each pair.
Incompatible bilinear taps lose their weight. History is clipped to the
same-surface 3×3 current neighborhood. Both the history weight and relative
depth tolerance are Q12 fractions. A tolerance of 128 allows 3.125% change.
Pass a zero previous pointer or weight on camera cuts. The graph requires a
previous RGB source and accepts a zero weight for reset. The caller ping-pongs
history buffers. These single-view filters cannot recover hidden surfaces.

## Color management

- `comp_tonemap(w,h,src,dst,gain,curve)` produces linear display light in Q12.
  Choose `COMP_TONE_FILMIC` (Narkowicz rational fit), `COMP_TONE_REINHARD` or
  `COMP_TONE_CLIP`. `comp_display_curve(w,h,src,rgba,gain,curve)` combines the
  curve and sRGB encoding. `comp_display` defaults to the filmic fit. For fixed
  settings, build a caller-owned 65,536-byte `comp_display_lut(table,gain,curve)`
  and reuse it with `comp_display_map(w,h,src,rgba,table)`. To encode already
  tone-mapped linear light, use unity gain with `COMP_TONE_CLIP`.
- `comp_colorspace(w,h,src,dst,from,to)` converts between `COMP_REC709` and
  `COMP_ACESCG` (AP1/D60) with Bradford white adaptation. Unsigned output clips
  out-of-gamut channels. EXR descriptors mark primaries and the corresponding
  `colorInteropID`. Convert all color planes to that space before writing.
- For an OCIO workflow, bake a transform from the actual input space to the
  required look or display space as an Iridas or Resolve `.cube`. A 1D shaper
  can map HDR inputs into the 3D grid's domain. Load it with `comp_lut_load(path)`
  or `comp_lut_parse(bytes,size)`, apply with `comp_lut_apply(w,h,src,dst,lut)`
  or `comp_node_lut(g,src,lut)`, then release with `comp_lut_free(lut)` after
  the final use. If the result already contains a display transfer function,
  call `comp_display_encoded(w,h,dst,rgba)` to quantize it once.

The parser accepts a 1D table of 2–65,536 RGB entries, a red-fastest 3D table
of edge 2–129, or a 1D shaper followed by a 3D table. It supports `DOMAIN_MIN`,
`DOMAIN_MAX`, `LUT_1D_INPUT_RANGE`, `LUT_3D_INPUT_RANGE`, comments and decimal
exponents. Inputs clip to the declared domain, defaulting to 0–1. Values and
bounds use signed Q16 up to ±65,536. Interpolation is linear in 1D and
tetrahedral in 3D. Input files are limited to 64 MiB. OCIO configuration
evaluation, view selection and baking happen externally. The default preview
curve is an approximation. For a specific ACES display transform, bake that
transform explicitly, with a shaper appropriate to the scene range.

The optional [OCIO baker](../../scripts/ocio-bake.py) samples a real display
and view with the Python bindings in an isolated uv environment. Its default
is the ACES 2.0 SDR 100 nit view on the sRGB display. Use `--config` with
an OCIO path or builtin URI, `--source` with the configuration's name for
linear Rec.709, and `--display` and `--view` to choose another output.
It samples a 16,385-entry log shaper over 0–16 and a 65³ display grid.
Flexscript reads the resulting table independently of Python and OCIO.

```sh
uv run --script scripts/ocio-bake.py build/orbit/display.cube
build/orbit/grade --input build/orbit/approach.exr \
    --display-lut build/orbit/display.cube --capture build/orbit/aces.png
```

`--display-lut` applies a display-encoded transform once. `--lut` applies
a linear look before the default preview curve. Both affect only the PNG.
Inputs in ACEScg are converted to linear Rec.709 first. Export to an SDR
PNG clips and quantizes the result to eight bits per channel.

## OpenEXR and Cryptomatte

The writer produces one increasing-Y scanline part with named layers,
unit sampling and 32-bit FLOAT or UINT channels. It streams one row at a
time with an offset table, metadata and an index of unique object IDs. For a
custom file, use `comp_exr_create(w,h,space)`, add channels, call
`comp_exr_write(file,path)`, then `comp_exr_free(file)`. You can reuse the
descriptor with updated plane contents. A failed channel or pass-group
addition leaves the existing descriptor intact.

- The bridge and deep writer use uncompressed rows. For flat output,
  `comp_exr_compression(file,COMP_EXR_RLE)` enables lossless OpenEXR RLE
  with raw fallback when a row would grow. It uses two extra row buffers.
  `COMP_EXR_NONE` restores the default.
- `comp_exr_passes(file,beauty,depth,normals,albedo,ids,motion)` adds the bridge
  layout. Pass zero for IDs to add custom weighted ranks separately.
- `comp_exr_add(file,name,plane,format)` copies a unique name up to 31 bytes.
  Up to 64 channels fit, including any wide-ID companion. Formats are
  `COMP_EXR_R/G/B`, `COMP_EXR_NX/NY/NZ`, `COMP_EXR_MX/MY`, `COMP_EXR_Q12`,
  `COMP_EXR_Q16`, `COMP_EXR_UINT` (unsigned 32-bit), `COMP_EXR_FLOAT` (raw
  binary32 in the low word) and `COMP_EXR_ONE` (constant 1, no plane).
  For transparent RGBA, add premultiplied R/G/B and a Q12 alpha explicitly.
- `comp_exr_objects(file,ids,weights,ids2,weights2)` adds exact primary object
  IDs and one two-rank Cryptomatte Object layer. With no weight planes,
  each positive ID covers its pixel. Explicit Q12 weights must descend and
  sum to at most 4096. ID zero has zero weight. The Cryptomatte layer stores
  the first and second hashed IDs in R and B, with their coverage in G and A.
  If a primary ID exceeds 32 bits, reassemble it as
  `ObjectID | (ObjectIDHigh << 32)`.
- Names default to `Object_<decimal id>`. Supply stable overrides with
  `comp_exr_names(file,table,count)`, a borrowed array of consecutive
  `[id,name_pointer]` word pairs. Use unique, NUL-terminated UTF-8 names of
  1–255 bytes. The JSON manifest carries raw MurmurHash3_32 hex values.
  `comp_crypto_float(comp_crypto_hash(name))` produces the corresponding
  encoded channel bits with the reserved exponent fixup. Hash collisions
  remain possible. Keep the integer ID pass for exact selection.

At most 1,048,576 distinct IDs and 64 MiB of manifest are indexed. Row storage
is capped at 256 MiB. The destination directory must exist and permit a
sibling temporary file. Successful writes replace the destination by rename
after closing the file. Failures remove the temporary file and preserve the
previous frame. Special files and symlink destinations are rejected. Fresh
files use no compression or RLE. The writer has no durability sync or
multipart output.

### Reading and regrading a shot

Import [read.flex](read.flex) for single-part scanline access. The reader
maps a regular file up to 4 GiB, checks the data window, unit sampling,
channel types, offsets and chunk sizes, and decodes on demand. Flat files
may contain UINT, HALF or FLOAT with uncompressed, RLE, ZIP or ZIPS
storage. ZIP uses 16-row chunks. ZIP and ZIPS require `libz.so.1`.
Use an immutable source while the mapping is open.

- `comp_read_open(path)` returns a reader or zero. Query `comp_width`,
  `comp_height`, `comp_origin_x`, `comp_origin_y`, `comp_space`,
  `comp_is_deep`, `comp_channels` and `comp_channel_name(r,index)`.
  `comp_validate_pixels(r)` decodes all flat chunks before publication.
  Close with `comp_read_close(r)`.
- Allocate eight bytes per pixel per destination plane. Read RGB with
  `comp_read_rgb(r,rgb)`, named planes with
  `comp_read_plane(r,name,dst,fraction)`, and two-rank Q12 selection with
  `comp_read_matte(r,name,mask)`. `comp_read_object(r,id,mask)` can also
  use the integer ObjectID pass. A name with no coverage returns zeros.
- [rewrite.flex](rewrite.flex) provides
  `comp_replace_rgb(r,path,already_blended_rgb,mask)`. A zero mask pointer
  replaces every pixel. With a mask, only nonzero entries are written.
  Blend fractional coverage first. The writer keeps all other channel
  values, data window, metadata, sampling and compression settings.
  It accepts linear RGB in the file's color space.

The [grade program](../../examples/orbit/grade.flex) uses this API for
pass previews and per-object edits. For example, isolate the hull and tint
it while keeping the rest of the lighting and passes available.

```sh
build/orbit/grade --input build/orbit/approach.exr --name Peregrine \
    --red 6800 --green 1850 --blue 460 \
    --save-exr build/orbit/copper.exr --capture build/orbit/copper.png
```

### Deep point samples

An offsets plane has `w*h+1` words, starts at zero and ends at the total
sample count. Pixel `i` occupies the half-open interval from `offsets[i]` to
`offsets[i+1]`. Equal offsets represent a hole. Each sample has premultiplied
RGB, Q12 opacity and positive Q16 depth sorted front to back within the pixel.
There may be up to 65,536 samples per pixel and 268,435,456 samples total.
Use separate, non-overlapping outputs.

- `comp_deep_exr(path,w,h,offsets,count,rgb,alpha,depth,ids,space)` writes
  variable-length `deepscanline` samples, optionally with integer IDs.
- `comp_deep_flatten(w,h,offsets,count,rgb,alpha,depth,dst,dst_a)` accumulates
  premultiplied color over clear black with Q24 transmittance. Alpha output
  is optional.
- `comp_deep_mattes(w,h,offsets,count,alpha,depth,ids,id1,weight1,id2,weight2)`
  combines repeated IDs by visible opacity and ranks the two largest
  contributions for `comp_exr_objects`. Zero IDs can occlude without acquiring
  a matte. Lower ranks are discarded.

The renderer captures one visible depth per camera sample, sorts them by
depth and assigns conditional coverage. This supports aperture and motion
edges. It cannot represent continuous volume intervals or all surfaces
behind a refractive boundary. Flat and deep radiance can differ after
denoising or grading.

Import [points.flex](points.flex) for `comp_points_read(reader)`,
`comp_points_merge(a,b)`, `comp_points_grade(a,id,gain,tint)`,
`comp_points_resolve(a,rgb,alpha,depth,mask,id)`,
`comp_points_write(a,path)` and `comp_points_flat_exr(a,path)`.
Read or merged point images own their arrays. Free each with
`comp_points_close(a)`. Merge interleaves sorted points of matching
dimensions and space. The native deep reader accepts uncompressed, RLE
and ZIPS rows. Use integer IDs for deep edits.

## Reproduce the checks

From the repository root, build and run the [Flexscript tests](../../tests/compositor).

```sh
set -e
mkdir -p build/comp-test
for suite in operations graph exr; do
    build/flexscript-rt "tests/compositor/$suite.flex" -o "build/comp-test/$suite-tests"
    "build/comp-test/$suite-tests" -v
done
```

With OpenEXR tools installed, inspect the generated fixtures and exercise
a full decode and re-encode.

```sh
cd build/comp-test
exrinfo --strict --verbose bridge.exr minimal.exr sparse.exr ranked.exr points.exr rle.exr
exrheader bridge.exr points.exr
exrmetrics --time read,write,reread bridge.exr points.exr sparse-rle.exr
exrmaketiled -o -z zip bridge.exr tiled.exr
```

The tests cover all 65,536 display inputs, graph reuse and failure recovery,
signed guides, analytic deep stacks, two-rank coverage, custom names, raw
channel bits, sparse IDs and preservation of an existing file after a late
write failure. They use synthetic host data and do not require a GPU.
