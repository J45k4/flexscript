# Flexscript 3D effects

Import `libs/fx.flex` in a game that uses the shared renderer. The native
passes run on Linux with OpenGL 4.5. All built-in effects shaders are authored in typed SetaScript. Generated
OpenGL sources are embedded in the binary, so no runtime shader files are
needed. The CPU simulation can be imported separately. The WGSL target
compiles the same shaders. The effects host currently uses native OpenGL.

## Editing shaders

Edit the `.seta` files in [the effects library](../libs/fx/shaders),
[Eclipse](../examples/eclipse) or [the tests](../tests/fx). Run
`python3 scripts/fx-shaders.py` from the repository root, then rebuild your
application. The script builds the checkout's shader compiler in a temporary
directory, emits both WGSL and GLSL and updates the generated
`shaders-compiled.flex` files. Set `FLEX_COMPILER` to choose a bootstrap
compiler. Use `python3 scripts/fx-shaders.py --check` to check freshness.

## Eclipse

The traveller, cloak, causeway and obelisks use the normal packed mesh draw
path. A fullscreen shader constructs the sky, distant ridges, portal and
water with procedural reflections. That background is specific to this
camera. A 3D noise volume drives a 24-step mist pass. A compute shader
evaluates 6,500 ember trajectories, then a single instanced draw adds them
before the four-scale bloom and film curve.

From the repository root with a current Flexscript compiler and a desktop session:

```sh
mkdir -p build/eclipse
build/flexscript-head examples/eclipse/main.flex -o build/eclipse/demo
export FLEX_RENDER_BACKEND=gl
build/eclipse/demo
build/eclipse/demo --width 3840 --height 2160 --capture build/eclipse/eclipse.png
```

Escape closes the interactive window. Set `--time` in milliseconds to seek.
A capture uses a hidden window. To encode seven seconds at 30 fps with FFmpeg,
allow about 1.3 GB for temporary frames.

```sh
frames=$(mktemp -d)
build/eclipse/demo --time 0 --frames 210 --width 1920 --height 1080 --sequence "$frames/frame"
ffmpeg -framerate 30 -i "$frames/frame%d.ppm" -c:v libx264 -preset fast -crf 15 -pix_fmt yuv420p -movflags +faststart build/eclipse/eclipse.mp4
```

## Adding effects to a game

Use [Particle studio](../examples/fx-editor/README.md) to author an FXPA file.
[Game integration test](../tests/fx/game.flex) is an executable example using
a perspective view. It checks an angled camera, HDR output, occlusion,
post-processing and a file produced by the editor. The following excerpt
assumes a live renderer device, current perspective `render_view`, matching
pixel dimensions. Check every allocation and draw
for failure in production.

```flex
// Once
let asset=fx_asset_load("fountain.fxpa");
let sim=fx_sim_new(4096);
let sprites=fx_sprites_new(d);
let hdr=render_hdr_target(d,w,h);
let depth=render_depth_target(d,w,h);
let post=fx_post_default(d,w,h);

// Each frame
render_color_depth(hdr,depth);
render_begin(d,hdr,w,h);
// Draw the game's opaque meshes here using render_view_matrix(view).
render_color_depth(hdr,0);
fx_sim_step(sim,asset,dt_ms);
fx_sprites_draw(sprites,sim,view,depth,x_mm,y_mm,z_mm);
fx_post_view(post,view);
fx_post_draw(post,hdr,depth,0);
// Draw UI, then present the window.
```

- The scene and depth targets
  are single-sample. Recreate both targets and the post chain on resize.
- Detaching depth leaves the HDR framebuffer bound and restores its own
  depth/stencil buffer. The opaque depth remains in the borrowed texture.
  Draw ordinary depth-tested geometry before detaching. Pass 1 uses blend
  modes 1 straight alpha, 2 additive or 3 premultiplied via `render_material_blend`.
  `render_color_aux(hdr,aux)` temporarily adds a second output at location 1.
  Detach with zero before sampling the auxiliary target.
- The sprite pass submits simulation records in emission order, using per-instance
  vertex attributes, uniform block 4 and texture units 0–1. It supports rotation, velocity stretching,
  opacity, additive light and soft depth fades. Set a borrowed texture with
  `fx_sprites_atlas(sprites,texture,cols,rows)` for a flipbook, indexed from
  bottom left. Texture zero selects radial falloff. The mesh hint falls back
  to a billboard. Supply custom geometry for mesh particles. Alpha blending
  can show ordering artifacts where translucent particles overlap.
- For the separate [GPU ember emitter](../libs/fx/gpu.md) call
  `fx_gpu_perspective(g,render_view_matrix(view),near_mm,far_mm)` on camera
  changes. This copies the matrix and linearizes standard GL perspective depth.
  `fx_gpu_camera` switches back to the fixed-axis linear-depth mode used by Eclipse.
- For local mist use `fx_volume_new(d)`, `fx_noise_volume` and
  `fx_volume_draw`. Supply a camera-to-world transform in metres. Call
  `fx_volume_projection(v,near_mm,far_mm,tan_half)` with the tangent in
  thousandths and near zero for linear depth. Use
  `fx_volume_ring(v,x,y,z,radius,density)` for the light in millimetres
  and density in thousandths. The additive pass approximates light scattering without shadowing.
- Close with `fx_sprites_close`, `fx_sim_free`, `fx_asset_free`, `fx_post_close`,
  `render_color_target_close(hdr)` and `render_target_close(depth)`.
  Close the GPU emitter, volume via `fx_volume_close` and 3D texture if used. Close the
  device last. Released CPU pointers cannot be reused.

## Post-processing controls

Use `fx_post_set(post,"bloom",350)` and similar calls. Exposure, bloom,
saturation, fog, distortion, ambient occlusion (`ao`), reflections and
shutter use thousandths. Focus is a fraction of far distance in thousandths.
Aperture scales the blur radius, capped at 16 pixels. Motion blur uses a
single supplied screen displacement (`motionX`, `motionY`) in pixels.
`fringe` sets radial color separation in pixels. Screen-space reflections
use depth derivatives and cannot show offscreen objects. Bloom, film
mapping, vignette and dither run by default. The other effects are opt-in.

See [asset format and curves](../libs/fx/particles.md) and
[beams, trails, decals and shockwaves](../libs/fx/geometry.md).
Run `tests/fx/run.sh` for the CPU, GL, editor and showcase checks.
Set `FLEX_COMPILER` to select another current compiler.
