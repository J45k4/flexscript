# Edges, regions and lines

Use `import "image";` or import `libs/image/edges.flex` directly. For the
named import with `build/orbit/flexscript`, run `export FLEXSCRIPT_LIB="$PWD/libs"`
from the repository root before compiling the example.

The CPU implementation uses integer arithmetic in Flexscript. Inputs are borrowed
RGBA8 images from the image library. Every operation below uses straight
RGB luma `(77*R + 150*G + 29*B + 128) >> 8`, including RGB at zero alpha.
Sobel and Canny preserve the source alpha flag and each center pixel's alpha.

```flex
import "image";

// The caller owns the returned lines and releases them with image_hough_free.
fn find_lines(c,photo) {
    let edges=image_canny(c,photo,50,150);
    if !edges {return 0;}
    let lines=image_hough_lines(c,edges,255,40,16);
    image_free(edges);
    return lines;
}

// Label once. The contours remain usable after the labels are released.
fn outlines(c,mask) {
    let regions=image_connected_components(c,mask,128,8);
    if !regions {return 0;}
    let curves=image_contours_from_components(c,regions);
    image_components_free(regions);
    return curves;
}
```

Constructors return an independent owned result or `0` with a diagnostic in
`image_error(c)`. No detections produce a valid handle with count zero.
Release each owned result exactly once. Release functions accept `0`.
Records and arrays returned by accessors are borrowed, read-only views valid
until their owner is released. Use only live handles of the indicated type.
Invalid record indices return `0`. Invalid point indices and out-of-image
label coordinates return `-1`. All coordinates start at the upper left and
increase right and down. Divide Q16 values by 65536.

## Edge images

| Call | Output |
| --- | --- |
| `image_sobel(c,i)` | Gray RGBA8 containing the 3×3 Sobel response `min(255, abs(gx)+abs(gy))`. |
| `image_canny(c,i,low,high)` | Black or white RGBA8 edges. Require `0 <= low <= high <= 255`. |
| `image_free(i)` | Release either image. |

Both use nearest-edge replication for convolution. Canny smooths with a
5×5 binomial Gaussian, using `[1,4,6,4,1]` on both axes with one final
rounding after division by 256. It computes the unsaturated Sobel L2
magnitude and quantizes the gradient normal to four axes. Nonmaximum
suppression compares along that normal, favors the earlier raster sample
on a tie and treats missing neighbors as zero. Thresholds are inclusive
in raw gradient units. Zero gradients always disappear. Hysteresis keeps
every weak maximum connected by an eight-neighbor path to a strong one.

## Connected components

Components, contours and Hough lines use the same foreground rule as
`image_threshold`. A pixel qualifies when its luma is **at least** the
threshold in 0–255. Use 1 for any nonzero sample, 255 for white, or 0
to include every pixel. Connectivity 4 joins side neighbors. Connectivity
8 also joins diagonals.

| Call | Result |
| --- | --- |
| `image_connected_components(c,i,threshold,connectivity)` | Owned component set `r`. Positive labels follow the first pixel of each region in raster order. Background is zero. |
| `image_components_width(r)`, `image_components_height(r)`, `image_components_connectivity(r)` | Source dimensions and connectivity. |
| `image_components_count(r)` | Number of foreground regions. |
| `image_components_label(r,x,y)`, `image_components_labels(r)` | One label or a tightly packed row-major plane of unsigned 32-bit labels. |
| `image_component(r,label)` | Borrowed stats record `s` for labels **1 through count**. |
| `image_component_left(s)`, `image_component_top(s)`, `image_component_width(s)`, `image_component_height(s)` | Half-open bounding box in pixels. |
| `image_component_area(s)`, `image_component_perimeter(s)` | Pixel count and number of exposed unit sides, including holes. |
| `image_component_sum_x(s)`, `image_component_sum_y(s)` | Exact sums of integer pixel indices. |
| `image_component_centroid_x_q16(s)`, `image_component_centroid_y_q16(s)` | Mean pixel indices, rounded to the nearest Q16 unit. |
| `image_components_free(r)` | Release labels and statistics. |

The eight words of a stats record are left, top, width, height, area,
perimeter, sum of x and sum of y.

## Boundaries and holes

Each pixel occupies the unit square from `(x,y)` to `(x+1,y+1)`.
Contours follow **grid corners**, so a single pixel has four vertices,
perimeter four and area one. A component's centroid in this corner system
is its mean pixel index plus 0.5 on each axis.

Loops start at their first corner in raster order and list only turns.
The closing segment is implicit. Each edge has foreground on its right.
Outer loops wind clockwise with positive area. Holes wind counterclockwise
with negative area. At diagonal contacts the trace turns right for
4-connected foreground and left for 8-connected foreground. A corner may
therefore occur twice in a loop. The background uses the complementary
connectivity. An island inside a hole gets its own component label.

