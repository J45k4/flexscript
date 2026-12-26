# Learned image restoration

`image_super_resolution(c,i)` reconstructs a **2×** image along both axes.
`image_denoise(c,i,strength)` estimates the clean RGB values at the original
size. Both functions take an existing context and owned, contiguous RGBA8
source. They leave the source untouched and return a new image. On failure
they return `0` and set `image_error(c)`.

```flex
import "image";

fn restore_photo(c,source) {
    let clean=image_denoise(c,source,50);
    if !clean {return 0;}
    let enlarged=image_super_resolution(c,clean);
    image_free(clean);
    return enlarged;
}
```

Free the returned image with `image_free`. For an already clean source,
call `image_super_resolution` directly. Strength is an integer from 0 to
100. Zero returns an independent byte-exact clone, including invisible
RGB. The other values target additive noise with a standard deviation of
roughly `0.32 × strength` levels per channel on the 0–255 scale. Start at
25 for light noise, 50 for moderate noise and 100 for heavy noise. Setting
the strength too high can remove texture.

## What the models learn

The [trainer](../../scripts/train-image-restore.flex) fits local regressions
from paired images. The [generated coefficients](restore-weights.flex) are
compiled into the library. Inference uses signed Q12 integers, a 5 × 5
neighborhood with replicated borders and the same
[patch classification](restore-features.flex) used during training.

* **2× reconstruction** uses the structure tensor of nine central luma
  gradients. A patch belongs to one of three low-detail or texture classes,
  or one of eight edge directions with three positions relative to the
  edge. Each of the 27 classes has four trained filters, one for each
  output subpixel. Training predicts the change from the center luma.
  Expanding the center coefficient after quantization makes each 25-tap
  row sum to 4096. The same row is applied to R, G and B.
* **Denoising** uses local RGB variance and gradient coherence to choose
  among seven classes. Its 24 features are 12 sums of opposite neighbor
  differences and 12 corresponding sums weighted by color similarity.
  The similarity of a neighbor is `8σ² / (8σ² + squared RGB distance)`.
  A fitted row predicts the correction to the center sample. Coefficients
  interpolate between strength 0 and models fitted at 10, 25, 50, 75 and
  100. The zero row produces no correction.

The fit accumulates integer normal equations and solves the regularized
systems using Flexscript binary64 arithmetic. Rotations and reflections
augment both fits. For denoising the trainer permutes sufficient statistics,
which gives the same equations as transforming all the noisy patches.
Neither operation needs external weights or a model runtime.

### Coverage and limits

Denoising retains each original alpha. Neighbors with lower coverage are
mixed toward the center color in proportion to their relative coverage.
The 2× output alpha uses center-aligned bilinear coverage. As coverage
varies across that footprint, RGB blends toward premultiplied bilinear
interpolation, reaching it when a contributing sample is fully transparent.
With nonzero strength or 2× reconstruction, zero-alpha outputs have zero RGB.

The input and output limits are 40 million pixels each, so 2× reconstruction
accepts up to 10 million input pixels. CPU scratch space excluding the
result is 21,856 bytes for reconstruction or 1,600 bytes for denoising.
Strength zero only needs the clone. All scratch space belongs to the call.

## Reproduce the models and tests

Run from the repository root with the native compiler. The trainer writes
only source to stdout and reports sample counts on stderr. It does not
import the trained weights. For the named `import "image"` example above,
point `FLEXSCRIPT_LIB` at this checkout's `libs` directory.

```sh
mkdir -p build/image-restore
build/orbit/flexscript scripts/train-image-restore.flex -o build/image-restore/train
build/image-restore/train > build/image-restore/restore-weights.flex
cmp libs/image/restore-weights.flex build/image-restore/restore-weights.flex
build/orbit/flexscript tests/image/restore.flex -o build/image-restore/check
build/image-restore/check
```

In the verification run, both `--native-pipeline ir` and
`--native-pipeline direct` reproduced the same source byte for byte.

The [training set](../../scripts/train-image-restore-data.flex) contains four
[public-domain or CC0 crops](../../tests/image/restore-data/README.md) and
six deterministic scenes of antialiased shapes over gradients. The 2× fit
uses exact box averages at all four sampling origins, giving 1,290,320
augmented examples. Denoising uses clipped sums of 12 uniform random
variates, with independent RGB noise on all ten inputs and additional
shared-channel noise on the four crops. Its 1,146,880 observations give
9,175,040 examples after symmetry augmentation.

## Held-out quality

The [evaluation](../../tests/image/restore-quality.flex) uses four different
source images (astronaut, Chelsea, gravel and text) and two independent
procedural targets (waves and contours). Each target is 128 × 128. For 2×,
`image_resize` first area-reduces it to 64 × 64. The baseline uses the same
library's center-aligned bilinear enlargement. For denoising the baseline
is the noisy input, generated with independent uniform RGB noise and a
different random number generator. Strength 37 checks interpolation between
trained noise levels.

The figures are RGB PSNR in dB, computed from pooled squared error over
all pixels, including borders. Higher is better.

| Operation | Crop baseline | Crop restored | Procedural baseline | Procedural restored |
| --- | ---: | ---: | ---: | ---: |
| 2× | 28.62 | 30.86 | 19.72 | 20.93 |
| Denoise 25 | 30.34 | 34.61 | 30.40 | 34.03 |
| Denoise 37 | 26.71 | 32.34 | 26.81 | 31.22 |
| Denoise 50 | 24.18 | 30.77 | 24.32 | 29.12 |
| Denoise 100 | 18.16 | 26.90 | 18.43 | 23.83 |

Tests require at least 10% lower squared error for 2× and 40% lower error
for every tested denoising strength in each group. They also check
ownership, invalid inputs, transparency, exact constant fields and all
eight orientations. This small, controlled benchmark measures area
downsampling and synthetic additive noise. It does not measure real sensor
noise, compression artifacts or recovery of details lost to aliasing.
