# Learned spatial denoising on gfx1201

This optional pass takes a noisy, linear HDR image and first-hit guides. A
404-parameter network chooses a convex combination of four RGB estimates at
each pixel. Training and inference are Flexscript. The GPU programs use the
native RDNA encoder and the existing Linux HSA runtime.

## Build and call

Run from the repository root. The optional argument is the directory for
`learned-gather.hsaco` and `learned-infer.hsaco`. The compiler defaults to
`build/flexscript-rt`. The trained parameters in [weights.flex](weights.flex)
are embedded when compiling the host program.

```sh
FLEXSCRIPT=build/flexscript-rt libs/render/learned/build.sh build/learned-test
```

Import [learned.flex](learned.flex). The caller opens HSA, creates the model
once, and destroys it before closing HSA. Both directory spellings with and
without a final slash work. Creation returns zero if the session, device,
modules or resources are unavailable.

```flex
let model=learned_create("build/learned-test/");
// After path_begin and the last path_sample, before path_finish.
let src=load64(ctx+48);
let dst=load64(ctx+56);
if learned_apply(model,src,dst,load64(ctx+32),width,height) {
    store64(ctx+48,dst);
    store64(ctx+56,src);
    path_finish(ctx,0,exposure);
}else {
    path_finish(ctx,2,exposure);
}
// Reuse the model on subsequent frames, then release it at shutdown.
learned_destroy(model);
```

`learned_apply` is synchronous and returns 1 for success or 0 for invalid
arguments or a dispatch error. It never swaps or releases the caller's
buffers. Provide three disjoint GPU ranges with no row padding. The caller
is responsible for their size and lifetime. Dimensions match the path
renderer limits of 8192 per axis and 16,777,216 pixels total.

* Input and output each need one 64-bit word per pixel. Bits 0–15, 16–31
  and 32–47 hold unsigned linear R, G and B in Q4.12. The high 16 bits are zero.
* The guide buffer begins with five consecutive word planes in path order.
  These hold depth, packed signed Q14 normals, albedo, object ID and motion.
  Motion is unused. Extra path AOVs are untouched.
* The model keeps 3,232 bytes of expanded weights and 3.125 MiB of scratch,
  plus HSA allocation rounding and module resources. Each tile covers at
  most 16,384 output pixels and reads neighborhoods from the full image.
  No image data crosses the host boundary during inference. Serialize calls
  on the shared HSA session and model.

## What was learned

[features.flex](features.flex) gathers the center sample, a 3×3
color-weighted estimate, a 5×5 mean and a 13×13 tent average. All candidates
reject incompatible depths, normals, albedos and object IDs. Depth misses
and constant patches pass through exactly. Twenty Q12 features describe
brightness at each scale, contrast, variance, first spatial moments, support,
normal changes, adjacent highlights and material brightness.

[network.flex](network.flex) evaluates a fully connected 20 → 16 ReLU → 4
network with a bias in each layer. It uses signed Q12 weights and normalizes
the four predicted log weights with a fixed-point approximation of base-2
softmax. The Q15 mixture sums to 32,768 and is shared by the RGB channels.
The four candidate filters are fixed. Every dense weight and bias is fitted.

## Reproduce the fit and evaluation

```sh
tests/learned/test.sh
tests/learned/test.sh --retrain
```

Both commands build private native kernels, exercise the API, render the
test scenes and run the quality comparisons. The second command also
regenerates all training images, fits the network on one CPU thread and
compares its generated source byte for byte with the supplied model. It
leaves the generated copy in `build/learned-test/weights.flex`. It never
overwrites the library. Rebuilding with a changed renderer can change the
training data and therefore the resulting weights.

[collect.flex](../../../tests/learned/collect.flex) uses the real path tracer
with three bounces. The 16 training studies are 112×72, with nested 2, 4
and 8 samples-per-pixel inputs. For each reference, the collector subtracts
the exact direct and scattered sums of the first eight samples, averages the
remaining samples separately and adds with saturation. Input and reference
sample indices are disjoint. Training targets use 128 additional samples per
pixel and test targets use 384. The targets still contain Monte Carlo noise.

[train.flex](../../../tests/learned/train.flex) used 337,350 nonconstant
surface patches, xorshift32 seed 73939133 and 14,000 batches of 128 sampled
with replacement. Backpropagation uses a squared error after the smooth
mapping `x / (x + 1536)` and a linear HDR Huber term with transition 4096,
scaled by `1 / 32768²`. The fixed-point optimizer maintains two exponential
moments and Q22 master weights. The full training objective, reported as
twice the mean loss in Q32, fell from 20,295,139 to 11,799,167. A fresh
collection and fit reproduced the weights exactly on gfx1201.

