# Features, geometric matching and ROI tracking

Use `import "image";` or import `libs/image/features.flex` directly. All three
operations run on the CPU in Flexscript with integer arithmetic. Pixel
coordinates start at the top left, with positive y down. Luma is
`(77*R + 150*G + 29*B + 128) >> 8`. For images declared to have alpha, the
library then composites luma over black so hidden RGB cannot create corners.

The context and input images are borrowed. A new set, match result or tracker
owns its data and survives release of its inputs. A failed constructor returns
`0` and sets `image_error(c)`. An empty result is a successful, owned handle.
Release each handle once. All three release functions accept `0`.

## Detect and describe

```flex
import "image";

// Keep the reference set across frames. The caller owns the returned matches.
fn locate(c,reference,frame) {
    let current=image_detect_features(c,frame,512,50,6);
    if !current {return 0;}
    let matches=image_match_features(c,reference,current,85,85,2);
    image_features_free(current);
    return matches;
}
```

| Function | Contract |
| --- | --- |
| `image_detect_features(c,i,limit,min_score,min_distance)` | Return at most `limit` corners (1–2048), with score at least `min_score` (1–65025) and mutual Euclidean spacing of at least `min_distance` pixels (1–4096). |
| `image_describe_features(c,i,xy,count)` | Describe 0–2048 given points in input order. Supply `count` consecutive pairs of signed 64-bit pixel coordinates, x then y. A null pointer is valid for zero points. The array is borrowed for this call. |
| `image_feature_count(f)` | Number of records. Indices start at zero. |
| `image_feature_x(f,k)`, `image_feature_y(f,k)` | Center pixel. |
| `image_feature_score(f,k)` | Shi–Tomasi score, or zero for a supplied point. |
| `image_feature_cos_q15(f,k)`, `image_feature_sin_q15(f,k)` | Intensity-centroid direction. Divide by 32768 for unit components. A zero centroid uses (1, 0). |
| `image_feature_descriptor(f,k)` | Borrowed read-only 32-byte oriented BRIEF descriptor. Bits are packed low to high within each byte. |
| `image_feature_distance(a,i,b,j)` | Hamming distance in 0–256 between descriptors. |
| `image_features_free(f)` | Release a set and all its descriptors. |

Detection smooths with a 3×3 binomial kernel and computes central differences
without a factor of one half. The score is the smaller eigenvalue of the 5×5
gradient tensor divided by 25, rounded to the nearest integer. After 3×3 local
maximum suppression, stronger points claim space first. Equal scores favor
smaller y and then smaller x. A threshold of 50 and spacing of 6 pixels are
useful starting values for textured images.

Every center needs 14 pixels of border on each side for the radius-12
centroid, rotated bilinear samples and smoothing. Images smaller than 29
pixels on either axis produce empty detections. An out-of-bounds supplied
center fails the entire call. The fixed, reproducible comparison pattern is
specific to this module. It handles in-plane rotation and modest scale
changes. Large changes of scale or viewpoint may need a new reference.

## Match and reject outliers

`image_match_features(c,first,second,max_distance,ratio_percent,tolerance)`
computes all pairwise descriptor distances. A pair must be mutual nearest
neighbors, pass the inclusive Hamming limit (0–256), and pass the strict
ratio test in **both** directions. The test is
`best * 100 < second_best * ratio_percent` with `ratio_percent` in 1–100.
A missing runner-up passes. Equal best distances fail even at 100.

| Function | Contract |
| --- | --- |
| `image_match_count(m)` | Number of descriptor matches, **including geometric outliers**, ordered by source index. |
| `image_match_from(m,k)`, `image_match_to(m,k)` | Indices into the first and second feature sets. Keep the sets if you need to look up coordinates. |
| `image_match_distance(m,k)` | Hamming distance of that pair. |
| `image_match_inlier(m,k)` | One if the pair supports the fitted transform, zero otherwise. |
| `image_match_inlier_count(m)` | Number of accepted pairs. Zero means no supported model. |
| `image_match_a_q16(m)`, `image_match_b_q16(m)`, `image_match_tx_q16(m)`, `image_match_ty_q16(m)` | Similarity coefficients in units of 1/65536. All four are zero without a model. |
| `image_matches_free(m)` | Release the match result. |

