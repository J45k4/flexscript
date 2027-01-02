# Shared 3D renderer

## Building a 3D application

Start with `import "engine";` and `ENGINE_AUTO`. Build a persistent scene of
groups and mesh instances. Animate a group's local pose to move every child.
The SDK maintains the world transforms, bounds, visible set, display detail,
GPU caches, draw order and lighting passes. Applications that share this
code benefit when they rebuild with an updated SDK.

For people, add `import "human";` and attach each [character](../libs/human/README.md)
once. `human_clone` copies a design into an independent profile. Change the
measurements, clothes or colours and call `human_sync`, or advance a motion
with `human_step`. The rig keeps its attachments as the body changes.
The [Atelier studio](../libs/human/README.md#try-atelier) lets you compare
four builds, check both sides of an outfit and export the selected person
as Flexscript or a profile.

For a mix of ordinary materials and custom effects, call `engine_passes(e)`
before creating meshes or nodes. Keep `engine_add` and `engine_pbr` for
opaque surfaces. Use [typed Flexscript functions](flex-pipelines.md#shading-a-material)
with `engine_pipeline` for special materials, procedural geometry or
post-processing. Both kinds of surfaces share the scene's lighting,
environment, soft shadows and display transform on desktop OpenGL,
WebGPU and WebGL 2. Try [the three finishes](../examples/render/materials.flex)
or see the [programmable scene API](../libs/engine/README.md#programmable-passes)
for supported effects, texture updates, instancing and image compositing.

For a breakable object and deformable ground, see
[Impact](../libs/game/destruction/README.md). It uses the same scene
on native and browser targets. Add `import "engine/destruction.flex";`
to use the fragment and terrain helpers.

This native program renders one image. Positions and dimensions are
millimetres, angles are millidegrees, and the camera looks along negative Z
by default. The same geometry and lighting calls work in WebAssembly.

```flex
import "engine";

fn main() {
    let e=engine_create(960,600,64,ENGINE_AUTO);
    if !e {return 1;}
    let pivot=engine_group(e,0);
    let gold=engine_pbr(e,0xffcb73,940,230,200,0,0);
    let bead=engine_sphere(e,230,48);
    let i=0;
    while i<12 {
        let spoke=engine_group(e,pivot);
        let id=engine_add(e,spoke,bead,gold);
        engine_position(e,id,1570,0,0);
        engine_rotation(e,spoke,0,0,i*30000);
        i=i+1;
    }
    engine_rotation(e,pivot,15000,31000,0);
    let ok=engine_photo(e,"orbit.png",ENGINE_AUTO,18,5000,50);
    engine_close(e);
    return !ok;
}
```

The default scene gets a key light, contact shadows and a filmic display
curve on capable devices. A glossy finish like the gold above brings in
the SDK studio reflections automatically. Use `engine_sun`, `engine_emitter`,
`engine_environment` or `engine_effects` to direct the lighting yourself.

Use `engine_render(e)` to draw the current view. With `ENGINE_AUTO`,
compatible GPUs trace shadows, reflections and indirect light during
camera motion. Linux x86-64 and [Windows x64](windows.md#vulkan-ray-tracing)
use Vulkan ray queries. In browsers, WebGPU compute shaders traverse
acceleration trees built by Flexscript in Wasm.
Both tracers support fixed-topology edits through `engine_update_mesh`,
including the flexible sections at a character's elbows, knees and hips.
Both paths support [refractive glass](../libs/engine/README.md#refractive-glass)
and [alpha blending](../libs/engine/README.md#alpha-blending) in previews
and photos. Use `engine_glass(e,0x8acfdc,1520,50,10)` for a 10 mm tinted
pane with index 1.52. The engine handles reflection, refraction, absorption
and coloured shadows across layers. See the [glass study](../examples/render/glass.flex)
for curved lenses. For straight-through opacity, use `engine_surface` and
`engine_cutout(e,material,-1)` to multiply it by texture alpha.

The renderer keeps the same bounce limit and lighting during movement.
Use `engine_interacting(e,1)` while dragging and clear it on release.
Adaptive ray previews can sample lighting on a smaller grid while keeping
surfaces, picking and reprojected history at the display resolution.
Inspect `ENGINE_RAY_WIDTH` and `ENGINE_RAY_HEIGHT` with `engine_stat` to
see that grid. Once the view stops, successive frames refine shadows and
edges with up to 64 samples.
In an event-driven viewer, poll for input between frames and request
another frame while `engine_refining(e)` is true. Redraw on edits and
window events even after refinement ends. Use `engine_preview_method_name(e)`
to check how the frame was drawn and `engine_preview_samples(e)` to
track progress. See [interactive ray tracing](../libs/engine/README.md#interactive-ray-tracing)
for eligibility, fallbacks and the difference between rendering and presentation.

`engine_capture` copies the last frame. For a finished still use
`engine_photo` or `engine_expose` with `ENGINE_AUTO` as the sample count.
The engine chooses the capture method and the number of samples together.
On compatible hardware it traces light through the full scene,
including geometry outside the view. It keeps the interactive device
alive. Other devices use sampled rasterization with world-space soft
shadows. Check `engine_photo_method_name(e)` after the exposure. See
[automatic photography](../libs/engine/README.md#automatic-photography)
for the hardware, feature and memory checks.

For a native window, replace `engine_create` with
`engine_open("Orbit",960,600,64,ENGINE_AUTO)` and call `engine_render(e)`
inside `while engine_update(e) { ... }`. In a browser, connect the
[canvas host](../libs/engine/web.js) once and call `host.render()` after
animation updates. When motion ends, call `await host.refine()` or keep
rendering while `host.refining`. Use `await host.expose()` for a full-detail
photo. The host chooses WebGPU compute, WebGPU raster, WebGL 2 or software
according to the scene and device. An explicit `ENGINE_WEBGPU` pins raster
rendering. Check `engine_preview_method(e)` and `engine_photo_method(e)`
to distinguish the two WebGPU paths.

For a first-person view, create `let fps=engine_fps_create(e);` and
call `engine_fps_attach(fps,player,1650)` once. The eye follows the
player's pose at a local height of 1,650 mm. Games keep their own
[movement and collision](game.md#attach-a-first-person-camera).
Viewers can use [built-in walking](../libs/engine/README.md#first-person-controls)
as in Sunroom's **Walk** mode.

See the [engine guide](../libs/engine/README.md) for materials, lights,
HDR probes, camera controls, photo settings, resource limits, picking,
profiling and backend capabilities. [Meridian](../examples/render/orrery-scene.flex)
is a complete animated orrery. It uses the engine's
[studio backdrop and matching strips](../libs/engine/README.md#geometry-and-surfaces)
for the reflective floor and wall. See a [sample exposure](../examples/render/meridian.webp).
Its [native](../examples/render/orrery.flex)
and [browser](../examples/render/orrery.html) hosts share the same scene.
For an interior, try [Sunroom](../examples/render/kitchen/README.md).
It uses a moving sun, backlit linen, light scattering and diffuse contact
shading to light a [kitchen](../examples/render/sunroom.webp).
For applications that need direct control of custom shaders or passes, the
[context API](#context-based-application-renderer), [game adapters](game.md#draw-a-scene)
and [RDNA4 film API](#native-rdna4-scene-engine) remain available.

## Native RDNA4 scene engine

Use [the RDNA API](../libs/render/path/README.md) for a shared game,
interactive and offline scene. The [minimal example](../examples/orbit/minimal.flex)
renders the same world twice with picking, then exports multilayer OpenEXR.
The [Periapsis guide](../examples/orbit/README.md) covers assets, physics,
camera animation, color, replay and distributed rendering.
[Tidekeeper](../examples/tide/README.md) uses the same engine for SPH water,
granular contact, silk, refraction and caustics.
These paths use ordinary Flexscript device functions compiled directly to
gfx1201 code objects and dispatched over HSA.

Run `examples/orbit/build.sh build/demo minimal` and then `build/demo/minimal`
for a headless raster PNG, a path-traced PNG and a linear EXR. To integrate
the renderer into an existing program, use the `kernels` target and import
[rdna.flex](../libs/render/rdna.flex). The host can supply its own window or run headlessly.

## Context-based application renderer

The renderer accepts caller-owned vertex/fragment shader source and geometry.
SetaScript shader modules compile through the installed compiler to GLSL,
GLSL ES or WGSL. The native backend consumes GLSL. The retained engine
ships [WebGL 2](../libs/engine/webgl.js) and [WebGPU](../libs/engine/webgpu.js)
adapters for its own SetaScript shaders. Setaworld keeps its custom browser
renderer and application-specific passes.

## Device and lifetime

`render_open(title,width,height,flags)` owns a native OpenGL 4.5 window with
4x hardware MSAA enabled by default (falling back to 1x if unavailable).
`render_open_msaa(title,width,height,flags,samples)` requests an explicit MSAA
sample count (`0..16`, with 1x fallback), `render_multisample(device,enable)`
toggles `GL_MULTISAMPLE` on desktop GL, and `render_samples(device)` returns
the active framebuffer sample count (`>= 1`).
`render_attach(gui_window)` uses an existing window and leaves it alive on
`render_close(device)`. `render_window(device)` returns the live GUI window handle.
Programs, vertex buffers/arrays, textures and depth targets created
through the renderer are tracked and released before the context. Close is
idempotent. A device remains a tombstone after closing so stale API calls can
return an error; callers should retain/reuse devices rather than repeatedly
creating them in a frame loop.

Failures return zero and expose `gui_error`; uniform lookup returns -1 when
absent. Raw `render_gl` results follow OpenGL (zero can mean success). Its
dispatch cache accepts **immutable symbol-name strings**. A valid context is
selected before using cached entry points, including after another device draws.
Caller-owned windows retain their normal GUI generation checks.

## Geometry and custom materials

`render_material(device,vertex_source,fragment_source)` compiles arbitrary GLSL.
`render_depth_variant(material,vertex_source,fragment_source)` supplies a matching
depth pass; custom vertex deformation can be shared between variants. Compilation
errors leave the renderer usable. `render_material_state(material,alpha,cull)`
sets straight-alpha blending and back-face culling. `render_material_depth(material,test,write)`
configures depth testing and depth writing (both enabled by default). Pass 0 is
opaque, pass 1 is alpha, and pass 2 uses the depth variant. Applications submit
transparent draws in their chosen order. `render_fullscreen(material,pass)` binds
the material and draws a vertex-less full-screen triangle using a lazily created
device VAO (for skyboxes and post-processing passes).

`render_mesh(device,stride,attributes,count)` accepts up to 16 vertex attributes.
`render_colored_mesh(device)` (`vec3 position`, normalized `u8x4 rgba`, stride 16)
and `render_shaded_mesh(device)` (adding `vec3 normal`, stride 28) construct the
two standard vertex layouts directly. Each descriptor is six 64-bit words:
location, component count, GL scalar type, normalized, byte offset,
integer-input flag. Integer shader inputs use `glVertexAttribIPointer`; floating
inputs use `glVertexAttribPointer`.
`render_mesh_upload(mesh,data,vertex_count,usage)` uploads interleaved vertices.
`render_mesh_draw(mesh,material,pass,first,count)` draws triangle lists (`mode=4`),
and `render_mesh_draw_mode(mesh,material,pass,mode,first,count)` draws arbitrary
GL primitive modes (`0..6`), bounds-checking the range and rejecting materials
from another device. `render_clear_color(device,r,g,b,a)` clears color buffer 0
and `render_finish(device,do_swap)` swaps or finishes offscreen draws (`glFinish`).
`render_array`, `render_buffer`, `render_upload`, `render_layout` and
`render_draw` provide the same primitives for existing retained-scene adapters.

`render_packed_mesh(device)` creates the 36-byte layout used by DrivePuppy's
procedural and baked meshes. Shader locations 0 through 3 receive a float3
position, a float3 normal, a float2 UV, and a uint selected by the application.
`render_packed_vertex` and `render_packed_box` append to a caller-owned buffer and
return the next vertex index. Inputs use thousandths. Reserve 36 bytes per
vertex and 36 vertices per box.

`render_texture_2d(device,width,height,channels,pixels,bytes,mipmaps,linear,wrap)`
creates a tracked unsigned-byte 2D texture (`1`=R8, `3`=RGB8, `4`=RGBA8) with
optional mipmaps, linear/nearest filtering, and clamp/repeat wrapping.
`render_texture_rgb8(device,width,height,pixels,bytes,mipmaps)` creates a tracked
RGB8 texture with linear filtering, clamp-to-edge wrapping, and optional mipmaps.
`render_read_rgb8(device,x,y,width,height,pixels,bytes)` writes RGB from the active
read framebuffer, bottom row first. Both accept tightly packed rows and restore
the OpenGL pixel-transfer state. To retire a texture before closing the device,
release it with `render_texture_close(device,texture)` (or `render_delete(device,4,texture)`).

`render_matrix(material,pass,name,matrix)` binds an ordinary GLSL matrix uniform.
`render_block(material,pass,name,binding,data,bytes)` owns/reuses uniform storage;
this supports the compiler's `sw_blockN` resources. Blocks for different passes
reuse a binding's buffer. `render_texture(material,pass,name,unit,target,texture)`
binds a caller-supplied texture; SetaScript sampler names are `sw_r4000+N`.
These names are compiler resource ABI, not application material IDs.

`render_depth_target(device,width,height)` creates a depth texture/FBO pair.
`render_begin(device,target,width,height)` binds/clears that target; a zero target
selects the window framebuffer. `render_target_texture(target)` returns its depth
texture handle (word 1) for a custom shadow sampler, and
`render_depth_compare(target,enable)` toggles linear hardware shadow comparison
(`GL_COMPARE_REF_TO_TEXTURE` / `GL_LEQUAL`) while preserving the active 2D texture
binding. The application chooses light cameras, shadow bias,
filtering and which objects cast/receive shadows. Close mesh/material/target
handles explicitly when they are retired, or let the device release remaining
GPU objects. The small handle allocations remain as stale-handle tombstones.

## Cameras and numbers

`render_camera(matrix,eye,target,up,width,height,focal,near,far)` writes a
column-major binary32 perspective view/projection matrix, and
`render_camera_basis(forward,right,vertical,eye,target,up)` extracts the
orthonormal camera basis in millionths. Eye/target and clipping
distances are millimetres; up is a direction in millionths and focal is
`1/tan(vertical_FOV/2)` in millionths (1732051 is approximately 60 degrees).
The local frame supports coordinates within +/-1,000,000 metres and aspect
ratios within 1/64..64. Setaworld retains its planetary origin/camera adapter.
`render_identity`, `render_transform`, `render_mat_ypr`, and `render_float` help
construct model matrices and binary32 vertex data. The extracted `render_f32`
retains Setaworld's half-up conversion for positive denominators up to 1e9;
`render_float` scales larger denominators first.

`render_orthographic_view(matrix,center,basis,half_width,half_height,half_depth)`
builds a world-to-clip transform from an explicit right/up/forward basis, and
`render_ortho_camera(matrix,center,forward,up,half_w,half_h,half_d)` derives that
basis from `forward` and `up`. Store explicit basis vectors consecutively as int64
values in millionths. The center and half-extents are in millimetres. The forward
vector points toward increasing clip Z. The application selects its light
direction, shadow extents and any texel snapping.

`libs/render/view.flex` provides the unified device-free 3D view (`render_view`,
`render_view_look_at`, `render_view_ortho`, `render_view_from_orbit`,
`render_view_project_nm`, `render_view_project_mm`, `render_view_unproject_ray`,
`render_view_in_frustum`), the interactive orbit/pan/roll/zoom camera
controller (`render_orbit` with `RENDER_UP_Z` or `RENDER_UP_Y`,
`render_orbit_begin`, `render_orbit_move`, `render_orbit_end`,
`render_orbit_zoom_wheel`, `render_orbit_frame_bounds`, `render_orbit_fit`,
`render_orbit_save`/`render_orbit_load`), view-cube projection/hit-testing
(`render_view_cube_face`, `render_view_cube_pick`), and canonical 72-byte camera
bases (`render_basis_orthonormalize`, `render_basis_roll`, `render_basis_angles`,
`render_basis_angles_up`, `render_basis_align_normal`,
`render_basis_align_normal_up`, `render_basis_rotate`,
`render_basis_standard_view`, `render_basis_standard_view_up`, `render_orbit_eye`,
`render_unproject_ray_into`, `render_ray_point`).

For orthographic orbits, zoom sets the image scale while the model radius
sets the eye distance. `render_orbit_sync_view` removes pan along the sight
line from the active view and keeps the saved pivot intact. This keeps the
near plane and picking rays in front of the model when zooming in.

`libs/render/orbit.flex` adds the convenience allocator `render_unproject_ray`
and 3D picking helpers (`render_ray_plane_hit` and `render_ray_segment_hit`).

`libs/render/studio.flex` supplies `render_studio_material(device)` (three-point
studio lighting with material IDs, rigid-part motion uniforms, selection
highlight, and depth-biased/point-sprite overlays `lineOverlay` `1..6`),
`render_studio_bind_camera`, `render_studio_bind_view`, and
`render_studio_draw_overlay`. `libs/render/ui.flex` includes
`render_view_cube_draw` for rendering the six view-cube faces from a texture
atlas.

In the studio vertex shader, `sel_mode.z = 3` rotates each position and
normal by the unit quaternion in `axis` (x, y, z, w), then adds `pivot.xyz`
to the position. The desktop GLSL, GLSL ES and WGSL versions share the
same SetaScript source.

`libs/render/capture.flex` supplies `render_write_png_rgba`, `render_capture_png`,
and `render_capture_ppm` for swap-free OpenGL framebuffer readback to uncompressed
RGB PNG (with optional HiDPI integer box-averaging downsampling) or top-down P6 PPM.

## Shared effects and provenance

`libs/render/shaders/{water,atmosphere}-{vertex,fragment}.seta` are byte-for-byte
extractions from Setaworld commit `d5c5899a2`. They contain reusable shader
algorithms with explicit uniforms: camera, sun, planetary up/radius, water tint,
roughness, refraction and reflection textures. Stream command numbers in their
comments describe the original adapter; the shaders depend only on their inputs.
Setaworld's surface patterns and material IDs stay in its custom surface shader.
Its shadow-cascade policy, stream decoding, visibility, incremental conversion,
world content and reflection scene orchestration remain application-owned.

The hot GL dispatch and rational conversion originated in Setaworld's
`src/native-render.flex`. Resource ownership, material/mesh APIs, arbitrary vertex
layouts, camera API and standalone demo are part of this extraction. Setaworld
uses the shared device for shader programs, retained/dynamic mesh allocation and
uploads, attribute layouts and scene draws; its existing shadows/reflections
continue through that device.

## Stereo and OpenXR VR

`libs/render/vr.flex` provides `VR_AUTO`, `VR_OPENXR` (dynamic FFI binding to `libopenxr_loader.so.1` using `XR_KHR_opengl_enable` / `XR_MNDX_egl_enable`, `LOCAL` tracking, left/right swapchains, and Touch / KHR Simple Controller hand inputs) and `VR_SBS` (Side-by-Side desktop stereo with configurable `IPD` and convergence distance). `render_quat_basis`, `render_frustum_into`, `render_stereo_eye`, `render_color_target`, `render_external_fbo`, `render_blit_target`, `render_f32_to_fixed`, and `render_tan_millionths` supply the underlying transforms and FBO targets.

`libs/render/vr.flex` also supports bare-hand skeletal tracking via `XR_EXT_hand_tracking` (and WebXR `"hand-tracking"` in `gameWebXR`):

- Constants: `VR_HAND_JOINTS` (`26`), joint indices (`VR_JOINT_PALM`, `VR_JOINT_WRIST`, `VR_JOINT_THUMB_TIP`, `VR_JOINT_INDEX_MCP`, `VR_JOINT_INDEX_TIP`, `VR_JOINT_MIDDLE_TIP`, `VR_JOINT_RING_TIP`, `VR_JOINT_LITTLE_TIP`), and gesture flags (`VR_GESTURE_PINCH_INDEX`, `VR_GESTURE_PINCH_MIDDLE`, `VR_GESTURE_PINCH_RING`, `VR_GESTURE_PINCH_LITTLE`, `VR_GESTURE_GRAB`, `VR_GESTURE_OPEN`).
- `render_vr_hand_tracking_supported(vr)` returns `1` when `XR_EXT_hand_tracking` is active on the current headset/session.
- `render_vr_hand_joints(vr, hand, out_joints)` fills 26×32-byte records (`x_mm`, `y_mm`, `z_mm`, `radius_mm`) and returns `1` when tracked.
- `render_vr_hand_gesture(vr, hand, out_32)` writes `flags`, `pinch_x1000`, `grab_x1000`, `active`.
- `render_vr_hand_pose(vr, hand, pos_out, basis_out)` returns `1` for an active controller aim pose or falls back to `2` for the tracked bare-hand palm pose.
- `render_vr_decode_hand_joints(...)` and `render_vr_analyze_hand(...)` expose offline decoding and gesture classification from raw 40-byte `XrHandJointLocationEXT` arrays.

## Standalone integration and verification

The installed SDK includes the retained engine. For the lower-level context
API alone, standalone consumers can vendor a pinned snapshot without a
neighboring source checkout.

```sh
flexscript scripts/sync-render.flex -o /tmp/sync-render
/tmp/sync-render /path/to/application/src/platform
/tmp/sync-render /path/to/application/src/platform --check
```

The snapshot records SHA256 values before and after relocating the word FFI
and binary64 imports. Use `scripts/sync-gui.flex` from the same revision to
provide window and GL support. The renderer includes its built-in shader module.
Applications compile their own materials separately. See [the game library](game.md)
for portable geometry, game timing, input and 3D rendering adapters.

```sh
flexscript scripts/test-render.flex -o /tmp/test-render
/tmp/test-render --compiler /absolute/path/to/flexscript
/tmp/test-render --compiler /absolute/path/to/flexscript --engine-gl --web
SDL_VIDEODRIVER=offscreen /tmp/test-render --compiler /absolute/path/to/flexscript --gpu
node tests/render/browser.mjs build/render/orrery.wasm chromium --hardware --rays
node tests/render/browser.mjs build/render/kitchen.wasm chromium --hardware --rays --photo
```

The default suite includes the retained software renderer. `--engine-gl`
adds headless EGL tests and `--web` builds both offline Wasm examples and
checks the scene trees, upload packets and software rendering in Node.
After `--web`, the Chromium commands above test the embedded compute shader
on a physical GPU, including a walk through Sunroom and a tiled photo.
Omit `--hardware` on the small orrery fixture to run it with SwiftShader.
The tests compile eight demo and shared effect modules and compare all
embedded shaders against fresh builds for all three targets. To refresh the
embedded sources, run `FLEXSCRIPT=/path/to/flexscript python3 scripts/gen-render-shaders.py`.
The suite also compiles and compares the embedded gfx1201 film kernels
without opening a GPU. Refresh them with
`FLEXSCRIPT=/path/to/flexscript python3 scripts/gen-engine-film.py`.
Use `--film` to test automatic native photography. It tries Vulkan
first and can use HSA on a compatible Linux Radeon. Add `--rays` to
require Vulkan previews and photos, including glass refraction, internal
reflections, coloured shadows and a 1080p Sunroom camera benchmark. Add `--window`
to include presentation and verify that offscreen scene pixels reach a
separate GUI canvas in either window creation order. On Windows, run
the [PowerShell tests](windows.md#tests)
with `-Rays` to require Vulkan. The default CPU suite checks the embedded SPIR-V
bundle and the source checksum. With glslangValidator and spirv-val
installed, run `python3 scripts/gen-engine-rays.py --check` to compare a
fresh compilation, or omit `--check` to regenerate the bundle.
Device checks exercise actual GL pixels, shadow/no-shadow differences,
camera movement, invalid draw ranges, shader failure recovery, multiple contexts,
resource closure and externally owned window generations. `offscreen` may use
software rendering; use the desktop X11 driver for a physical GPU acceptance run.

## 3D effects

See [Flexscript 3D effects](fx.md) for native HDR and depth attachments,
particle assets, instanced rendering, post-processing and the Eclipse demo.