## Measured quality

None of these compositions contributed training rows. The room and gallery
served as development comparisons. The atrium was evaluated after the model
was frozen. The room reproduces [the orbit fixture](../../../tests/orbit/room.flex)
at 320×200. The gallery is 240×144 and the atrium is 256×160.

[The evaluation](../../../tests/learned/evaluate.flex) compares identical
noisy inputs. **Cross** runs the path filter twice on the full image with
the same five guides. **Split** runs the renderer's two-pass reconstruction
on scattered light, retaining its separately accumulated direct light.
**Equal** disables the learned choice by assigning 25% to every candidate.
**Learned** uses the supplied weights.

PSNR is measured in dB. Linear RGB uses peak 65,535. Display RGB uses peak
255 after the same bloom, exposure 3000, tone curve, vignette and dither.
Edge PSNR uses the display pixels whose object ID differs from at least one
four-connected neighbor. This measures boundary reconstruction error. It does not isolate
contrast or sharpness.

| Mean across nine renders | Linear | Display | Edge |
|---|---:|---:|---:|
| Noisy | 34.73 | 23.98 | 22.11 |
| Cross | 37.08 | 28.22 | 24.09 |
| Split | 38.80 | 29.58 | 25.51 |
| Equal | 36.98 | 27.71 | 24.32 |
| Learned | 39.85 | 31.14 | 25.50 |

Each entry below is display PSNR / edge PSNR. The test log also prints the
linear result for every case.

| Scene | spp | Noisy | Cross | Split | Equal | Learned |
|---|---:|---:|---:|---:|---:|---:|
| Room | 2 | 18.69 / 17.78 | 22.68 / 20.47 | 23.66 / 20.62 | 23.36 / 21.17 | 27.65 / 22.11 |
| Room | 4 | 19.95 / 19.60 | 24.41 / 22.19 | 26.25 / 23.09 | 24.61 / 22.91 | 29.09 / 24.12 |
| Room | 8 | 21.31 / 20.92 | 26.46 / 23.33 | 28.55 / 24.50 | 26.01 / 23.85 | 30.12 / 25.09 |
| Gallery | 2 | 27.13 / 23.04 | 31.33 / 25.37 | 31.65 / 26.08 | 30.18 / 25.03 | 31.86 / 25.89 |
| Gallery | 4 | 29.79 / 26.07 | 32.15 / 26.81 | 32.89 / 28.48 | 31.36 / 26.83 | 33.36 / 28.03 |
| Gallery | 8 | 32.02 / 27.65 | 32.56 / 26.88 | 33.71 / 29.40 | 32.07 / 27.31 | 34.51 / 29.09 |
| Atrium | 2 | 20.78 / 19.62 | 25.92 / 22.54 | 27.23 / 23.40 | 25.57 / 22.50 | 29.89 / 23.63 |
| Atrium | 4 | 22.27 / 21.38 | 28.12 / 24.20 | 30.01 / 26.30 | 27.26 / 24.17 | 31.42 / 25.30 |
| Atrium | 8 | 23.92 / 22.96 | 30.32 / 25.05 | 32.27 / 27.68 | 28.94 / 25.13 | 32.40 / 26.22 |

The tests verify exact CPU/GPU output on 34,267 synthetic and 418,560
rendered pixels, guards, partial tiles, guide boundaries, unchanged inputs,
resource ownership and live path integration. They require a display gain
over noisy input in every case and mean display and edge gains over Cross.
Mean display PSNR must also exceed Split and Equal. Inspect the 2×2 PNGs
under `build/learned-test/`, for example `room-4.png`. The top row is
noisy and Cross. The bottom row is Learned and the 384-sample reference.
Separate learned, split and reference PNGs are also written.

## Limits

* This is a single-frame, locally adaptive filter trained for low-sample
  path tracing. It cannot reconstruct missing detail outside its neighborhood.
  Large smooth areas can show low-frequency blotches. Small specular
  highlights, glass, thin edges and antialiased materials may soften.
* Split scored higher on gallery edges and on atrium edges at 4 and 8 spp.
  It also won linear PSNR in the latter two cases. The learned pass has no
  access to separately accumulated direct lighting. Keep both options.
* First-hit guides can disagree with mixed samples, and misses are copied.
  Motion, temporal stability, heavy depth of field, volumes, other scene
  distributions, higher sample counts and other GPUs remain unqualified.
  The three scenes and fixed sample sequences give a bounded comparison.
* A 13×13 neighborhood and two dispatches per tile have a cost. Single-call
  timings on a shared GPU are diagnostics. No real-time rate is guaranteed.