The model maps a first-image pixel `(x,y)` to
`((a*x - b*y + tx)/65536, (b*x + a*y + ty)/65536)` in the second image.
Only matches within `tolerance` pixels (1–256) of that prediction are
inliers. Use the inlier flag when consuming correspondences. For example,
`a=0`, `b=65536` represents a clockwise quarter-turn before translation.

The fit tests two-point hypotheses, all pairs for up to 56 matches and at
most 1536 deterministic samples otherwise. It ranks models by inlier count
then squared error and refines the winner by centered least squares. A model
needs at least three inliers and a scale between ¼ and 4. With very few
inliers, verify support and coverage before trusting the fitted motion.
Repeated motifs, multiple independently moving objects and perspective
distortion can make a single similarity model inadequate.

Invalid feature or match indices return `-1` for coordinates, scores,
indices and distances, or `0` for descriptor pointers, direction components
and inlier flags.

## Track a rectangle across frames

```flex
// Initialize once with image_tracker_create(c,first,x,y,w,h).
fn follow(c,tracker,frame) {
    let radius=12;
    if image_tracker_lost(tracker) {radius=48;}
    return image_tracker_update(c,tracker,frame,radius,800);
}
```

| Function | Contract |
| --- | --- |
| `image_tracker_create(c,i,x,y,w,h)` | Copy an in-bounds template at least 4×4 pixels. Reject a sampled luma standard deviation below 3. |
| `image_tracker_update(c,t,i,radius,min_confidence)` | Search up to `radius` pixels (0–128) on each axis from the last accepted top-left position. Accept at or above `min_confidence` (1–1000). Each frame must have the initial dimensions. |
| `image_tracker_x(t)`, `image_tracker_y(t)` | Last accepted top-left position, initially the supplied position. |
| `image_tracker_width(t)`, `image_tracker_height(t)` | Fixed template dimensions. |
| `image_tracker_score(t)` | Peak positive zero-mean normalized cross correlation, in thousandths. |
| `image_tracker_confidence(t)` | Peak score discounted for ambiguity, in 0–1000. Both score and confidence start at 1000. |
| `image_tracker_lost(t)`, `image_tracker_misses(t)` | Whether the last valid update missed, and consecutive miss count, saturated at 2147483647. |
| `image_tracker_free(t)` | Release the tracker. |

An accepted update returns `1`, moves the box and clears the miss count.
A miss returns `0` with a clear `image_error(c)`, updates the scores and
holds the box. An invalid call or allocation failure returns `0` with a
diagnostic and leaves all tracker state unchanged. After a miss, increase the
radius for a wider reacquisition search. Recreate the tracker to change the
object, its size or its reference appearance.

The tracker tests every legal integer offset in the clipped search window.
It samples all pixels up to 32×32, then one deterministic point per cell on
a grid capped at 32 cells per axis. The immutable reference avoids learning
an occluder. Correlation tolerates a uniform brightness offset and positive
gain. Constant or nearly flat candidates score zero. Let `second` be the
strongest score outside the winning peak's neighborhood (one quarter of
the box size in either direction). Confidence is
`min(best, 8*(best-second))`. Two distinct equally strong peaks therefore
cause a miss. This is a local translation tracker. Rotation, deformation,
major scale changes and motion outside the search window can lose the target.

## Bounds and verification

The 40-megapixel image limit applies. Detection uses at most four workspace
bytes per pixel plus 20 bytes per column and about 510 KiB of fixed tables.
Matching takes quadratic time in the two set sizes and linear scratch space.
Tracking uses a grayscale search crop and scores at most 257×257 positions,
each with up to 1024 samples. All scratch space is released before return.

```sh
mkdir -p build/image-features
build/orbit/flexscript tests/image/features.flex -o build/image-features/features
build/image-features/features
build/orbit/flexscript --native-pipeline direct tests/image/features.flex -o build/image-features/features-direct
build/image-features/features-direct
```

The suite checks a direct eigenvalue oracle and bit-by-bit Hamming distances,
known translations, rotation and magnification, independent moving regions,
duplicate descriptors, low contrast, occlusion, distractors, reacquisition
and clipping at the image boundary.
