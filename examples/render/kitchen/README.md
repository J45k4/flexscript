# Sunroom

A retained Flexscript kitchen lit through a divided casement. The same
[scene](scene.flex) runs in the [native photo tool](../kitchen.flex)
and the [browser viewer](../kitchen.html). Both build the room, furniture,
plants, breakfast and light probe locally. The example uses no downloaded
assets or external rendering engine.

![Morning sun through linen curtains, a farmhouse sink and a table set for breakfast](../sunroom.webp)

## Try the room

Run from the root of a writable checkout or unpacked library bundle with a
matching compiler on `PATH`. If using a local compiler, substitute its path
for `flexscript` in both commands.

```sh
mkdir -p build/render
flexscript examples/render/kitchen-page.flex -o build/render/kitchen-page
build/render/kitchen-page --compiler flexscript
```

Open `build/render/sunroom.html` directly. It embeds the WebAssembly module
and the [SDK canvas adapter](../../../libs/engine/web.js), including its
WGSL shader. No web server is required. On a compatible WebGPU device the
status line shows **rays** and a sample count. The engine can also use
WebGPU raster, WebGL 2 or the software rasterizer.

- Choose **Walk** to start in the open aisle. This requests mouse lock
  right away. Move the mouse to turn without holding a button. Use **WASD**
  to walk around the furniture. Press **Esc** to release the mouse and
  restore the previous camera.
- If an embedded viewer blocks capture, the footer says **Mouse unlocked**.
  Moving over the image still turns the camera, up to the edge of the
  canvas. Click the image to retry capture. On touchscreens, drag to turn.
- In the four presets, drag to turn in place, click to focus and scroll
  to zoom. Hold **W/S** to move forward or back and **A/D** to step
  sideways. Travel is bounded around each viewpoint. Press **1–4** to
  return to the Room, Window, Breakfast or Stove camera.
- Slide **Sun angle** towards the left to light the kettle and backsplash,
  or to the right to bring the light across the table.
- Try **Closed**, **Ajar**, **Parted** and **Wide** curtains from the **Window** camera.
- Switch **Fill light** between **Cool sky**, **Balanced** and **Warm oak**.
  Watch the shaded plaster above the stove. The colour changes while the
  sharp shadows on the table stay in place.
- Click a surface to focus the lens. Select **Refine** for a sampled exposure,
  then **Save PNG**. Moving the light, switching cameras or changing the
  curtains cancels an unfinished photo.

The page sizes its image for the display up to 1,440 pixels wide. Append
`?width=1920` to choose a width from 320 to 2,048, rounded to eight pixels.
During movement the WebGPU ray preview can trace fewer lighting paths
while keeping the same framing, materials and four indirect bounces.
The status line shows the lighting grid when it is smaller than the canvas.
Stop to accumulate up to 64 samples at full density, then the viewer idles.
**Refine** starts a separate full-detail exposure. The presenter selects
64 samples with WebGPU path tracing, 16 with HDR rasterization, four on
software, or saves the displayed frame without floating-point targets.
The status line identifies the method used for the photo.

To benchmark the embedded shader on a physical GPU, run the Chromium
harness after building the page. It times 61 camera steps at full and
adaptive sampling density, waits for WebGPU completion and compares the
lighting in motion, on release and after convergence at the same pose.
It also checks idle work, one lemon edit and photo cancellation. The
optional prefix saves PNGs.

```sh
FLEXSCRIPT_RAY_CAPTURE=build/render/web node tests/render/browser.mjs build/render/kitchen.wasm chromium --hardware --rays --photo
node tests/render/browser.mjs build/render/kitchen.wasm chromium --hardware --mouse
```

## Render a PNG

```sh
mkdir -p build/render
FLEXSCRIPT_LIB="$PWD/libs" flexscript examples/render/kitchen.flex -o build/render/kitchen
build/render/kitchen --stats
build/render/kitchen --width 800 --samples 1 --stats
build/render/kitchen --live
build/render/kitchen --view 1 --curtains 1 --sun 744 --samples 16 --capture build/render/window.png
build/render/kitchen --view 2 --aperture 11 --samples 16 --capture build/render/breakfast.png
build/render/kitchen --view 3 --sun 78 --samples 16 --capture build/render/stove.png
```

