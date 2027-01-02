# Generating references with ImageGen

ImageGen can supply the **first concept picture** from a description, extra views of a supplied design, or a more detailed portrait. It is an optional authoring step. The compiled Flexscript scene runs offline. If the user supplies all views or wants a source-only fit, skip generation.

Use the built-in ImageGen tool and the current imagegen skill when available. Start with a new image for a new design. For additional views, inspect the original and provide that image as a visual input on every call. Use an input path or the appropriate recent conversation image. Refer to each input by its role. Keep the original unchanged. Save each result with its exact prompt and mark it as generated in the guide. Never present an inferred view as evidence of what an unseen surface actually looks like.

## Start from a description

Use a prompt like this, replacing the bracketed details. A single person gives the most pixels per face.

> Make one photorealistic full-length costume reference photograph of an original adult [role, age, build, face, hairstyle]. They wear [specific garments, materials, accessories and which side each item sits on]. Relaxed standing pose, front view, eyes looking ahead, arms loose with daylight between torso and hands, feet slightly apart. Show the crown through both soles with clear space on every side. Camera at waist height, distant long lens, verticals parallel. Soft diffuse studio light, minimal cast shadow. Seamless plain light neutral background with strong contrast against clothing. Natural skin, pores, hair strands, seams, folds and wear. No labels, vignette, extra poses, depth blur or scenery.

For a lineup, give the number and order of distinct adults, their relative heights, and equally spaced positions on a common floor. Request enough room between silhouettes. Pick the most faithful image and use it as the master for every subsequent step. Retain the exact raster dimensions. Measure each new result independently.

## Complete a partial design

For a matching side or rear view, change only the requested angle each time.

> Image 1 is the master design. Produce a photographic reference of [person or ordered list] in [strict profile facing the RIGHT edge of the page, one eye visible / strict profile facing LEFT / straight rear view]. Rotate the body, head and shoes together. Keep the exact identities, jaw and nose profiles, hairstyle, age, build, stance, handedness, hems, pockets, garment colors, graphics, shoes and accessories from image 1. [List visible design details and which side carries each item.] Same camera height, framing and soft light. Each full silhouette and both soles visible on a plain light matte, no labels. Preserve asymmetry and keep the same objects on the same anatomical sides.

Check where stripes, printed text, a bag strap, a watch and closures land. Reject duplicate people, missing equipment and swapped sides. If the user already supplied a rear view in the main sheet, set the corresponding `back.image` to `sheet` and measure it directly. In the included Port Seta fit the courier's back comes from the original sheet. The other three backs and both profiles are estimates.

## Increase facial detail

> Image 1 is the master. Make a tight, sharp photographic head-and-neck reference of [specific person]. Reproduce the same head angle, gaze, eye spacing, mouth corners, nose shape, complexion, age, hairline, expression and directional light. Keep the entire hairstyle, ears, jaw and base of the neck inside the frame. Include natural skin texture, small marks and individual hairs. Do not retouch, beautify, change features or add accessories. Plain matching background.

Register the supplemental image to the original at pupils, eyelids, brow ends, nostrils, lips, jaw, hairline and ears. Use `detailMap` and `detail` from [the fitting guide](fitting.md#supplemental-views) to transfer fine detail. Start with `band` zero. Increase it cautiously if alignment is good. Check for double eyelids, doubled nostrils, changed gaze and invented marks. With an incompatible portrait, omit that map or generate a more faithful one. The primary face remains the reference for judging the result.

## Save a reproducible fit

Keep the source, supplementary images, prompt text, editable JSON and measurements together in the user's working area. Generated results can vary between requests. The same saved inputs can be recompiled without generating anything. In handoff notes distinguish the original design, generated views and actual engine renders.
