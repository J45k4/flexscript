# Optical flow, interpolation and video stabilization

Import `"image"` or `libs/image/motion.flex` directly. These CPU operations use
ordinary Flexscript and integer arithmetic. They work with
`image_context_scalar()` and require no codec, external process or GPU.

Use tightly packed RGBA8 images of matching size. Each side must be in
1–16384 pixels and the image must fit the library's 40-megapixel limit.
Pixel coordinates start at the upper left. Positive x points right and
positive y points down.

All inputs are borrowed. An operation that creates an image, flow or
stabilizer returns an independently owned handle, or `0` on failure with
a diagnostic in `image_error(c)`. Free each result once. All three release
functions accept `0`. Use a separate context and stabilizer per stream.

## Estimate motion once per pair

```flex
import "image";

// The caller owns the returned midpoint. A and B remain available.
fn midpoint(c,a,b) {
    let f=image_flow(c,a,b);
    if !f {return 0;}
    let out=image_interpolate_flow(c,a,b,f,32768);
    image_flow_free(f);
    return out;
}
```

| Call | Result |
| --- | --- |
| `image_flow(c,a,b)` | An owned field containing both A→B and B→A tracks. It owns no frame pixels and remains queryable after both images are freed. |
| `image_flow_width(f)`, `image_flow_height(f)` | Original image dimensions in pixels. |
| `image_flow_dx(f,x,y)`, `image_flow_dy(f,x,y)` | Signed Q16 displacement from an integer pixel in A to its estimated position in B. Divide by 65536 for pixels. |
| `image_flow_reverse_dx(f,x,y)`, `image_flow_reverse_dy(f,x,y)` | Signed Q16 displacement from a pixel in B back to A. |
| `image_flow_confidence(f,x,y)`, `image_flow_reverse_confidence(f,x,y)` | Estimated correspondence reliability in the chosen direction, from 0 to 255. |
| `image_flow_cut(f)` | 1 for a likely hard scene change, otherwise 0. |
| `image_flow_free(f)` | Release both directions and the fitted camera transform. |

A track with `dx=98304` and `dy=-65536` moves 1½ pixels right and one pixel
up. Query the reverse field at the **destination** of a forward track when
checking its return displacement. Queries outside the image and queries
across a detected cut return zero motion and confidence.

The estimator builds a replicated-edge pyramid with up to six halvings.
It normally matches luma. If temporal RGB contrast is much stronger than
luma contrast, it uses the most informative channel to distinguish colours
of equal brightness. When either frame contains transparent pixels, alpha
weights the matching signal, including the silhouette of a black object.
Invisible RGB never drives a match. An all-opaque RGBA file uses the same
full-range matching signal as a video surface with no declared alpha.

The coarsest level searches an integer radius of 12 on 8×8 patches.
Finer levels compare scaled predictions, neighbors and zero motion, then
refine the winner. A regularized Lucas–Kanade step estimates the subpixel
correction. Confidence combines local contrast, patch error and agreement
with the independently estimated reverse field. The model also checks
whether camera motion explains a weak local match. Queries bilinearly
sample a grid spaced every four pixels through 262144 pixels of image area
and every eight pixels above that. Internal displacements use 1/256 pixel
units. The Q16 API includes the spatial interpolation weights.

Identical frames have zero displacement and confidence 255. When every
overlapping pixel verifies an integer scroll, the field extends that
translation through repetitive or flat regions. Tracks leaving the frame
lose confidence. Treat confidence as a relative match score.

## Synthesize intermediate frames

| Call | Result |
| --- | --- |
| `image_interpolate(c,a,b,t)` | Owned image at Q16 time `t` from 0 through 65536. |
| `image_interpolate_flow(c,a,b,f,t)` | Same operation using the borrowed field previously computed for this ordered pair. |
| `image_free(i)` | Release an output image. |

For a fourfold increase in frame rate, retain one field and call the second
form at 16384, 32768 and 49152. Keep the two original images unchanged while
reusing the flow. The library checks dimensions. It cannot identify a
different pair of images of the same size.