In the native window, hold **W/S** to move forward or back and **A/D** to
step sideways. Travel is bounded around each camera position. Press **1–4**
to reset to a camera, **Left/Right** to move the sun, **C** for the curtains,
**F** for fill light and use the wheel to zoom. Drag to turn, click to focus and press
**P** to write the selected capture path. Moving during a photo cancels
the exposure. **Tab** toggles the shared [first-person controller](../../../libs/engine/README.md#first-person-controls).
Move the mouse to look around without holding a button. On systems without
relative pointer support the cursor can reach the window edge. **Esc**
closes the window.

On a compatible Vulkan GPU the engine traces and denoises shadows and
reflections while you move. Stop and watch the shadow under the table
and the highlights on the kettle refine over 64 samples. The window then
waits for input. [Interactive ray tracing](../../../libs/engine/README.md#interactive-ray-tracing)
is automatic across retained scenes. On other devices the same room uses
the raster preview.

The default is an offscreen 1,280 × 800 image written to
`build/kitchen/sunroom.png`. Use `--capture PATH`, `--width W` and
`--height H` to change it. With no sample count or `--samples 0`, the
engine chooses 64 samples for path tracing, 16 for HDR rasterization
or four on software. `--samples 1` saves a fast preview. `--software` pins
the Flexscript rasterizer. High sample counts on software can take
several minutes.

The native photo tool prints the method used for each image. With
`ENGINE_AUTO`, a compatible still of eight or more samples can use the
Vulkan path tracer or the embedded gfx1201 HSA tracer, even when OpenGL
presents the window. Both handle direct shadows and indirect bounces across the full
room. When a device, feature or memory limit rules it out, the tool
reports why and the engine renders the exposure by rasterization.
See [automatic photography](../../../libs/engine/README.md#automatic-photography)
for the selection policy.

The reference at the top was rendered on a Radeon RX 9070 XT with HSA.
The same settings can now select Vulkan and yield a different image.
The wider lens shows the floor
under the table. The cool fill preset lets the oak return warm light
through traced bounces.

```sh
build/render/kitchen --width 2304 --samples 192 --softness 7 --focus 3710 \
    --aperture 13 --zoom 900 --fill 0 --haze 34 --exposure 1220 --stats \
    --capture build/render/sunroom.png
```

| Option | Meaning |
| --- | --- |
| `--view 0..3` | Room, window, breakfast, stove |
| `--sun 0..1000` | Sweep the direction, elevation and colour of daylight. Default 867 |
| `--curtains 0..3` | Closed, ajar, parted, wide. Default 2 |
| `--fill 0..2` | Cool sky, balanced, warm oak. Default 1 |
| `--zoom 500..3000` | Focal length multiplier in thousandths |
| `--samples 0..256` | Automatic (0), preview (1) or an explicit sample count (2–256) |
| `--focus MM`, `--aperture MM` | Focus distance along the camera axis and lens radius. Each view has a preset focus |
| `--shadow 32..4096`, `--softness 0..500` | Shadow map width and sampled sun radius in milliradians |
| `--exposure 1..4000` | Exposure in thousandths |
| `--haze 0..1000`, `--forward 0..900` | Air extinction per metre and forward scattering in thousandths |
| `--indirect MM`, `--occlusion 0..2000`, `--bounce 0..1000` | Raster contact lighting radius, shadow strength and diffuse colour return |

`--stats` submits a first frame, lets the image settle, then submits an idle
frame and a small rotation of one lemon. It checks that idle does no transform,
upload, dispatch or draw work and that
the edit moves just the fruit, stem and leaf without uploading geometry.
It restores the pose before the photo. The final line for a traced photo
includes the path count, bounce limit, tile count and peak device storage.

To time a moving camera on hardware with Vulkan ray queries, run the same
scene through the [benchmark](../../../tests/render/ray-kitchen.flex).
It also saves the first, moving, released and refined frames in `build/render`.
The last three images have identical framing. Add `--adaptive` to let the
engine fit the lighting grid to the frame budget. Use `--target-us` to
change that budget from 16,667 microseconds. Omit `--window` to exclude
the presentation copy, or omit `--save` to skip PNG output.

```sh
FLEXSCRIPT_LIB="$PWD/libs" flexscript tests/render/ray-kitchen.flex -o build/render/ray-kitchen
SDL_VIDEODRIVER=offscreen build/render/ray-kitchen --window --save
```

## Lighting and construction

[Folded cloth](textiles.flex) follows a sampled pleat profile with a stitched
hem. Changing the curtains switches between retained groups. Each casts a
full shadow while a thin diffuse material lights the fabric from behind.
The sun and window bars determine where bright patches and shadows fall.
The raster preview estimates scattering in air with a shadow-map ray
march. The traced photo samples a point along each camera ray and tests
its visibility to the sun.

The [light probe and garden](daylight.flex) are separate. A room panorama
lights reflective surfaces. Beyond the window, a nearby layer of foliage
moves relative to distant hills when the camera changes.

[`kitchen_window`](scene.flex) sets the power of four rectangular lights.
Two simulate cool skylight from the window and the next room. Two weaker,
warmer lights approximate light reflected by the tabletop and sill. Closing
the curtains reduces the diffuse light from the window and both warm lights.
Changing only the fill keeps the same sun, exposure, materials and shadow map.

The full-quality raster preview also builds a world-space opacity field
for skylight and local lights. The tabletop can shade the floor even
when the tabletop is out of view. A screen-space filter adds contact
detail and colour from nearby visible surfaces. The traced photo uses
ray intersections for this lighting. The original meshes are shared
by both methods. See the [rendering guide](../../../libs/engine/README.md)
for material units, the lighting model and device differences.
