# GPU embers

Use a native OpenGL 4.5 renderer. The SetaScript stages are embedded at build time. Import
`libs/fx/gpu.flex` and create one emitter per portal. Check creation for zero
and inspect `gui_error` on failure.

```flex
let g=fx_gpu_new(d,4096);
// Each frame, after opaque rendering and detaching the sampled depth texture
fx_gpu_draw(g,time_ms,width,height,render_target_texture(depth));
// Before render_close
fx_gpu_close(g);
```

The current draw framebuffer receives additive RGB and keeps its alpha. Supply a
matching single-sample 2D texture with comparison disabled. Store linear forward
distance divided by 100 in red or depth, clearing empty pixels to 1. Draw before
bloom and tone mapping. The pass sets the viewport, binds texture unit and SSBO
slot 3 and its own VAO, and leaves blending, depth testing, culling and the
program disabled. The blend equation and factors remain ADD, ONE, ONE.

The compute pass evaluates seeded trajectories at absolute elapsed milliseconds,
so seeks and repeated frames are deterministic. It writes 48 bytes per instance.
A storage and vertex attribute barrier precedes a single instanced triangle strip draw.
No per-frame particle data crosses the CPU boundary.

Optional controls below show the defaults. Positions and distances use
millimeters with 1000 mm per scene unit. Multipliers use 1000 for unity.

```flex
fx_gpu_emitter(g,0,3000,0,2700);    // center XYZ and radius in the XY plane
fx_gpu_style(g,1000,1000,1000);    // time scale, size, HDR brightness
fx_gpu_camera(g,0,2000,10000,460); // XYZ and 1000 * tan(vertical FOV / 2), facing -Z
fx_gpu_depth(g,100000,350);        // distance at depth 1 and soft fade width
```

Run the headless test with a current compiler.

```sh
build/flexscript-head tests/fx/gpu.flex -o /tmp/fx-ember-test
/tmp/fx-ember-test
```
