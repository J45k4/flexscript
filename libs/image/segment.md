# Prompted foreground segmentation

Use `image_segment` to select an object inside a rectangle. For more control,
paint foreground and background examples and use `image_segment_scribbles`.
The classifier learns color and texture from the supplied image. A model
trained on labeled pixels can also select similar material in another image.
The implementation runs on the CPU in Flexscript and needs no pretrained
weights, network access or external inference runtime.

The examples use the named import `image`. With a compiler in
`build/orbit`, run `export FLEXSCRIPT_LIB="$PWD/libs"` at the repository
root before compiling the examples. Programs that only need segmentation
can also import `libs/image/segment.flex` by a path relative to their source.

## Masks and ownership

All three prediction functions return a new image the size of the source.
Foreground is opaque white and background is opaque black. The image is
RGBA8 with equal RGB channels, alpha 255 and `image_has_alpha(mask)==0`.
Read any RGB channel for the membership value. Release the mask with
`image_free`. Inputs remain owned by the caller. With the full image
library, `image_apply_mask(c,i,mask)` creates a separately owned cutout
with transparent background.

| Function | Behavior |
| --- | --- |
| `image_segment(c,i,x,y,w,h)` | Learn from a rectangle and its surroundings. Everything outside the rectangle stays black. |
| `image_segment_scribbles(c,i,labels)` | Learn from strokes and enforce every marked pixel in this result. |
| `image_segment_train(c,i,labels)` | Fit and return an owned, immutable appearance model. |
| `image_segment_apply(c,i,model)` | Predict on the whole image. The size and object position may differ from training. |
| `image_segment_model_free(model)` | Release the model. Accepts zero. |

Image and model creation return zero on failure. Read `image_error(c)` for a
borrowed diagnostic. A valid prediction may be entirely black when there is
little evidence for the foreground.

### Rectangle

Coordinates are integer pixels measured from the top left. The rectangle
covers `[x,x+w)` by `[y,y+h)` and must have positive area and fit entirely
inside the image. Include the whole object and a little context. The pixels
just outside the box should represent the local background. The center may
be a hole, and the foreground can have disconnected parts.

```flex
import "image";

fn select_object(c,i) {
    // Choose the bounds in this image's pixel coordinates.
    return image_segment(c,i,36,23,112,88);
}
```

The box interior supplies noisy positive examples. A surrounding band of
`4 + min(w,h)/16` pixels supplies negatives, clipped to the image. For a box
covering the entire frame, the outer rim supplies weak background examples
and the interior supplies positives. This requires at least one axis of
three pixels or more. The rim remains eligible for selection.

### Strokes and model reuse

Use a label image of the same dimensions as the training image. Exact
opaque white marks foreground, exact opaque black marks background, and
all other values are unknown. A zeroed RGBA image is a blank label sheet.
Include at least one pixel of each class. A dense binary mask works too.
Paint multiple representative shades of each material for better transfer.

```flex
import "image";

// Here the subject covers the center and the upper left is background.
fn segment_next(c,first,next) {
    let w=image_width(first);
    let h=image_height(first);
    let labels=image_create(c,w,h,1);
    if !labels {return 0;}
    let p=image_pixels(labels);
    let stride=image_stride(labels);
    bytes_store32(p+(h/2)*stride+(w/2)*4,0xffffffff);
    bytes_store32(p,0xff000000);
    let model=image_segment_train(c,first,labels);
    image_free(labels);
    if !model {return 0;}
    let mask=image_segment_apply(c,next,model);
    image_segment_model_free(model);
    return mask;
}
```

To segment the marked frame itself, call
`image_segment_scribbles(c,first,labels)` before freeing the labels.
A trained model retains neither image pointers nor stroke coordinates.
Training images and labels may be released as soon as training returns.
Use a separate image context for each concurrent operation.

To start with a rectangle instead, pass the mask returned by
`image_segment` as the labels in `image_segment_train(c,first,mask)`.
Inspect the mask first because any mistakes become training examples.

## Learning and inference

