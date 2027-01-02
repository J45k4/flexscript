# Fitting a reference character

## Start with the camera

Use a current Flexscript source checkout with `human_attach_rig`, `human_joint_local` and `human_arm_swing`, its matching compiler, and Python 3 with NumPy and OpenCV. The native harness uses the checkout's Linux host tools. Node is optional for the Wasm check. No online model or Python runtime is needed in the viewer.

In the commands below `S` is the folder containing SKILL.md, `F` the checkout, `FLEX` the compiler executable, `OUT` a new output directory, and `SHEET` an 8-bit RGB or RGBA front sheet. Use absolute paths. Work in a build directory separate from the skill and the inputs.

1. Prefer long-lens, nearly orthographic pictures at rest. Use the same height convention across all views. Keep reference pixels intact. When only a description is available, [ImageGen can create the first sheet](imagegen.md).
2. Run `draft.py`. It estimates connected silhouettes, the line under the jaw, shoulder width, a neutral skeleton and a set of volumes. An alpha mask takes precedence over a flat matte. Use `--background 246,237,226` to override the border estimate or set a contrasting background for a transparent source. It is often necessary to split poses or manually separate people whose shadows touch.
3. For an explicit crop use `--box X0,Y0,X1,Y1` for each subject. Use full-sheet coordinates from left edge to right edge and from crown to sole, with exclusive right and bottom bounds. Include all accessories. Avoid ground shadows. Set `--height-mm` to the tallest selected standing subject. The default is 1750. For a sheet with a second view in slot two, for example, use `--names 'Kai,-,Leon,Mira,June'`.
4. Check the estimated eyes, nose, lips and chin manually. Look for misplaced hands, narrow gaps misread as outer contours, clothing that borrows a neighbor's colors, and feet joined by contact shadows. Bags, layered jackets, asymmetry and hair need individual measurements. A draft gives a starting point for an upright adult, with elbows and knees nearly straight. For an action shot, obtain a neutral view of the same design first.
5. Fit the largest volumes first and bake one actor with `--only NAME` while iterating. Use the same flag with `check.py` on a registered render of that person. Keep the original guide and sheet size. Check both profiles and the back. A front outline gives widths but cannot uniquely determine depths. Use the profile to measure shoulder, ribcage, pelvis, nose, chin, hair and shoe depth. Preserve garment volume independently of the underlying body. Inspect `--debug DIR` UV atlases for repeated faces, streaks and stray labels.

## Editable guide

Use the output of `draft.py` or read [port-seta.json](port-seta.json) for examples. The coordinates in that file apply only to the 1672 × 941 Port Seta artwork and its exact supplementary images. Private inputs are separate from the skill.

- `size` is the front image's integer `[width,height]`. `microns` is the integer number of micrometres per sheet pixel, usually `round(1000 × height_mm / height_pixels)`. All actors share this scale. `background` is RGB and `tolerance` is a Euclidean distance in 8-bit color. The viewer uses that background for its reference view.
- `actors` holds 1–12 people. Each has a unique `name` up to 31 UTF-8 bytes, `x` at the standing body's center, `foot` at the sole line, and `portrait` as `[centerX,centerY,height]` in integer pixels. Optional `showBack` is `[centerX,footY]` for a second instance turned 180° on the same sheet.
- `frame` is the rig's eight body fields in SDK order. Height, shoulder width and hip width are in millimetres. Leg fraction and arm multiplier are in thousandths. Muscle, softness and chest are 0–1000. Use the ranges in `libs/human/README.md`. These numbers set pivots. The outer contours come from measured surfaces.
- Optional `armSwing` sets the wearer's right and left walk and jog gains in thousandths. Both default to 1000. Use 0 for resting shoulder and elbow angles. June carries the tote on her right, so her guide uses `[220,1000]`. The free arm still swings fully.
- `face` has five `[x,y]` points in order from the image-left eye center to the image-right eye center, nose tip, closed mouth center and chin. Account for gaze and head tilt. Use the same coordinates for projection checks.
- `swatch` is `[x,y,width,height]` inside the main image, used for unseen regions. Choose hair for the actor fallback. Override it per material with an unmarked patch of the relevant fabric or skin.

### Surfaces

Each item in `parts` makes a closed volume. Rows run from top to bottom. Image X points right, image Y down. Positive Z points toward the front camera. Units for all five numbers are front-sheet pixels. Example for a tapered sleeve spanning the wearer's right elbow:

```json
{
  "name": "Right sleeve",
  "bone": 5,
  "blend": [[6,307,349]],
  "rows": [[206,143,162,0,8],[255,96,131,0,32],[322,73,125,-3,31],[375,69,117,6,24],[411,74,105,10,18]],
  "material": "cloth",
  "swatch": [91,307,19,21],
  "snap": 2
}
```

