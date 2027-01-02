---
name: flexscript-character-likeness
description: Fit photorealistic, rigged 3D people to concept art or character reference photos in Flexscript. Use for matching a face, build, clothing or equipment, building a cast or turnaround, generating optional reference pictures with ImageGen, or checking a Flexscript character against a source image.
---

# Flexscript character likeness

Use the original artwork as the design target. Deliver an articulated asset, a way to inspect it and a comparison at the source camera. Work from the current Flexscript checkout. Read its AGENTS.md and [the fitting guide](references/fitting.md) before authoring a new fit.

## Choose the evidence

1. Inspect the actual source images at full resolution. Identify each person and which views belong together. Record camera height, head angle, stance, hairline, eye centers, nose tip, lips, chin, shoulder width, hips, cuffs, fingertips and soles. Keep asymmetry, fabric wear, small graphics and handedness.
2. **ImageGen is optional.** With only a description, generate an original concept sheet for reference. With an existing design, ImageGen can propose missing sides, a back or a sharper portrait. Use the [reference prompts](references/imagegen.md). Keep generated views labeled as estimates. Prefer supplied views whenever the images disagree. A user who wants only their own artwork can omit all generated views.
3. For the included fitter, use upright, fully visible adults with relaxed arms, a clean matte or transparency, and enough separation to see each limb. For a different pose, use a measured bind pose or prepare a suitable additional view first. If body parts or angles are hidden, identify what has to be inferred.

## Build the asset

Let `S` be the directory containing this file, `F` the Flexscript checkout, and `OUT` a new build folder. Set `SHEET` to the front sheet and `FLEX` to the current compiler. Use Python 3, NumPy and OpenCV for asset compilation. Runtime geometry, motion and rendering are Flexscript.

```sh
cd "$F"
mkdir -p "$OUT"
python3 -B "$S/scripts/draft.py" --sheet "$SHEET" --out "$OUT/fit.json"
```

- Review the draft against the image. Correct landmarks and boundaries in pixels. Split the silhouette into overlapping volumes at real garment, anatomy and prop boundaries. Check thickness against a profile. Separate sleeves, palms, thumbs, soles, hair and objects whose parallax matters. The draft estimates joints and proportions. It cannot identify a person's gear or expression.
- Add calibrated side and rear charts where available. Hide occluded areas from the texture sampler. Use small local material swatches for concealed cloth or hair. Keep faces, insignia, pockets and straps on the correct surfaces. Use [the Port Seta fit](references/port-seta.json) as a worked example only for its matching sheet.
- Rebuild after edits. Pass `--view name=PATH` once for each calibrated supplementary source.

```sh
python3 -B "$S/scripts/fit.py" --sheet "$SHEET" --guide "$OUT/fit.json" --out "$OUT/people.fcast"
python3 -B "$S/scripts/build.py" --root "$F" --compiler "$FLEX" --out "$OUT" --web "$OUT/people.fcast"
"$OUT/render" --cast "$OUT/people.fcast" --out "$OUT/front.png"
python3 -B "$S/scripts/check.py" --sheet "$SHEET" --guide "$OUT/fit.json" --render "$OUT/front.png" --out "$OUT/metrics.json"
"$OUT/render" --cast "$OUT/people.fcast" --view 1 --actor 0 --turn 32 --mode 1 --width 750 --height 1000 --photo --stats --out "$OUT/studio.png"
```

## Verify and hand off

- When the user wants to inspect the match, append `--compare "$SHEET"` to the build command. This includes the source in the offline HTML. Open **Compare**, choose a portrait or body and drag the divider. For a page that will be shared without the original, omit that option.
- With Node installed, run `node "$S/scripts/verify.mjs" "$OUT/viewer.html" "$OUT/people.fcast"` to check the embedded bytes, invalid inputs, posing, scene cleanup and geometry uploads.
- Compare faces, hands, shoulder-to-head ratio, trouser width, hems and shoe contacts at identical scale. Correct the guide and re-render. Silhouette IoU and foreground pixel differences assess the registered projection only. Report the scope of any measurements.
- Inspect both profiles, the back, a head turn and at least two full walking strides. **Walk** starts playback on selection. **Travel** follows one person around the stage. Confirm that the legs move on screen, pause and resume, and check the feet and any carried items at both extremes. Inspect clay mode for holes, flattened faces and detached objects. Check a freshly lit photo for seams, highlights and shadows. Confirm the method the engine actually selected before claiming path tracing. Watch the settled and walking geometry, acceleration builds, dispatches and presentation bytes.
- For a motion preview, show playable footage sampled from the rig. Use the [loop export](references/fitting.md#export-a-walk) for clients that cannot run the viewer. Label single frames as poses. Test the actual playback controls.
- Keep the renderer independent of the concept sheet. The reference material contains captured lighting. Studio mode relights the textured shape. The optional source comparison is a separate image. Never substitute a concept image, a billboard or a screenshot for a 3D render.
- Give the user the editable guide, `.fcast`, openable offline viewer and verified native renders. Include provenance for any generated views and state limits on hidden details and close-ups. Avoid promising identical unseen angles or facial animation. For app integration, use [the retained rig workflow](references/fitting.md#use-in-a-flexscript-application).