The model estimates two distributions for each class. One is a
32 × 32 × 32 RGB histogram. The other records joint horizontal and
vertical log gradient energy. This lets two surfaces with the same palette
but different patterns receive different scores. Separable exponential
smoothing spreads evidence into nearby bins. The class totals normalize
unequal stroke lengths. A density floor limits extrapolation into unseen
colors.

The fitted tables store clipped log likelihood ratios. Inference adds
color evidence and half-weighted texture evidence. A rectangle prompt
also uses a half-bit background prior. A four-neighbor graph cut trades off
this evidence against the cost of splitting adjacent pixels. The cost is
`1 + floor(114000 / (1200 + squared RGBA distance))`, so similar neighbors
are expensive to split. Each hard stroke costs 512 to violate, more than
the four incident edges combined. A push-relabel solver finds a minimum
cut, resolving equal-cost choices toward the smaller foreground.

When the source has alpha, fully transparent pixels contribute no hidden
RGB evidence and default to background unless marked as foreground.
Partially transparent pixels retain straight RGB and alpha participates in
edge contrast. The output is a hard selection and has no fractional matte.

### Bounds and limitations

- The fitted model occupies 33 KiB. Training uses 528 KiB of histogram
  storage, released before solving. The graph needs 20 bytes per pixel up
  to 45 MiB, in addition to the owned input, label and output images.
- Search regions up to 2,359,296 pixels get one global cut. Larger regions
  share one appearance model and use independent 1408 × 1408 cores with
  up to 64 pixels of context on each side. This caps memory through the
  library's 40-megapixel limit. Ambiguous regions spanning tiles can show
  seams. Solve time depends on the number of conflicting local predictions.
- This is supervised foreground selection by appearance. It has no object
  names, identity tracking or motion model. Similar-looking distractors
  can be selected. Shadows, lighting changes, thin features and an
  unrepresentative border can degrade results. Use fresh strokes when the
  appearance changes.

## Reproducible checks

Run from the repository root. The first test generates all of its inputs.
The second uses the shared [Chelsea crop](../../tests/image/restore-data/README.md)
and a hand-drawn outline of the visible eye, including its dark rim.

```sh
mkdir -p build/image-segment
for pipeline in ir direct; do
  for test in segment segment-photo; do
    build/orbit/flexscript --native-pipeline "$pipeline" "tests/image/$test.flex" -o "build/image-segment/$test-$pipeline"
    "build/image-segment/$test-$pipeline" -v --scores
  done
done
```

The tests measure foreground intersection over union across the whole
frame. Transfer tests fit on a hollow object and predict different shapes
at new positions in a differently sized, independently generated frame.
The second frame's labels are used only for scoring. Reversing the training
labels must reverse at least 99% of predictions in the sparse transfer tests.

| Fixture | Prompt | Observed IoU |
| --- | --- | ---: |
| Multicolor subject on patterned background | Box | 0.999 |
| Same subject with an outside distractor | Strokes | 0.923 |
| Held-out shapes with changed lighting | Transferred strokes | 1.000 |
| Same held-out shapes | Trained on the box prediction | 1.000 |
| Same palette, different weave directions | Box | 0.927 |
| Held-out weave shapes | Transferred strokes | 0.955 |
| Low contrast and channel noise | Box | 0.947 |
| Same noisy scene | Whole frame | 0.933 |
| Held-out noisy shapes | Transferred dense mask | 0.972 |
| Cat eye photograph | Box | 0.927 |
| Cat eye photograph | Strokes | 0.926 |

These are deterministic regression examples. A single approximate
photographic outline cannot establish general photographic accuracy.
The suite also checks 432 small graphs by exhaustive minimization, hard
strokes on identical colors, invalid inputs, transparency, ownership,
repeatability and a ring crossing both tile boundaries.

An optional Linux stress test checks every pixel of an 8000 × 5000 frame.
This command runs it under a 360 MiB virtual memory limit, including the
source and result images.

```sh
(ulimit -v 368640 && build/image-segment/segment-ir --max-size -f "40 megapixels" -v)
```