- A row is `[y,leftX,rightX,centerZ,radiusZ]`. Increase Y strictly. Keep width and depth radius positive. Put rows at every bend, cuff and visible extremum. For horizontal rigid trim use `"axis":"x"` with rows `[x,topY,bottomY,centerZ,radiusZ]`. The example cap brim uses this option. It supports the front chart and a swatch.
- Choose `material` from `skin`, `hair`, `cloth`, `leather`, `metal` and `rubber`. Set `face` to true only on the facial surface. Keep ears, hair, hats, bags, watches and other overlapping objects separate. Fit a separate thumb on each hand. For fine wire or a wisp narrower than one pixel, use a small radius, `snap: 0`, `relief: 0` and optional `tint` as three RGB bytes. If a matte bleeds into dark hair, set `lumaMax` to exclude bright edge samples.
- `snap` gives the search radius for a nearby silhouette of the matching edge polarity. Set it to zero on internal seams. Smaller `step` adds longitudinal rings. `segments` controls subdivisions around each half. Smaller `power` makes a fuller, squarer section. `skew` shifts depth across a section. `relief` scales shallow luminance-based folds. Optional `reliefs` are individual front offsets `[x,y,sigmaX,sigmaY,depth]` for deliberate ridges or depressions.
- A solid piece follows `bone`. Ranges in `blend` are `[childJoint,startY,endY]` from parent to child. Follow the hierarchy and keep ranges ordered without overlap. Use `reverse: true` for one transition with the child above the parent, such as a neck. Bind a cuff and its exposed wrist to compatible frames. Fit bags and straps as separate pieces. Bind a crossbody bag to the chest. For a tote held against the forearm, blend straps from chest to shoulder to elbow and bind the bag to the elbow. Check for intersections over a complete stride. The fitter batches surfaces by joint and material. Use a separate retained object for gear that must detach at runtime.

| Segment | Wearer's right | Wearer's left |
| --- | --- | --- |
| Shoulder → elbow → hand | 5 → 6 → 7 | 11 → 12 → 13 |
| Hip → knee → foot | 8 → 9 → 10 | 14 → 15 → 16 |

The center chain is root 0 → pelvis 1 → chest 2 → head 3 → eye mount 4. Shoulders descend from chest. Hips descend from pelvis. Store measurements in the guide so another variant can reuse them. Change both the guide's contours and the pivot measurements when changing a build.

## Supplemental views

Add a `sources` entry per extra image, with `size` and a provenance note such as `supplied` or `ImageGen`. Pass each file separately with `--view label=/path/to/image.png`. The built-in source `sheet` is the original. Files are optional. An absent angle uses a material swatch in concealed areas. A character seen only from the front will have approximate sides and back.

- In an actor's `views`, `right` shows their anatomical right side with the nose facing the right edge of the page. `left` faces the left edge. Each entry has `image` naming a source and `y` giving ordered `[frontY,otherY]` correspondences through hairline, eyes, neck, shoulder seam, belt, knees and soles. Correct nonuniform vertical shifts with more correspondences.
- Add a matching `back`, `right` or `left` array to each visible part. Rows are `[frontY,leftXInOtherImage,rightXInOtherImage]`, always measured left to right in that picture. The fitter handles which direction the surface faces. Avoid sampling someone else's arm or repeating a face. `hiddenFront` lets a concealed front chart use the back color. `exclude` maps view names including `front` to rectangles `[x0,y0,x1,y1]` in that view. Apply this to remove forearms from shirts or straps from underlying cloth. `edge` sets the horizontal start of side blending. `sideFade` sets the strength down the piece in `[frontY,amount]` rows.
- For a more detailed face, supply `detailMap` on the actor with `image`, `gain` between 0 and 1, and `anchors` as `[frontX,frontY,portraitX,portraitY]` measured at corresponding features. Use at least six well-spread points, preferably 20–35. Set `detail` from 2 to 6 on the chosen surfaces. The fitter warps the supplementary texture and adds the detail above the original pixel resolution. `band` adds some medium-scale structure. Begin at zero to protect expression. A generated portrait can invent details.
- Inspect the temples from both sides at 30–60°. If an ear is visible twice, reserve it for the separate ear volume. Mask it with `exclude.front` on the head, which also masks the fine detail. On a face, `temple` controls how far across the half-width the front begins blending into a profile. Its default is at least 0.86. Decrease it gradually toward 0.65 to cover stretched sideburns. Check that the far eye and brow remain intact.
- A 4096 × 4096 texture atlas is available per person. Reduce portrait density or use a more compact source if needed. Mesh `--quality` accepts 0.3–2 and defaults to 1. It affects geometry density independently of the atlas.

For the saved Port Seta inputs, set `REF` to their folder and use the exact images that were measured.

```sh
python3 -B "$S/scripts/fit.py" --sheet "$SHEET" --guide "$S/references/port-seta.json" \
  --view backs="$REF/backs.png" --view profile-right="$REF/profile-right.png" \
  --view profile-left="$REF/profile-left.png" --view portraits="$REF/portraits.png" \
  --out "$OUT/people.fcast"
```

## Inspect the result

Run the build and comparison commands in SKILL.md. On a headless Linux machine use `SDL_VIDEODRIVER=offscreen` if needed. `build.py --web` embeds the cast, SDK WebAssembly and browser adapter in one offline HTML file. `--compare "$SHEET"` explicitly adds the original as a separate viewer toggle. Omit it for an asset-only page. Use `--bundle-only` only when the compiled module, SDK and Flexscript sources are unchanged.

