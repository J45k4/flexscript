# CPU image filters

Use `import "image";` with the installed source library. In a checkout, run
`export FLEXSCRIPT_LIB="$PWD/libs"` at the repository root or import
`libs/image/filters.flex` by relative path. All filters run in ordinary native
Flexscript. An `image_context_scalar()` suffices.

```flex
import "image";

// Remove isolated bright specks after global thresholding.
// The caller owns the returned mask and keeps the source image.
fn clean_mask(c,i) {
    let binary=image_otsu(c,i);
    if !binary {return 0;}
    let mask=image_morphology(c,binary,IMAGE_OPEN,1);
    image_free(binary);
    return mask;
}
```

Image results have the same size, stride and alpha flag as their input. Release
each result with `image_free`, including identity results. A failed image
operation returns `0` and sets `image_error(c)` for a valid context. The input
image and any kernel are borrowed and stay unchanged.

These operations use **straight RGB**, including RGB at zero opacity. Each
output pixel copies its center alpha byte. All neighborhoods extend the
nearest edge pixel in each direction. Radius `r` specifies a square of side
`2*r+1`. Every range below is inclusive. A supported zero radius gives an
independent copy. The core limit is 40,000,000 pixels.

## Luma, histograms and masks

Luma is `(77*R + 150*G + 29*B + 128) >> 8`. White and black refer to all
three RGB channels. A binary mask retains the input alpha plane.

| Function | Result |
| --- | --- |
| `image_grayscale(c,i)` | Replicate luma to RGB. |
| `image_threshold(c,i,level)` | White for luma ≥ `level`, black otherwise. Level 0–255. |
| `image_adaptive_threshold(c,i,radius,offset)` | White for luma ≥ the exact local mean luma minus `offset`. Radius 1–63, offset −255 to 255. Positive offsets admit darker samples. |
| `image_otsu_level(c,i)` | Return the first optimal threshold, or −1 on failure. |
| `image_otsu(c,i)` | Apply that threshold immediately and return an owned image. |
| `image_histogram(i,channel,out)` | Write all 256 signed 64-bit counts to the caller's 2,048-byte buffer. Return 1 on success, 0 on invalid arguments. |
| `image_equalize(c,i)` | Equalize the luma histogram while retaining color. A constant-luma image gives an independent copy. |

Channels are `IMAGE_RED` (0), `IMAGE_GREEN` (1), `IMAGE_BLUE` (2),
`IMAGE_ALPHA` (3) and `IMAGE_LUMA` (4). Every pixel contributes one count.
Read bin `k` with `load64(out+8*k)`. The buffer must be writable and separate
from the input image. The histogram function takes no context and leaves
context errors untouched.

Otsu partitions pixels into luma below the level and luma at least the level.
It minimizes the sum of within-class squared errors. Exact integer comparisons
resolve ties in favor of the smallest level, even for large images. A single
occupied bin has no two-class split, so the fallback level is 128.

Equalization maps the lowest occupied luma to 0 and the highest to 255.
For a cumulative pixel count `C`, first occupied count `F` and total count
`N`, the target is `round(255*(C-F)/(N-F))`. The filter adds the luma change
equally to RGB when possible. If a channel would clip, the filter scales the
color differences together towards black or white to reach the target.

## Convolution and detail

`image_convolve(c,i,kernel,side,divisor,bias)` performs centered correlation.
Supply `side*side` readable signed 64-bit coefficients in row-major order.
The first coefficient samples the top-left neighbor. The kernel stays in
the supplied order.

| Parameter | Valid values |
| --- | --- |
| `side` | Odd, 1–15 |
| Each coefficient | −32768 to 32768 |
| `divisor` | 1–16777216 |
| `bias` | −65535 to 65535 |

Each channel is `clamp(round(sum/divisor)+bias,0,255)`. Rounding is to the
nearest integer with half ties away from zero. For example, a sum of −5,
divisor 2 and bias 50 yield 47. The coefficient, side and divisor bounds
keep the response and rounding within signed 32-bit range.

| Function | Result |
| --- | --- |
| `image_sharpen(c,i,amount)` | Four-neighbor sharpening with `amount` 0–256 in Q8. Round `((256+4*amount)*center-amount*(N+S+W+E))/256` once, then saturate. |
| `image_unsharp_mask(c,i,radius,amount,threshold)` | Add `round(amount*(source-Gaussian)/256)` per channel and saturate. Apply only where the absolute source-to-blur luma difference is at least `threshold`. Radius 0–11, amount 0–1024 in Q8, threshold 0–255. |

An amount of 128 is a gain of 0.5. An amount of 256 is a gain of 1.

## Smoothing and morphology

| Function | Result |
| --- | --- |
| `image_gaussian(c,i,radius)` | Radius 0–11. Use row `2*r` of Pascal's triangle horizontally and then vertically. Each pass independently rounds its sum divided by `2^(2*r)` to the nearest byte, half up. |
| `image_box_blur(c,i,radius)` | Radius 0–63. Average the full square with one final rounding. |
| `image_median(c,i,radius)` | Radius 0–7. Take the middle sample of the full square independently per RGB channel. |
| `image_bilateral(c,i,radius,sigma_space,sigma_color)` | Radius 0–7. Both sigmas are integers from 1 to 255, measured in pixels and RGB sample units respectively. |
| `image_morphology(c,i,op,radius)` | Radius 0–63. Take per-channel extrema using the operations below. |

`IMAGE_ERODE` (0) selects the minimum, `IMAGE_DILATE` (1) the maximum.
`IMAGE_OPEN` (2) erodes then dilates, removing small bright regions.
`IMAGE_CLOSE` (3) dilates then erodes, filling small dark gaps. Both stages
use the same radius and repeat the edge of their own input.

Bilateral filtering uses the product of two Gaussian weights. Their squared
distances are `dx*dx + dy*dy` and `dr*dr + dg*dg + db*db` from the center.
Each factor has the form `exp(-distance²/(2*sigma²))`. The spatial factor
and each individual color component use rounded Q20 tables built with
Flexscript binary64 math. The product of the three color factors rounds to
Q26 before multiplication by the spatial factor. All RGB channels use the
same weights. Divide by the total weight and round once. The center always
has weight one.

## Storage and verification

Gaussian filtering and morphology use at most one temporary RGBA8 plane
plus less than 10 KiB of tables. The unsharp mask reuses its Gaussian result.
Box means and adaptive thresholds use up to 256 KiB of running column sums.
The other filters use under 10 KiB of workspace each. These bounds exclude
input and output images, page alignment and caller-owned buffers.

The 3×3 median and extrema reuse sorted columns. Larger median windows slide
a two-level histogram. Larger extrema use monotone queues, keeping their
work linear in pixel count even at radius 63. Convolution and bilateral
filtering visit every tap, so large windows cost more.

Run both native compiler pipelines from the repository root with
`python3 tests/image/filters.py`. Set `FLEX_COMPILER` to override the default
`build/orbit/flexscript`, or pass `--pipeline ir` or `--pipeline direct` to
choose one. Pass `--large` to include a 40-megapixel fixture, which uses
about 480 MB at peak. The native tests cover validation, allocation failures
and workspace release. The Python standard-library oracles check output bytes
against direct neighborhoods, exact fractions and floating-point weights.
The driver protects inputs with read-only mappings and guard pages.