| Call | Result |
| --- | --- |
| `image_contours(c,i,threshold,connectivity)` | Owned contour set `r`, with labels matching connected components. |
| `image_contours_from_components(c,regions)` | Same result using existing component labels. |
| `image_contours_count(r)`, `image_contour(r,index)` | Loop count and borrowed loop `p` by zero-based index. |
| `image_contour_label(p)`, `image_contour_is_hole(p)` | Foreground label and hole flag. |
| `image_contour_point_count(p)`, `image_contour_points(p)` | Vertex count and packed unsigned 32-bit `(x,y)` pairs. |
| `image_contour_x(p,k)`, `image_contour_y(p,k)` | Grid corner at zero-based index `k`. |
| `image_contour_signed_area(p)`, `image_contour_area(p)`, `image_contour_perimeter(p)` | Signed area, absolute area and perimeter of this loop in square pixels and pixels. |
| `image_contour_left(p)`, `image_contour_top(p)`, `image_contour_width(p)`, `image_contour_height(p)` | Grid bounds. |
| `image_contour_centroid_x_q16(p)`, `image_contour_centroid_y_q16(p)` | Area centroid of the individual loop in grid coordinates. |
| `image_contour_contains(p,x,y)` | Even-odd containment of the center of pixel `(x,y)` in this loop. |
| `image_contours_free(r)` | Release all loops and their vertices. |

Sum signed areas for a label to recover its component's pixel count. Sum
perimeters for its total exposed boundary. For example, a 9×7 rectangle
with a 5×3 hole has area `63-15 = 48` and perimeter `32+16 = 48`.

## Convex hull and solidity

`image_contour_hull(c,p)` returns a new owned convex hull of one loop.
It selects the extreme corners along the shorter axis, builds two monotone
chains and removes collinear interior vertices. The resulting vertices
wind clockwise. Holes and islands are measured as individual loops.

| Call | Result |
| --- | --- |
| `image_hull_count(h)`, `image_hull_points(h)` | Corner count and packed unsigned 32-bit `(x,y)` pairs. |
| `image_hull_x(h,k)`, `image_hull_y(h,k)` | Grid corner at zero-based index `k`. |
| `image_hull_area2(h)` | Twice the area, preserving half-pixel values exactly. |
| `image_hull_perimeter_q16(h)` | Sum of Euclidean segment lengths, each rounded to Q16. |
| `image_hull_solidity_q16(h)` | Absolute loop area divided by hull area, rounded to Q16. A convex loop gives 65536. |
| `image_hull_free(h)` | Release the hull. |

## Hough lines

`image_hough_lines(c,i,threshold,min_votes,max_lines)` returns an owned
list of polar lines. Each qualifying pixel index votes at every whole
normal angle from 0 to 179 degrees. The signed distance in pixels is
`rho = x*cos(theta) + y*sin(theta)`, using Q30 trigonometric coefficients
and rounding to the nearest integer with halves away from zero. A vertical
line at x = 7 has `(rho,theta) = (7,0)`. A horizontal line at y = 9 has
`(rho,theta) = (9,90)`.

The accumulator keeps 3×3 local maxima with at least `min_votes` (1–40,000,000).
Across 0°/180° the sign of rho reverses. Both suppression and final sorting
prefer more votes, then smaller theta, then smaller rho. At most `max_lines`
(1–65,536) survive. These are infinite lines. Nearby peaks can represent
the same thick or fragmented feature.

| Call | Result |
| --- | --- |
| `image_hough_count(r)`, `image_hough_line(r,k)` | Count and borrowed line `l` by zero-based index. |
| `image_hough_rho(l)`, `image_hough_theta(l)`, `image_hough_votes(l)` | The three signed words of the record in order. |
| `image_hough_free(r)` | Release the list. |

## Bounds and verification

The core limit of 40 million pixels applies. Each analysis allocation is
capped at 256 MiB. A highly fragmented mask or oversized Hough workspace
can fail below the image limit. The functions return a diagnostic instead
of truncating a label plane or contour list.

* Sobel and Canny need one scratch byte per pixel in addition to the output.
  Canny reuses the output for smoothing, gradients and the hysteresis queue.
* Components store four bytes per pixel and 64 bytes per foreground region.
  The provisional label table takes at most `4*(ceil(w*h/2)+1)` bytes.
* Contours use a scratch byte per grid vertex and return 88 bytes per
  loop plus eight bytes per corner and a 16-byte header. Hull scratch
  has 16 bytes per bin, with at most `min(width,height)+1` bins.
* Hough scratch takes `8*active_pixels + 12*(2*(w+h-2)+3)` bytes when
  enough pixels qualify. Three angular rows suffice for suppression.
  Voting work scales with the number of active pixels. Sparse edge maps
  are preferable for large frames.

Run the native fixtures and independent references from the repository root.
The Python runner uses only the standard library and defaults to
`build/orbit/flexscript`. Set `FLEX_COMPILER` to select another compiler.

```sh
python3 tests/image/edges.py
python3 tests/image/edges.py --pipeline direct
python3 tests/image/edges.py --limits --exhaustive --bench 9
```

The default run checks every 3×3 binary mask under both connectivities,
seeded color images, malformed arguments and authored geometry fixtures.
`--exhaustive` adds every 4×4 mask. `--limits` exercises both 40-million-pixel
axis extremes, allocation caps and recovery under a 64 MiB process limit.
`--bench` reports median operation times after one warm-up on a 1280×720
frame of 144 rectangles, reusing labels for tracing and Canny for Hough.