| Native option | Meaning |
| --- | --- |
| `--actor` | Zero-based person index |
| `--view` | 0 registered sheet, 1 body, 2 portrait, 3 upper body, 4 cast, 5 travel with Walk or Jog |
| `--mode` | 0 original colors and orthographic camera, 1 studio lighting, 2 clay |
| `--turn`, `--pitch`, `--gaze` | Integer degrees for body yaw, camera tilt and head yaw |
| `--zoom` | Magnification in thousandths, default 1000 |
| `--action`, `--ms` | 0 stand, 1 idle, 2 walk, 3 jog, 4 wave, and clip time in milliseconds |
| `--frames N` | With N above 1, sample one complete cycle into `PREFIX0.png` through `PREFIX(N-1).png` using `--out PREFIX` |
| `--width`, `--height` | Defaults to source dimensions, within the SDK's viewport limits |
| `--photo`, `--stats` | Automatic final exposure, settled and moving frame counters |
| `--validate` | Validate the supplied cast and exit without rendering |

Compare a default registered render with the exact master at the same resolution. `check.py` measures each primary front projection. It excludes floor contact and the bottom 3.5% of standing height from outline overlap. The interior color and luminance scores use an eroded intersection. The face region runs from half an eye distance above the eyes to the chin and includes the source foreground. MAE is the mean absolute RGB error on 0–255. SSIM compares local luminance structure. Optional `--min-iou` and `--max-face-mae` fail a build outside your chosen tolerances. No score establishes identity or accuracy of unseen geometry. Inspect the render and original together.

## Export a walk

Select **Walk** once in the offline studio. It opens a full-body view and starts the clock. **Pause** holds the pose. Drag the timeline to inspect foot contact and resume with **Play**. **In place** keeps the actor centered. **Travel** moves the selected person along two straights and two semicircles. Turn rotates the entire path. Compare temporarily shows the registered pose and restores playback on return.

For a video, render into a fresh folder and encode the numbered frames with FFmpeg. Here 56 frames at 50 fps cover one 1.12-second cycle with no repeated endpoint. Set the player to loop.

```sh
mkdir -p "$OUT/steps"
"$OUT/render" --cast "$OUT/people.fcast" --view 4 --mode 1 --action 2 \
  --width 1600 --height 900 --turn 48 --pitch 3 --zoom 968 --photo \
  --frames 56 --out "$OUT/steps/cast-"
ffmpeg -framerate 50 -i "$OUT/steps/cast-%d.png" -frames:v 56 -an \
  -c:v libx264 -crf 15 -pix_fmt yuv420p -movflags +faststart "$OUT/walk.mp4"
```

For a lap replace the view and camera options with `--view 5 --actor 0 --turn 0 --pitch 4 --zoom 940`. Use 448 frames in both commands for a walk or 288 for a jog at 50 fps. Use 36 frames for an in-place jog. Each lap is eight strides. Use `human_stride_mm` and `human_period` to match distance and time in other scenes.

## Use in a Flexscript application

Copy `assets/likeness.flex` alongside the application. Retain the cast bytes in memory while its people are alive. Pass the engine, pointer, actual byte count and zero-based actor index to `likeness_attach`. The example starts facing a camera at positive Z. Studio mode uses the application's lighting.

```flex
import "engine";
import "human";
import "likeness.flex";

fn add_person(e,data,bytes,index) {
    let skin=likeness_attach(e,data,bytes,index);
    if !skin {return 0;}
    let p=likeness_person(skin);
    if !likeness_mode(skin,LIKENESS_STUDIO) ||
       !human_place(p,0,0,0,180000) || !human_play(p,HUMAN_IDLE) ||
       !likeness_sync(skin) {return likeness_free(skin);}
    return skin;
}
```

Use `engine_create(width,height,capacity,ENGINE_AUTO)` or the application's existing engine. Each actor uses 17 joint groups and one node per draw group. Attach props to `human_bone(p,HUMAN_RIGHT_HAND)` and the shared camera to `HUMAN_EYE_MOUNT`. Queue pose changes using `human_look`, `human_place`, `human_play` or `human_sample`. Use `likeness_sync(skin)` after edits, or `likeness_step(skin,elapsed_ms)` to advance the clip and synchronize. A turn of the head moves a whole head with a fixed expression. The textures contain some captured light. Test large gestures for cloth and prop intersections. This workflow does not simulate cloth or articulate fingers individually.

For responsive native previews call `engine_render(e)` on edits and while `engine_refining(e)`. Poll input and set `engine_interacting` during drags. For photos use `engine_photo` with `ENGINE_AUTO` samples and inspect the method it reports. The shared web adapter provides `host.render()`, `host.refine()` and `host.expose()`. Call `likeness_free(skin)` before releasing the bytes or closing the engine. It owns the person and its scene subtree. The portable `.fcast` contains surfaces and textures. A procedural `.human` profile alone cannot reproduce those surfaces.