Time 0 clones A and 65536 clones B. A detected cut holds A before 32768
and switches to B at 32768. Identical images are copied exactly. Otherwise
both fields project tracks to the requested instant. Nearby votes compete
by distance and confidence, retaining a separate foreground hypothesis.
A local plane follows slowly varying motion. The renderer samples backwards
into both inputs. With a strong camera fit it compares local and camera
motion at boundaries and uses one-sided evidence for exposed background.
When no single camera motion explains the tracks, nearby observations
replace isolated estimates and overlapping predictions blend across
cells. Spatial and temporal filtering weight RGB by alpha and return
straight RGBA8. Filtered pixels rounding to zero alpha have zero RGB.
The cut test also checks forward and backward agreement
where colours change, so unrelated shots with similar dark backgrounds
can switch cleanly.

The [frame inspector](../../examples/image/README.md#inspect-a-frame-pair)
writes out both inputs, the estimated midpoint, a motion overlay, corners
and edges for any supported movie. A gap of two frames lets you compare
the estimated midpoint with the original middle frame.

## Stabilize a stream

```flex
// Create once with image_stabilizer(c,w,h,8). Call in display order.
fn next_frame(c,state,frame) {
    return image_stabilize(c,state,frame);
}
```

| Call | Behavior |
| --- | --- |
| `image_stabilizer(c,w,h,smoothing)` | Create owned state for a fixed frame size. The smoothing period is 1–240 frames. Start with 8. |
| `image_stabilizer_crop(c,state,permille)` | Set a fixed crop of 0–200 parts per thousand per edge. Returns 1 on success. A value of 50 crops 5% on each side and resamples to the original dimensions. |
| `image_stabilize(c,state,frame)` | Return one owned frame immediately. Automatic estimation uses a sparser motion grid for large images. |
| `image_stabilize_flow(c,state,frame,f)` | Borrow an existing previous→current flow. Supply 0 for the first frame or to request automatic estimation. |
| `image_stabilizer_reset(state)` | Discard history and correction after a seek or stream change. Keep dimensions, smoothing and crop. |
| `image_stabilizer_free(state)` | Release state and the retained input image. |

The stabilizer keeps one private copy of the previous input. It never needs
a future frame. The first frame and a detected scene cut start a fresh path.
A failed operation leaves the previous frame and correction in place.
A decoder may reuse its input buffer immediately after each call.

Deterministic RANSAC and a weighted least-squares refit estimate translation,
in-plane rotation and uniform zoom from reliable tracks. The virtual camera
follows 1/`smoothing` of the remaining correction on each frame. A period of
1 passes motion through. Larger values reduce jitter and increase lag during
a pan. The maximum correction at a corner is bounded to one eighth of each
dimension, with a two-pixel minimum for tiny images.

Crop defaults to zero. Sampling past the frame repeats the nearest edge
pixel, so a moving camera never introduces a black or transparent border.
Use a fixed inset to hide edge stretching without varying the zoom. Crop
also applies on the first frame, on cuts and at smoothing period 1.

## Practical limits and verification

This is a local motion estimator. Thin details smaller than the grid,
repeated patterns, very fast motion, lighting changes and large hidden
regions can produce incorrect trajectories. A cut detector can mistake a
flash for a cut. The camera fit can follow a dominant moving subject.
Perspective changes and rolling shutter are outside the similarity model.

For 1920×1080, the retained bidirectional grid occupies about 2 MiB.
Interpolation uses another 1.5 MiB of projected tracks plus the output.
The temporary image pyramid is released before returning a flow. The
stabilizer retains about 8 MiB of RGBA history at this resolution.

Run these commands from the repository root.

```sh
mkdir -p build/image-motion
build/orbit/flexscript tests/image/motion.flex -o build/image-motion/motion
build/image-motion/motion -v
build/orbit/flexscript --native-pipeline direct tests/image/motion.flex -o build/image-motion/motion-direct
build/image-motion/motion-direct -v
```

The generated fixtures check signed and subpixel trajectories, independent
subjects, sharpness against a half-way blend, occlusions, alpha, equal-luma
colours, cuts, streaming ownership, jitter, rotation, zoom, sustained
panning, crop, tiny images and a full-HD pan with an opposing subject.

Optional Linux checks exercise the longest supported axes, 40 megapixels
and clean allocation failure under a 64 MiB address-space limit. The
unconstrained run needs about 550 MB including all three full-size images.

```sh
build/orbit/flexscript tests/image/motion-limits.flex -o build/image-motion/limits
build/image-motion/limits
(ulimit -v 65536 && build/image-motion/limits pressure)
```
