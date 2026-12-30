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
and the [SDK canvas adapter](../../../libs/engine/web.js). The renderer
requests WebGPU first, then WebGL 2 and finally the software rasterizer.
No web server is required.

- Slide **Sun angle** towards the left to light the kettle and backsplash,
  or to the right to bring the light across the table.
- Try **Closed**, **Ajar**, **Parted** and **Wide** curtains from the **Window** camera.
- Switch **Fill light** between **Cool sky**, **Balanced** and **Warm oak**.
  Watch the shaded plaster above the stove. The colour changes while the
  sharp shadows on the table stay in place.
- Click a surface to focus the lens. Select **Refine** for a sampled exposure,
  then **Save PNG**. Moving the light, switching cameras or changing the
  curtains cancels an unfinished photo. The viewer stays idle between edits.

The page sizes its image for the display up to 1,440 pixels wide. Append
`?width=1920` to choose a width from 320 to 2,048, rounded to eight pixels.
Software previews use fewer pixels. A photo integrates 16 samples on HDR
graphics devices, four on software, or captures the displayed frame on an
adapter without floating-point targets.

## Render a PNG

```sh
mkdir -p build/render
FLEXSCRIPT_LIB="$PWD/libs" flexscript examples/render/kitchen.flex -o build/render/kitchen
build/render/kitchen --width 800 --samples 1 --stats
build/render/kitchen --live
build/render/kitchen --view 1 --curtains 1 --sun 744 --samples 16 --capture build/render/window.png
build/render/kitchen --view 2 --aperture 11 --samples 16 --capture build/render/breakfast.png
build/render/kitchen --view 3 --sun 78 --samples 16 --capture build/render/stove.png
```

In the native window, use **1–4** for cameras, **Left/Right** for the sun,
**C** for the curtains, **F** for fill light and the wheel to zoom. Click
to focus and press **P** to write the selected capture path. **Esc**
closes the window.

The default is an offscreen 1,280 × 800 image with eight samples, written
to `build/kitchen/sunroom.png`. Use `--capture PATH`, `--width W` and
`--height H` to change it. `--software` forces the Flexscript rasterizer.
The GPU and software filters differ. High sample counts can take several
minutes on a software graphics driver.

To reproduce the photograph at the top of this page, run the following
on a device with floating-point render targets.

```sh
build/render/kitchen --width 2304 --samples 96 --shadow 4096 --softness 7 \
    --focus 3710 --aperture 13 --capture build/render/sunroom.png
```

| Option | Meaning |
| --- | --- |
| `--view 0..3` | Room, window, breakfast, stove |
| `--sun 0..1000` | Sweep the direction, elevation and colour of daylight. Default 867 |
| `--curtains 0..3` | Closed, ajar, parted, wide. Default 2 |
| `--fill 0..2` | Cool sky, balanced, warm oak. Default 1 |
| `--zoom 500..3000` | Focal length multiplier in thousandths |
| `--samples 1..256` | One preview or a sampled exposure |
| `--focus MM`, `--aperture MM` | Focus distance along the camera axis and lens radius. Each view has a preset focus |
| `--shadow 32..4096`, `--softness 0..500` | Shadow map width and sampled sun radius in milliradians |
| `--exposure 1..4000` | Exposure in thousandths |
| `--haze 0..1000`, `--forward 0..900` | Air extinction per metre and forward scattering in thousandths |
| `--indirect MM`, `--occlusion 0..2000`, `--bounce 0..1000` | Contact lighting radius, shadow strength and diffuse colour return |

`--stats` submits a first frame, an idle frame and a small rotation of one
lemon. It checks that idle does no transform, upload or draw work and that
the edit moves just the fruit, stem and leaf without uploading geometry.
It restores the pose before the photo.

## Lighting and construction

[Folded cloth](textiles.flex) follows a sampled pleat profile with a stitched
hem. Changing the curtains switches between retained groups. Each casts a
full shadow while a thin diffuse material lights the fabric from behind.
The sun and window bars determine where bright patches and shadows fall.
A shadow-map ray march estimates scattering in the air.

The [light probe and garden](daylight.flex) are separate. A room panorama
lights reflective surfaces. Beyond the window, a nearby layer of foliage
moves relative to distant hills when the camera changes.

[`kitchen_window`](scene.flex) sets the power of four rectangular lights.
Two simulate cool skylight from the window and the next room. Two weaker,
warmer lights approximate light reflected by the tabletop and sill. Closing
the curtains reduces the diffuse light from the window and both warm lights.
Changing only the fill keeps the same sun, exposure, materials and shadow map.

The optional screen-space filter estimates contact shadows and colour
from visible neighbours. Offscreen surfaces cannot contribute to this
estimate. See the [rendering guide](../../../libs/engine/README.md)
for material units, the lighting model and device differences.
