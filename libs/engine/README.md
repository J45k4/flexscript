# Retained 3D scenes

Start with `import "engine";`. Build a scene once, share its meshes and
materials, then animate local transforms. The SDK selects the device, finds
visible objects, picks display detail, batches compatible instances and
updates the resources for each pass. See the [small working program](../../docs/render.md#building-a-3d-application)
or the [complete animated scene](../../examples/render/orrery-scene.flex).

For configurable people, see [human and the Atelier studio](../human/README.md).
The same profiles, clothes, joints and poses work in native and Wasm scenes.

## Run Sunroom

[Sunroom](../../examples/render/kitchen/README.md) is a furnished kitchen.
Move the sun from the stove to the breakfast table, draw the linen curtains,
adjust the sky and oak fill light or focus on the fruit. The native photo
tool and offline browser viewer build the same room from procedural meshes
and surface maps.

![Daylight through folded linen falling across lemons, bread and coffee on an oak table](../../examples/render/sunroom.webp)

```sh
mkdir -p build/render
FLEXSCRIPT_LIB="$PWD/libs" flexscript examples/render/kitchen.flex -o build/render/kitchen
build/render/kitchen --live
build/render/kitchen --width 960 --stats
flexscript examples/render/kitchen-page.flex -o build/render/kitchen-page
build/render/kitchen-page --compiler flexscript
```

Open `build/render/sunroom.html` locally. Choose **Walk** to move around
using WASD and mouse look. In the native window press **Tab**. From a
preset camera, click a surface to set focus, then select **Refine** and
**Save PNG**. No server or network is required.

## Run Meridian

Meridian is a mechanical orrery with linked moving parts, a luminous stone
sun, a turned brass chapter ring and a polished tabletop. The same
Flexscript scene runs in a window, in a browser and offscreen. All of its
geometry, textures and lighting are generated locally.

![A brass orrery with a glowing sun, an enamel globe and a ringed planet reflected in a dark stone tabletop](../../examples/render/meridian.webp)

*OpenGL reference frame with studio lighting, 2,048 × 1,280, 128 samples.
The same capture command can now select path tracing. The running example
builds the scene from scratch.*

Run these commands from a writable checkout or unpacked library bundle
with the matching compiler on `PATH`. For a checkout compiler, substitute
its path for `flexscript`.

```sh
mkdir -p build/render
FLEXSCRIPT_LIB="$PWD/libs" flexscript examples/render/orrery.flex -o build/render/orrery
build/render/orrery --live --tour
build/render/orrery --width 2048 --samples 128 --aperture 62 --focus 5550 --softness 85 --capture build/render/meridian.png
build/render/orrery --view 1 --time 560 --light 1 --samples 48 --capture build/render/enamel.png
flexscript examples/render/orrery-page.flex -o build/render/orrery-page
build/render/orrery-page --compiler flexscript
```

Open `build/render/meridian.html` directly. The packer embeds the Wasm
module and canvas adapter. It also accepts `--wasm PATH` and `--output PATH`.
Drag or use the arrow keys to orbit, scroll to zoom, press **V** to cycle
the tracked close-ups, **R** to return to the whole instrument and **L**
to change the light. Click the scene or press
**Space** to pause. The page starts paused with reduced motion enabled.
Press **P** to take a photo. **Shift-click** a surface to focus on it and
shoot, or hold a finger still on a touch screen. The native window saves
to `--capture` (default `meridian.png`). On the page you can also click
the camera. When the download arrow appears, click it to save the PNG.
Moving the view cancels an unfinished exposure. Both viewers use
[automatic photography](#automatic-photography). In the browser, a
compatible WebGPU device traces 64 samples. The raster paths use 16
samples on HDR graphics devices and four on software.
The browser sizes its initial image to the display up to 1,440 pixels wide.
Append `?width=2048` to the page URL to choose an explicit width for the
viewer and PNG (320–4,096 pixels). A slower device may reduce it during
interaction.

For quick native previews, try `--width 800 --samples 1`. Use `--software`
to force the portable rasterizer. Choose `--light 0`, `1` or `2` for studio,
dusk or moonlight. Use `--view 0`, `1`, `2` or `3` for the whole instrument,
the enamel globe, the drive wheel or the ringed planet. Each camera
has a preset focus distance. `--time`, `--step` and `--shutter` are in
milliseconds. For the eight-second loop, `--tour --frames 200 --step 40 --raw`
writes 25 fps top-down RGBA8 to stdout and prints frame counters to stderr.
Add `--samples 12 --shutter 20` to sample half of each frame interval for
motion blur. The default height is five eighths of the width.

For an MP4, pipe the rendered frames into an encoder. FFmpeg is optional
and only used to encode the finished images.

```sh
build/render/orrery --tour --width 1152 --height 720 --frames 200 --raw \
    --samples 12 --shutter 20 --aperture 20 --softness 45 |
  ffmpeg -f rawvideo -pix_fmt rgba -s 1152x720 -r 25 -i pipe:0 -an \
    -vf scale=in_range=full:out_range=tv:out_color_matrix=bt709 \
    -c:v libx264 -crf 15 -pix_fmt yuv420p -colorspace bt709 \
    -color_trc bt709 -color_primaries bt709 -movflags +faststart build/render/meridian.mp4
```

## Lifetime and device selection

Use `engine_create(width,height,capacity,ENGINE_AUTO)` offscreen or
`engine_open(title,width,height,capacity,ENGINE_AUTO)` for a native window.
The handle is also the scene. Creation returns zero on failure. Capacity
counts live mesh nodes and groups, up to 65,535. Each asset table holds
`capacity + 32` entries, with two extra mesh slots per node for display
proxies. Images may be up to 8,192 pixels on either axis,
16,777,216 pixels total and a 64 to 1 aspect ratio.

| Target | Automatic choice and fallback |
| --- | --- |
| Linux desktop | Vulkan ray queries when eligible. Raster fallback uses configured RDNA4, OpenGL 4.5 or a software canvas |
| Linux headless | Vulkan ray queries when eligible. Raster fallback uses configured RDNA4, surfaceless EGL OpenGL 4.5 or CPU RGBA |
| Windows x64 | Vulkan ray queries when eligible. Raster fallback uses SDL with OpenGL 4.5 through WGL or a software canvas. Offscreen CPU RGBA also works without SDL |
| Browser | WebGPU compute rays when eligible, WebGPU raster, WebGL 2, then Wasm rasterization and Canvas 2D |
| Wasm without a presenter | Software RGBA in linear memory |

Explicit `ENGINE_GL`, `ENGINE_RDNA`, `ENGINE_WEBGPU`, `ENGINE_WEBGL2` and
`ENGINE_SOFTWARE` requests are strict. `engine_backend(e)` identifies the
presenter and raster device. `engine_preview_method(e)` identifies the last
interactive image. A window can present a ray-traced frame through OpenGL
or a canvas. AUTO can switch when the required features
or buffers are unavailable. `engine_recover(e)` retries native selection
and reuploads from the retained CPU assets. The browser presenter offers
`await host.restore()`. Both preserve node IDs and local poses.

On Linux, to opt into the [RDNA4 preview](../render/raster/README.md), set
`FLEXSCRIPT_RDNA_KERNELS` to a trusted directory of matching gfx1201
kernels, or use `engine_open_with_kernels(title,w,h,capacity,backend,dir)`.
The preview accepts a perspective view, bounded triangle counts and a
subset of materials. A scene using the full lighting stack, mapped normals,
selection or a planar reflector uses the next compatible preview device
in AUTO. [Automatic photography](#automatic-photography) selects a still
renderer independently. It includes the [RDNA4 path tracer](../render/path/README.md)
and needs no preview kernel directory.

### Programmable passes

Use `engine_passes(e)` immediately after creation when a scene needs custom
shaders. Keep using `engine_add(e,parent,mesh,material)` for ordinary opaque
surfaces. Boxes, spheres, imported UV meshes and dynamic meshes get the
scene's sun, soft shadows and exposure. The first reflective finish brings
in studio lighting under the default policy. All of these work with a
custom shader on a neighbouring object.

Try [the materials example](../../examples/render/materials.flex). The
copper and enamel spheres use `engine_pbr`. Only the blue instrument uses a
custom shader. The scene has no lighting setup.

```sh
mkdir -p build/render
FLEXSCRIPT_LIB="$PWD/libs" flexscript examples/render/materials.flex -o build/render/materials
build/render/materials build/render/materials.png build/render/stock.png
```

The optional second image shows the same scene after clearing the
instrument's surface shader. The blue glaze and its lighting remain.

`engine_lit_mesh(e,parent,mesh,material,order)` sets an explicit drawing
order. `engine_add` uses order zero. UV surfaces support albedo, normal
and occlusion/roughness/metallic maps, clearcoat, anisotropy, thin
transmission and emission. Tagged colour vertices take an untextured
finish. Unsupported combinations such as a cutout or glass material on
a built-in programmable draw return zero. Use `engine_update_mesh` for
an engine-owned dynamic mesh. Use `engine_stream` for borrowed geometry.

For a special surface, pass two typed functions to
`engine_pipeline(e,vertex,fragment)`. Attach the program to an ordinary
mesh with `engine_surface_shader(e,node,program)`. Use program zero to
restore the built-in shader. See [shading a material](../../docs/flex-pipelines.md#shading-a-material)
for an example that adds emission to a textured object. The ordinary
hierarchy, poses, camera, visibility, resize, capture and render calls all
apply. The engine batches compatible instances and skips unchanged
uploads. A settled camera can reuse the previous image.

#### Lights and shadows

Use `engine_sun`, `engine_sun_colour`, `engine_sun_radius`, the four
`engine_emitter` or `engine_softbox` slots and `engine_environment` as
in a standard scene. `engine_effects(e,ENGINE_SHADOW,size,exposure)`
selects a shadow resolution and exposure. Built-in meshes cast and
receive directional shadows. `ENGINE_NO_SHADOW` disables casting.
`engine_shadow_region(e,x,y,z,radius)` concentrates resolution on part
of a large world. Specify millimetres. Radius zero restores the automatic
fit to the scene.

Surface overrides keep the mesh's caster. Fully custom `engine_drawable`
nodes receive shadows through the lighting helpers. To **cast** a shadow
or change the caster, use `engine_shadow_shader(e,node,program)`.
For undeformed meshes use `engine_pipeline(e,engine_mesh_shadow,engine_shadow_depth)`.
For animation, compute the same world position in both vertex functions
and return `engine_shadow_vertex(world)` in the depth function. The engine
reuses the draw's mesh, transform, instance range and pose data. Program
zero removes a caster. The map is reused until a change affects depth.

On Linux, `ENGINE_AUTO` selects OpenGL 4.5 for these programs. In a browser
`connectEngine` tries WebGPU and then WebGL 2. A programmable scene needs
one of these devices. Explicit software and RDNA raster requests cannot run
custom programs. Programmable scenes use raster lighting and own their
sky drawing and compositing. Automatic ray tracing, indirect-light
gathering, local light occlusion, planar reflections, triangle picking and
multisample photography require the standard scene layout.

#### Resources

- `engine_block(e,slot,data,bytes)` snapshots a uniform block. Use slots
  0 through 7, a fixed size in multiples of 16 bytes, up to 16 KiB per
  block. Identical writes skip the upload. Block 8 contains `EngineDraw`.
  Its first 80 bytes remain a `vec4i` with the variant in `x` and base
  texture presence in `y`, then a column-major `mat4f` with the world
  transform in metres. The next 32 bytes hold paint and finish. Batched
  nodes use an identity matrix and supply their placement through
  instance attributes. The engine reserves block 9 and images 8 through
  12 for lighting, depth and material maps.
- `engine_image(e,slot,data,w,h,channels,flags)` registers a tightly packed
  R8 or RGBA8 image at slot 0 through 7. Use `ENGINE_LINEAR`,
  `ENGINE_TILED` and `ENGINE_MIPMAPS` as needed. For an image without
  mipmaps, update its backing store and call
  `engine_image_rows(e,slot,first,count)`. Edits in the same frame merge
  into one upload. Reserve a slot with `engine_scene_image(e,slot)` for
  reading the rendered scene from output layers.
- `engine_geometry(e,format,data,count,indices,elements,index_width,radius)`
  registers a triangle list. Count is the number of vertices. For indexed
  drawing use unsigned 2- or 4-byte indices and a multiple of three
  elements. Otherwise pass zeros for the three index arguments. Supply a
  conservative bounding radius in millimetres, including vertex motion.
- Keep vertex, index and image storage alive through `engine_close`.
  `engine_stream(e,mesh,data,count,revision)` updates non-indexed vertex
  data in place. Change the revision when the bytes change at a stable
  address. Device recovery reads the latest application data.

| Vertex layout | Attributes in location order |
| --- | --- |
| `ENGINE_GENERATED` | No vertex buffer. Use `vertex_index: u32` |
| `ENGINE_XYZ_NORMAL_UV` | `vec3f` position, `vec3f` normal, `vec2f` texture coordinates in 32 bytes |
| `ENGINE_XYZ_NORMAL_RGBA_TAG` | `vec3f` position, `vec3f` normal, normalized RGBA8 as `vec4f`, `f32` tag in 32 bytes |
| `ENGINE_XY_UV_RGBA` | Two signed 16-bit pairs as `vec2i`, normalized RGBA8 as `vec4f` in 12 bytes |

#### Drawing

`engine_drawable(e,parent,program,mesh,order,flags,variant)` returns a
normal node handle. Use `engine_flags` for visibility flags such as
`ENGINE_NO_CULL` on a screen triangle. The draw order runs from 0 to
65535. Give overlapping transparent layers distinct orders. Within an
order the engine groups matching render states. Variants range from 0
through 255. Up to 64 programs can be registered in a scene.

Combine `ENGINE_TEST`, `ENGINE_WRITE`, `ENGINE_CULL_BACK` and
`ENGINE_CLEAR_DEPTH` as needed. Choose at most one blending mode from
`ENGINE_BLEND`, `ENGINE_ADDITIVE`, `ENGINE_PREMULTIPLIED` and
`ENGINE_ADD_MASK`. All `ENGINE_OUTPUT` layers must come last. The first
opens a separate target for compositing, leaving the scene image readable.

`engine_draw_range(e,node,count,instances)` uses the full geometry at
count zero. Set instances to zero to skip the draw. For hardware instancing
in a single node use `instance_index: u32`. To combine several nodes into
one draw, set one instance per node and call
`engine_instance(e,node,layout,tag,index)`.

- `ENGINE_TILE4` supplies the four low-to-high bytes of the tag as
  `vec4u` at location 0 for generated geometry.
- `ENGINE_UPRIGHT` supplies two `vec4f` values at locations 4 and 5 for
  `ENGINE_XYZ_NORMAL_RGBA_TAG`. They contain world XYZ in metres and scale,
  followed by yaw sine, yaw cosine, tag and index.

`engine_draw_distance(e,node,limit,cutover,coarse,variant)` adds a distance
limit and an optional coarser mesh beyond the cutover. Both distances are
in millimetres. Zero disables the corresponding test. Keep both meshes
within the declared bound and use the same vertex layout.

### Interactive ray tracing

On Linux x86-64 and [Windows x64](../../docs/windows.md#vulkan-ray-tracing),
`ENGINE_AUTO` looks for a discrete GPU first and then an integrated GPU.
The loader is `libvulkan.so.1` on Linux and `vulkan-1.dll` on Windows.
It needs a Vulkan 1.2 driver with buffer device
addresses, KHR acceleration structures, ray queries, deferred host operations,
synchronization2 and push descriptors. The SDK ships the compute programs.
No separate kernel directory, shader compiler or HSA installation is required
for this path.

In a browser, `ENGINE_AUTO` uses [WGSL compute](rays.wgsl) on a compatible
WebGPU adapter. Flexscript builds one bounding volume hierarchy (BVH) per
mesh and one over the instances in Wasm. Each node links to the first
node beyond its subtree, so the GPU can skip a missed branch without a
traversal stack. This runs on ordinary GPU shader cores. It needs no
hardware ray-query extension. The [adapter](web-rays.js) compiles the
shader once per device and keeps the image, history and filters on the GPU.
WebGPU raster remains available if compute compilation or scene fitting
fails. The adapter needs a secure context with WebGPU enabled. The
offline viewers embed the shader.

Use a perspective camera, an active mesh, `ENGINE_SHADOW` and `ENGINE_POST`.
The default adaptive profile and `ENGINE_FULL` allow ray tracing. Both
tracers support [refractive glass](#refractive-glass), [alpha blending](#alpha-blending),
cutouts and thin, backlit fabric. The fixed `ENGINE_BALANCED` and
`ENGINE_FAST` profiles, selection outlines, technical overlays and
orthographic views use raster passes.
Explicitly requesting `ENGINE_WEBGPU` pins the WebGPU rasterizer.

Both tracers use the same path depth in motion and at rest. Each path
can follow four indirect bounces. At a surface the preview tests the sun
and samples a local emitter in proportion to its estimated contribution.
Objects outside the image can block light and appear in reflections.

* **Moving.** A fitted preview can trace fewer lighting paths while keeping
  the camera, picking, visible materials and history at the display size.
  The renderer resolves surfaces at pixel centres and reconstructs lighting
  using object identity, surface orientation and depth. Where the lighting
  grid misses a thin detail, it estimates contact shading from nearby depths
  and restores the visible surface colour. It reprojects recent
  samples from the previous view where those checks agree. A held drag with
  no edits keeps the last image.
* **Stationary.** Keep calling `engine_render(e)` while `engine_refining(e)`
  is true. Each call accumulates one more jittered sample in linear light.
  When lighting returns to full density, compatible history from the walk
  contributes to the first few samples. Further samples reduce noise and resolve thin
  edges. At 64 samples the renderer keeps the image for redraws. Scene edits
  invalidate the history, including changes to offscreen lighting.
* **Photograph.** Use [automatic photography](#automatic-photography)
  for a separate, multi-bounce exposure at full mesh detail. A photograph
  starts its own sample sequence. `engine_capture(e,path)` saves the current
  preview at its existing sample count.

In an event-driven viewer render once on startup, after edits and on window
exposure or resize. Poll input between refinement frames. Set
`engine_interacting(e,1)` during a drag to pause refinement while the pointer
is held still. Call `engine_interacting(e,0)` and redraw on release. Once
settled, wait for input. A continuously animated scene can simply call
`engine_render(e)` each frame. See [Sunroom's event loop](../../examples/render/kitchen.flex).

`engine_preview_method(e)` returns zero before a successful frame,
`ENGINE_RAY_TRACED` for Vulkan ray queries or WebGPU compute and
`ENGINE_RASTERIZED` for rasterization.
`engine_preview_samples(e)` counts samples at the current pose, starting
at one. For logs use `engine_preview_method_name(e)` and
`engine_preview_reason_name(e)`. `engine_preview_reason(e)` returns zero
when tracing or `ENGINE_RAY_NO_DEVICE`, `ENGINE_RAY_FEATURES`,
`ENGINE_RAY_MEMORY`, `ENGINE_RAY_FAILED` or `ENGINE_RAY_PINNED` on raster.
After a device failure use `engine_recover(e)` or `await host.restore()`
in a browser to try discovery again.

Each referenced mesh has one shared acceleration structure. The preview
keeps meshes and their display-detail alternatives resident, uploads
changed instance records and updates the top-level structure when needed.
WebGPU refits the existing tree for small movements and sends only the
changed node ranges. It repartitions on structural changes, widespread
motion or after 120 refits. A new asset can require repacking the scene.
The preview needs 68 bytes per pixel for its
working buffers and RGBA output, plus scene storage and the presenter.
An OpenGL window uses another four bytes per pixel for its display texture.
If the working set exceeds `engine_limits`, the engine releases ray
resources and uses the raster path. It can retry when the scene, size
or budget changes.

### Events and image access

In a native window, drain events with `engine_update(e)` or read individual
borrowed GUI events with `engine_poll(e)`. Both handle resize and quit.
If several windows share the GUI queue, use one `gui_poll(event)` loop
and offer each event to each scene with `engine_event(e,event)`. It
returns zero for input targeting a different window. A global quit applies
to every scene. Check `engine_running(e)` before submitting another frame.
Call `engine_render(e)` after updates and check its result. For a still,
`engine_capture(e,path)` saves the last successful preview. `engine_rgba(e)`
borrows its read-only top-down RGBA8 buffer. GL reads back at most once per
completed image. Copy before the next render or resize. Call
`engine_close(e)` once to release the scene,
CPU assets and device. Keep window title and kernel directory strings alive
until then.

For the browser, build with the [Wasm library overlay](../../docs/wasm.md).
The [canvas adapter](web.js) consumes a compact frame packet. It keeps
graphics contexts private so the visible canvas can survive a device switch.
The example's [Wasm entry point](../../examples/render/orrery-web.flex)
returns the engine from `main`. Its complete [HTML host](../../examples/render/orrery.html)
adds input, resize policy and playback.

```js
import { connectEngine } from "./libs/engine/web.js"
const { instance } = await WebAssembly.instantiate(bytes)
const scene = instance.exports.main()
const host = await connectEngine(canvas, instance, scene)
instance.exports.orrery_pose(scene, 800n)
if (host.render()) await host.refine()
// On the user's photo action
if (await host.expose()) canvas.toBlob(savePNG)
// When the view closes
host.close()
instance.exports.engine_close(scene)
```

Use BigInt for Flexscript integer arguments in JS. Avoid retaining memory
views across Wasm calls that could grow memory. On a connected canvas,
`host.render()` plans, submits and presents a frame in one call. A settled
scene reuses the visible pixels. Call `host.render({force:true})` if another
component has drawn over the canvas or cleared it.

For an event-driven viewer, call `host.render()` on each edit and
`await host.refine({signal,onProgress})` after motion stops. The optional
helper waits for both GPU completion and an animation frame between
samples. It stops on a new render, scene revision, exposure, abort or close.
The callback receives the accumulated sample count. A viewer with its own
frame loop can instead check `host.refining` and draw another frame.
Use `await host.settle()` when measuring GPU completion on WebGPU.
`host.backend` identifies the presenter. On WebGPU, `host.adapterInfo`
returns the active adapter information exposed by the browser.

The fourth argument to `connectEngine` accepts `{rayTracing:false}` to
disable compute. By default the presenter skips known software WebGPU
adapters for tracing. Use `{rayTracing:true}` to exercise the shader on
such an adapter in tests. Normal scene, backend and budget checks still
apply. For a served application, keep `web.js`, `webgpu.js`, `webgl.js`,
`web-fps.js`, `web-rays.js` and `rays.wgsl` together.

## Hierarchy, cameras and visibility

- `engine_group(e,parent)` creates a transform. `engine_add(e,parent,mesh,material)`
  creates a mesh instance. Either can have children. Parent zero is the
  root. Keep the returned IDs. Removing a subtree with `engine_remove(e,id)`
  invalidates all its IDs even when new nodes reuse the slots.
- `engine_position`, `engine_rotation` and `engine_scale` take a handle, node
  ID and local values. Use XYZ millimetres, XYZ millidegrees and a positive
  uniform scale where 1,000 is identity. `engine_reparent(e,id,parent)`
  keeps the local pose and rejects cycles. After rendering, borrow
  `engine_world_position(e,id)` and `engine_world_basis(e,id)` for XYZ words
  and three rotation columns in millionths.
- `engine_submm_offset(e,id,x,y,z)` adds small local offsets in micrometres
  (−500 to 500 per axis) to the GPU transform of a node and its children.
  Use this for close-up animation such as a moving hand. Supply the whole
  millimetres with `engine_position` and update the fractional remainder
  separately. World queries, bounds and software rendering use whole millimetres.
- `engine_flags(e,id,flags)` replaces the bit mask. `ENGINE_HIDDEN` hides
  a whole branch. `ENGINE_SELECTED` requests fine detail and a highlight.
  `ENGINE_OVERLAY` draws a technical overlay, `ENGINE_NO_SHADOW` suppresses
  casting, and `ENGINE_NO_CULL` retains a node outside the view.
  `ENGINE_NO_COLLISION` excludes the entire branch from walking collisions.
- `engine_camera(e,ex,ey,ez,tx,ty,tz,focal,near,far)` uses a Y-up eye and
  target. Focal length is the cotangent of half the vertical field of view
  in millionths. The default looks from (0,0,5000) at the origin.
  `engine_orbit_camera(e,x,y,z,yaw,pitch,distance,focal,near,far)` orbits
  the target in millidegrees. Alternatively, update the SDK controller
  returned by `engine_orbit(e)`, then call `engine_use_orbit(e)`.
  `engine_ortho(e,x,y,z,dx,dy,dz,half_height,depth)` is useful for drawings.
  `engine_view(e,view)` copies a compatible SDK view.
- `engine_track(e,id,yaw,pitch,distance,focal,near,far)` follows the world
  origin of a node. Set it once, then animate the node or any ancestor.
  The camera resolves after the hierarchy and before culling, including
  the first exposure. The angles remain relative to world axes as the
  subject rotates. `engine_subject(e)` returns the tracked ID or zero.
  Passing ID zero or deleting the subject freezes the last resolved pose.
  Setting a new explicit camera also ends tracking.
- `engine_resize(e,w,h)` preserves vertical framing. `engine_pick(e,x,y)`
  returns the hit ID at a top-left pixel, or zero. It tests clipped visible
  triangles and texture masks on the CPU. Scale pointer coordinates to the
  render dimensions first. For perspective views `engine_focus_at(e,x,y)`
  returns the hit's axial distance in mm for a lens exposure, or zero on
  a miss. In JavaScript, `host.pick(clientX,clientY)` and
  `host.focusAt(clientX,clientY)` accept browser pointer coordinates and
  return BigInts. `engine_visible` and `engine_display_mesh` report the
  latest visibility result.
- `engine_fit(e,w,h)` sizes an interactive preview to a display. Native
  window polling and the canvas host use it automatically. Software previews
  target 144,000 pixels or fewer. At larger display sizes the adaptive
  profile can reduce each axis to 85% or two thirds during sustained load.
  Raster scales its backing image. Ray previews scale their internal
  lighting grid, keeping the display image and history allocated. Adaptive
  WebGPU interaction starts with up to 230,400 lighting paths per frame
  and adjusts that cap from completed frames. On release the engine
  traces one lighting path per output pixel.
  Storage limits can still shrink the entire preview to fit the memory
  remaining after uploading the scene. When that would cost more than
  half the requested resolution per axis the renderer falls back to
  rasterization. Use `engine_width`
  and `engine_height` after rendering for the actual backing size. A browser
  presenter can opt out with `{adaptiveResolution:false}` as the fourth
  argument of `connectEngine`. Headless renders keep their exact dimensions.

Groups with bounds entirely outside the frustum skip traversal. Occlusion
uses conservative interiors of solid primitives, up to 32 screen rectangles.
Arbitrary meshes, transparent materials and alpha cutouts cannot act as
occluders.

### First-person controls

`engine_fps_create(e)` returns the engine's first-person controller. It
borrows the current view on first use and lives until `engine_close(e)`.
Creating it again returns the same handle. Camera movement works on all
presenters and offscreen. Input capture is optional.

```flex
let fps=engine_fps_create(e);
engine_fps_attach(fps,player,1650);  // Once, 1.65 m above the local origin
engine_fps_mouse(fps,dx,dy);         // In the game's input loop
engine_position(e,player,x,y,z);     // From the game simulation
engine_render(e);
```

**Mounting.** Attach to any live node, including a player's head, a
vehicle seat or a camera rig. Use height zero for a node at eye level.
`engine_fps_offset(fps,x,y,z)` replaces the full local offset. The eye
inherits translation, rotation and uniform scale. The viewing direction
inherits rotation, including roll. A new mount looks down its local −Z
axis. Updating the height of the same mount keeps the current look angles.
The engine resolves the view after parent transforms and before visibility
or a photo. `engine_fps_eye(fps)` and `engine_fps_forward(fps)` borrow
the resolved XYZ eye in mm and world direction in millionths. Read them
after a successful render.

`engine_fps_subject(fps)` returns the current mount ID, or zero. Passing
`engine_fps_attach(fps,0,0)` or removing the mount freezes the latest
view. A manual camera or `engine_track` takes over the view as well.
`engine_fps_from_view(fps)` starts independent walking at the current
camera and resets fractional movement. Walking uses a level horizon.
`engine_fps_player(fps,feet,eye_height)` copies a `game_character` or
three signed XYZ words each tick when there is no retained player node.

**Looking.** Use `engine_fps_angles(fps,yaw,pitch)` for absolute angles,
`engine_fps_look(fps,dyaw,dpitch)` for deltas, or `engine_fps_mouse(fps,dx,dy)`
for pixel deltas with Y down. Positive yaw turns right. Positive pitch
looks up and is limited to ±89,000 millidegrees. Read the local angles with
`engine_fps_yaw` and `engine_fps_pitch`. `engine_fps_sensitivity(fps,120)`
sets millidegrees per pixel. `engine_fps_lens(fps,1500000,10,100000)`
sets focal length and clip planes using the same units as `engine_camera`.

**Game input.** `engine_fps_input(fps,held,dx,dy,elapsed_us)` samples
mouse deltas and movement together. W, S, A and D use bits 1, 2, 4 and 8.
Read `engine_fps_held(fps)` for the latest mask. On a mount, the game
applies movement to its own body. See the [fixed-tick example](../../docs/game.md#attach-a-first-person-camera).
`engine_fps_moving(fps)` reports whether this input sample changed the
camera. A game can also move the mount without input.

**Walking without a player.** Set the eye directly with
`engine_fps_position(fps,x,y,z)`. `engine_fps_step(fps,held,elapsed_us)`
walks on a level XZ plane relative to yaw. It normalizes diagonals, carries
fractional mm and caps long pauses at 100 ms. Set `engine_fps_speed(fps,3500)`
in mm/s. To enable wall sliding, call `engine_fps_collision(fps,1)` and
configure `engine_fps_body(fps,220,1800,1650)` with the body's horizontal
half-width, total height and eye height in mm. Start clear of obstacles.

The optional `engine_collision_solids(e)` returns a borrowed `game_solids`
snapshot refreshed on geometry or membership changes. Each active mesh
contributes a conservative world-axis-aligned box, independent of the
camera and display LOD. Hidden branches, overlays and `ENGINE_NO_COLLISION`
branches are skipped. A hollow room built as one mesh would produce a
solid box. Model the walls individually or supply the game with authored
colliders. Games can use `game_walk` for gravity, jumping and steps on
their own simulation clock.

**Native input.** In a single-window viewer, `while engine_fps_update(fps)
{engine_render(e);}` handles window events, mouse look, walking and the
interaction flag. For a custom event loop, enable `engine_fps_controls(fps,1)`,
drain `engine_poll(e)` or forward events with `engine_event`, then call
`engine_fps_sample(fps)` once. Set the interaction flag from the game's
motion state. Use `engine_fps_controls(fps,0)` to release capture. Mouse
movement turns the camera without a button held. Backends without
relative pointer mode track the cursor inside the focused window.

**Browser input.** `host.firstPerson()` connects the canvas and keyboard
to the same controller. Call `controls.update(elapsedUs)` once per frame
with integer microseconds. It returns whether the sample changed the
camera. Use `controls.handle` to attach a player from Wasm and
`controls.held` for the movement mask. For event-driven rendering use
`{onInput,onExit}` as in [Sunroom](../../examples/render/kitchen.html).

Click the canvas to lock the mouse or call `controls.capture()` directly
in the gesture that enters first-person mode. The browser needs that
gesture before it can hide and confine the cursor.

```js
let controls
play.onclick = () => {
    controls = host.firstPerson({onExit() { controls.close() }})
    controls.capture()
}
```

`controls.mouseMode` starts at `"drag"`. During capture it changes to
`"requesting"`, then `"locked"` when `controls.locked` is true. If the
browser denies capture or lacks the API, `"unlocked"` lets the mouse
turn the camera over the canvas, up to its edges. Neither mode requires
holding a button. Touch input uses drag. Pass `{pointerLock:false}` for
drag only. Blur clears keys. `controls.close()`, a new call to
`host.firstPerson()` or `host.close()` releases the listeners and lock.

### Display detail

`engine_lathe(e,profile,count,segments)` turns a profile around Y.
Each station contains two consecutive signed 64-bit integers for radius
and height, both in millimetres. Walk up the outside and down the inside.
For smoothly curved fruit, bottles and pottery use `engine_smooth_lathe`
with the same arguments. It blends unit normals at shallow bends and
keeps distinct normals at sharp rims. Repeat the first station at the
end of a closed profile.

The original triangles are immutable. Rounded boxes, detailed spheres,
tori and turned profiles generate up to two display proxies. The shadow
map chooses detail from the projected diameter at the light, independently
of camera motion.

For dense custom and imported meshes with 4,096 to 262,144 triangles, the
engine tries to make a smaller mesh on first distant use. At full quality
it switches below a projected diameter of 24 pixels. The reducer contracts
connected edges within small cells, reuses source vertices, locks open
boundaries and attribute seams, and checks for flipped faces. It keeps
the original if reduction saves less than a quarter of the triangles.
All instances share the result. Selection, overlays, alpha blending and
cutouts retain the source in the camera view.

Call `engine_prepare_lod(e,mesh)` while loading to move this one-time work
out of the first distant frame. It returns the proxy ID or zero. Scratch
memory is temporary and bounded by 64 MiB per conversion. For precise
silhouette or topology requirements, use `engine_lod(e,mesh,proxy,under_pixels)`
to supply a smaller mesh contained by the original bounds. Passing
`engine_lod(e,mesh,0,0)` unlinks the proxy and disables automatic reduction
for that mesh.

## Geometry and surfaces

The [shape helpers](shapes.flex) build boxes, spheres, tori, subdivided
planes, beveled drums and surfaces of revolution. For parts that catch
highlights along the edges, use `engine_rounded_box(e,w,h,d,radius,steps)`.
The outer dimensions stay fixed. Radius in mm must be less than half the
shortest dimension. Use 1–12 subdivisions per half edge arc. Radius zero
gives a plain box. The scheduler drops subpixel fillets at a distance.

For a studio floor that curves into a back wall, use
`engine_backdrop(e,distance,radius)`. The mesh faces +Z. Its floor is at
Y = 0 and its central wall is at Z = −distance. Both arguments are in mm.
Choose a positive bend radius smaller than the distance. The sides wrap
forward for wide views. The wall rises to four times the distance to cover
steep reflections. Keep the reflected geometry inside the camera's far plane.

`engine_backdrop_strip(e,backdrop,width,depth)` builds a vertical strip
from the floor to the top of the supplied backdrop **mesh**. Place its
base at Y = 0 and reuse the mesh for each accent. Both meshes use the
normal scene transforms, materials and instance cache.

```flex
let wall=engine_backdrop(e,3000,600);
let floor=engine_add(e,0,wall,stone);
engine_flags(e,floor,ENGINE_NO_SHADOW);
engine_reflector(e,floor,0,470);
let strip=engine_backdrop_strip(e,wall,80,40);
let accent=engine_add(e,0,strip,brass);
engine_flags(e,accent,ENGINE_NO_SHADOW);
engine_position(e,accent,1000,0,-2900);
```

For custom triangles,
allocate `count * 32` bytes with `engine_buffer`, fill them with
`engine_vertex(buf,i,x,y,z,nx,ny,nz,u,v)` and pass the vertex count to
`engine_mesh(e,buf,count)`. Normals and UVs are in thousandths. Each vertex
stores eight binary32 components with positions in metres.
`engine_packed_mesh(e,data,count)` accepts the SDK's 36-byte packed vertices.
`engine_mesh` and texture constructors copy and deduplicate immutable data.
Release scratch space with `engine_buffer_free(buf,bytes)`.

For changing geometry use `engine_dynamic_mesh(e,buf,count)`. It creates
an independent mesh, even when two inputs start identical. Call
`engine_update_mesh(e,id,buf,count)` with the same vertex count. All
instances referencing that mesh receive new bounds. Invalid updates leave
the mesh intact. Identical data causes no upload. OpenGL, WebGL 2 and
WebGPU reuse resident vertex buffers. Dynamic meshes cannot be linked
into display LOD chains.

Fixed-topology dynamic meshes also work in automatic ray previews and
photos. On Vulkan an edit uploads the changed mesh's vertices and rebuilds
its acceleration structure in place. On WebGPU the engine refits the
existing mesh tree and uploads the changed vertex and bound data. Both
update the scene tree even if all instance transforms stayed fixed. A
shared mesh needs one update regardless of the number of instances.
Replacing a mesh or adding new assets can still rebuild the scene buffers.

The optional [destruction adapter](destruction.flex) builds rigid fragments
once and deforms terrain with dynamic tiles. See the [destruction guide
and Impact example](../game/destruction/README.md) for a complete simulation,
including delayed spatial audio, native capture and an offline browser build.

On native targets, `engine_load_model(e,parent,path)` uses the SDK asset
readers and returns a group of static material batches. `engine_load_mesh(e,path)`
imports just the geometry. The corresponding `engine_add_asset` and
`engine_asset_mesh` accept an already loaded asset. OBJ, glTF/GLB and
Alembic support follows the [asset library](../assets/README.md). Imported
maps share one UV set. A snapshot does not replay a rig or animation.

| Constructor or variant | Values |
| --- | --- |
| `engine_material(e,rgb)` | Matte surface, RGB in `0xRRGGBB` display colour |
| `engine_pbr(e,rgb,metal,roughness,coat,emission,texture)` | Metalness, perceptual roughness and clearcoat from 0 to 1,000. Emission up to 16,000. Texture zero for a solid colour |
| `engine_brush(e,material,stretch)` | Anisotropic GGX for brushed metal. Stretch highlights along U with 1 to 1,000, along V with −1 to −1,000, or reset with 0 |
| `engine_translucency(e,material,amount)` | Thin diffuse sheets. Amount 0–1,000 mixes in light from the back of a leaf or fabric. Use a non-emissive material without glass |
| `engine_glass(e,rgb,ior,roughness,thickness)` | [Refractive glass](#refractive-glass). IOR 1,000–3,000 in thousandths, roughness 0–1,000, optical thickness 1–65,535 mm |
| `engine_surface(e,rgb,opacity,texture,emission,gloss)` | Opacity 0 to 255. Gloss equals 1,000 minus roughness |
| `engine_texture(e,rgba,w,h)` | Top-down RGBA8, up to 4,096 per side. Native `engine_decode_texture(e,data,bytes)` accepts encoded image data |
| `engine_maps(e,material,normal,orm)` | Tangent-space +Y normal and linear red occlusion, green roughness, blue metalness multipliers |
| `engine_cutout(e,material,cutoff)` | Texture alpha threshold 1 to 255 on opaque materials. Use 0 to ignore or −1 to blend |
| `engine_wrap(e,material,u,v)` | `ENGINE_CLAMP`, `ENGINE_REPEAT` or `ENGINE_MIRROR` on each axis |

Variants return new or interned material IDs. Assign them with
`engine_set_material(e,id,material)`. Use `engine_tint(e,id,rgb)` for a
per-instance base colour override or −1 to clear it. Instances with
different scalar properties can share one draw if the mesh, texture
bindings and pass agree.

### Alpha blending

Use `engine_surface` for constant opacity. To vary coverage across a
texture, pass straight RGBA pixels and enable its alpha channel with
`engine_cutout(e,material,-1)`. The engine multiplies the sampled alpha
by the material opacity. The default mode 0 ignores texture alpha.
A positive cutoff on a material with opacity 255 gives a binary mask.

```flex
let pane=engine_surface(e,0x8acfdc,42,0,75,280);
let decal=engine_cutout(e,engine_surface(e,0xffffff,192,texture,0,180),-1);
```

In Vulkan and WebGPU previews and photos, camera and reflected rays
composite surfaces front to back in linear light. Each surface counts
once per crossing, so a closed box has both an entry and an exit layer.
Use a single sheet for one pane. Passing through a layer preserves the
bounce budget. A zero-alpha texel passes the ray through unchanged.
Sun and lamp shadows transmit the uncovered fraction at each crossing.
Two half-opaque sheets pass a quarter of the direct light. Set
`ENGINE_NO_SHADOW` to exclude a pane from shadow rays.

Each straight ray handles up to 64 partially covered surfaces, then
resolves any remaining light against the nearest solid hit or background.
During movement the renderer keeps coverage at display resolution and
shares filtered lighting between pixels with matching layers. It skips
camera reprojection for mixed pixels and refines them at rest.
Raster passes sort transparent objects by centre depth, back to front.
Intersecting transparent geometry can still need separate meshes there.

### Refractive glass

Give an ordinary retained mesh a glass material. With `ENGINE_AUTO`,
Vulkan on Linux and Windows x64 and WebGPU in the browser use the same
optics for interactive rays and path-traced photos. Rebuild an existing
application with the updated SDK to use them.

```flex
let glass=engine_glass(e,0x8acfdc,1520,50,10);
let lens=engine_add(e,0,engine_sphere(e,300,64),glass);
```

The index here is 1.52. At each interface Snell's law gives the new
direction and the Fresnel equations split the light between reflection
and transmission. Above the critical angle all light reflects internally.
Roughness zero gives a polished surface. Increasing it softens reflections
and blurs the view through the glass. Use index 1,000 for a colour filter
in air with no bend or reflection.

The RGB colour describes transmission through 100 mm in display space.
The tracer converts it to linear light and applies Beer–Lambert absorption.
Doubling the path squares the linear transmission in each channel. White
glass has no absorption. The last argument calibrates the path in mm.

* **Flat sheet.** A single plane models both faces of a parallel pane.
  At normal incidence the path is the declared thickness. At an angle the
  ray travels farther and exits parallel to its original direction, shifted
  sideways. Both faces and repeated internal reflections contribute.
* **Closed solid.** Use outward-facing triangles. The path follows the
  actual entry and exit points. A straight crossing of the shortest local
  bounding-box dimension corresponds to the declared thickness, even on a
  scaled instance. For a sphere, use its diameter in mm to match its physical
  size. Shorter chords near its rim absorb less.

The tracer tracks four nested solids. Each bounce can cross up to 64
glass or alpha layers, including internal reflections. Separate panes
can have different colours and indices. Sun, point and area lights cast
coloured shadows through the layers. Direct shadow rays follow a straight
segment, so they do not focus light into caustics. Set `ENGINE_NO_SHADOW`
on a node to exclude it from shadow rays.

Try the [glass study](../../examples/render/glass.flex). The second
filename requests a refined preview alongside the automatic photo. The
program prints the method used for each. On devices without a compatible
tracer, raster glass has the [screen-space limits](#lighting-and-photography)
described below.

```sh
FLEXSCRIPT_LIB="$PWD/libs" flexscript examples/render/glass.flex -o build/glass
build/glass glass.png preview.png
```

### Surface maps

The GL and WebGPU raster paths generate mip chains for surface maps once at
upload. LOD uses gradients from before the UV wrap, and averaged normal
length increases roughness on distant detail. The memory estimate includes
the whole chain. Texture transfer counters count the original pixels.
Vulkan and WebGPU rays sample the original surface maps bilinearly and use the
prefiltered environment atlas. Each map upload includes its two dimensions.
Software samples colour bilinearly. At full quality it builds smaller
levels on first use for distant opaque colour textures and selects a level
per clipped triangle. Alpha-tested and blended textures keep their original
level so coverage, shadows and picking agree.
The brushed finish uses the same UVs as the surface maps. Direct lighting
evaluates the elliptical GGX lobe. Three filtered reflection samples
approximate it for environment light. Software and surfaces without
usable UVs retain the mean roughness without directional stretching.

## Lighting and photography

The default lighting policy requests occlusion, soft directional shadows
and post-processing for a nonempty scene. It sizes the shadow map to the
viewport (256–2,048 pixels, up to 512 on software). The first visible
metal, coated, glass or high-gloss surface brings in the procedural studio
for reflections and diffuse fill. The scene keeps that lighting when the
object leaves the view. A tight budget can drop the automatic probe.
The RDNA4 preview uses its own supported lighting subset.

To direct the lighting yourself, call `engine_studio(e)` for softboxes
or `engine_clear_environment(e)` to use only the analytic fill.
Use `engine_hdr(e,path)` on native for a Radiance panorama or
`engine_environment(e,image,w,h)` for top-down linear RGB Q16 words.
The shared environment atlas stores radiance up to 32 times white. It
integrates HDR texels before clipping, prefilters seven GGX reflection
lobes with solid-angle weighted source levels, and uses three spherical
harmonic bands for diffuse irradiance.
`engine_background(e,rgb)` sets the clear colour independently. To show
the panorama behind geometry and through glass, use
`engine_sky(e,yaw,blur,intensity)`. Yaw in millidegrees rotates both
lighting and backdrop. Blur 0–1,000 and intensity in thousandths affect
the backdrop only. Intensity zero restores the solid background.

`engine_sun(e,x,y,z,ambient,strength)` sets the direction **toward** the
key light, environment intensity and direct strength. Use
`engine_sun_colour(e,rgb)` for its colour. With shadows at full quality,
`engine_sun_radius(e,mrad)` gives the sun a finite angular radius from
0 to 500 milliradians. Try 5 for daylight or 55 for a wide studio source.
The filter searches the shadow map for blockers, keeping contact edges
sharp and widening the penumbra with distance. Changing the radius
reuses the existing map. A nonzero photography softness samples the disk
directly for the duration of the exposure.

To make shafts visible in a perspective view, call
`engine_haze(e,density,forward)` with full quality and sun shadows enabled.
Density 0–1,000 is extinction per metre in thousandths. Forward scattering
0–900 ranges from isotropic to strongly directional. Sunroom uses 54 and
575. Zero density disables the effect. Each opaque pixel integrates the
unblocked light between the eye and the surface. The software renderer
takes fewer samples. Thin diffuse transmission lights the reverse side
of cloth while the cloth still casts a solid shadow.

Add up to four local lights with
`engine_emitter(e,index,x,y,z,rgb,range,radius,intensity)`. Slots are 0–3,
lengths in mm and intensities in thousandths. Light RGB channels are linear
energy ratios. Zero range disables a lamp. `engine_light(e,x,y,z,rgb,range)`
is a shortcut for slot zero. Emissive materials brighten themselves and
can contribute to traced reflections and indirect light. Place an explicit
emitter for direct illumination across devices.

Use `engine_softbox(e,index,x,y,z,tx,ty,tz,w,h,roll,rgb,range,intensity)`
in any of the same four slots for a one-sided rectangular light. Aim its
centre at a world point, set the full width and height in mm and roll in
millidegrees. Power is spread over the rectangle. Long narrow panels give
polished parts a strip highlight. For example, this places a warm panel
above and to the left of the origin.

```flex
engine_softbox(e,1,-2400,3300,1900,0,0,0,1800,410,15000,0xffdfac,6200,220);
```

Calling `engine_emitter` again replaces the panel with a spherical lamp.
The GPU raster shader integrates the projected solid angle and approximates
the specular integral using the four corners in GGX half-vector space.
Software uses a directional approximation with the average half extent.
Only the key sun casts a shadow map. The Vulkan tracer samples the actual
rectangle and tests visibility to the sampled point.

Full-quality raster frames with shadows and post-processing also estimate
how much skylight and local illumination each surface receives. The SDK
voxelizes shadow casters in world space, including objects outside the
camera, so a table shades the floor under it even in a room with no sun.
The same field works with `engine_indirect` and shadows when post is off.
The 128³ field uses six R8 levels (2,396,736 bytes on the GPU), plus
CPU coverage counts and a record per node. Meshes, poses, cutouts and
visibility changes update the affected regions. A change to the camera,
light or surface tint reuses existing coverage. Large changes in scene
extent can trigger a full refit. Alpha-blended surfaces, hidden nodes,
overlays and `ENGINE_NO_SHADOW` objects do not block these rays.
Thin details below the cell size can lose contrast.

Use `engine_effects(e,flags,shadow_size,exposure)` to replace the automatic
pass policy. This also suppresses automatic probe creation and uses a point
sun unless a radius was set explicitly. Existing environment maps remain.
Combine `ENGINE_OCCLUSION`, `ENGINE_SHADOW`, `ENGINE_DEPTH` and `ENGINE_POST`.
Shadow maps accept 32 through 4,096
pixels per side. Exposure 1,000 is neutral. The engine schedules eligible
shadow refreshes, reflections, depth, opaque, transparent, selection,
overlays and post-processing. It can add a depth prepass for large scenes.
`engine_reflector(e,id,local_y,strength)` marks one horizontal mirror on
an opaque node. Use 0–1,000 strength and a perspective view from above.

The shared [raster shaders](../render/shaders/engine-fragment.seta) use GGX,
Smith masking, Fresnel, image lighting and a clearcoat layer. Full quality
with floating-point post targets adds linear HDR, depth-based contact
shading, bloom, edge reconstruction and a filmic display curve. The key
light casts directional shadows. Local lights use approximate soft shadows. Glass
samples the opaque image, so it cannot refract offscreen content or another
pane. The mirror draws opaque geometry at half resolution. Software uses
per-vertex lighting and simpler map, shadow and post filters. It omits the
mirror. A scene can look different across device classes.

Use `engine_indirect(e,radius,occlusion,bounce)` to replace the standard
contact filter on full-quality HDR perspective images. Radius in mm
(1–100,000) limits the search for nearby surfaces. Occlusion 0–2,000
controls attenuation and bounce 0–1,000 controls diffuse colour picked up
from those surfaces. A radius of zero restores the standard filter. This
screen-space estimate uses visible colour and depth alongside the
world-space shadow field. Radius and occlusion also control the reach
and strength of the field's ambient shading. The ray preview uses these
settings to adjust the near-field contribution of the first bounce. Traced
photos integrate indirect light without that adjustment.

### Automatic photography

For native photography, call `engine_photo(e,path,samples,aperture,focus,softness)`
or `engine_expose(e,out,samples,aperture,focus,softness)` with a caller-owned
RGBA8 buffer. Pass `ENGINE_AUTO` for `samples` to let the engine select
both the rendering method and its sample count at capture time. If the
tracer cannot start, the engine uses the raster device's sample budget.
An explicit count is preserved across fallback. For a photo taken across
event polls, query `engine_photo_samples(e)` when the shutter opens.
This is also the default for `host.expose()`. A result of one
means the presenter can save its current frame. More than one sample
requests full quality and restores the camera and quality policy afterwards.
Explicit sample counts range from 1 to 256. Aperture is pupil **radius**
in mm, focus is axial distance in mm (0 uses the target), and softness
is the sun's angular radius in milliradians. Use a
perspective view for nonzero aperture. GL with post combines the exposures
in a 32-bit floating-point linear buffer before tone mapping. Software and
the fallback for insufficient float-target memory use an approximate linear
average of display samples. The path tracers accumulate linear radiance,
use measured variance to filter the result, then apply bloom and the
display curve. The HSA sensor also models lens falloff.

On native Linux, `ENGINE_AUTO` chooses between these methods for a still.

| Request and available resources | Method |
| --- | --- |
| `ENGINE_AUTO` (0) for `engine_photo` or `engine_expose` | Choose the best compatible renderer and its recommended count |
| One sample | Submit one interactive frame, which can be ray traced |
| 2–7 samples | Fast sampled rasterization |
| 8–256 samples and a compatible native perspective scene | Try Vulkan ray queries first, then the HSA gfx1201 tracer on Linux. Both trace up to three bounces below 32 samples and five thereafter |
| No compatible tracer, unsupported scene, insufficient working memory or recoverable device failure | Rasterize the full exposure on the best supporting preview device |

Both tracers require `ENGINE_SHADOW` and `ENGINE_POST`. They use original
mesh detail, transformed instances, texture and material maps, the sun,
finite lights, the environment, thin sheets, reflection and single
scattering in air. They build acceleration structures from all
active meshes so offscreen geometry can cast shadows, reflect and return
light. Their sampling and reconstruction differ, so their images can
differ even with the same sample count.

Vulkan uses the same [glass model](#refractive-glass) as the preview.
The Linux HSA tracer refracts camera and bounce rays at the surfaces
and approximates direct light through glass with one tinted pane per
instance, including reflection losses at both interfaces. Selection and technical
overlays and orthographic cameras use rasterization. The HSA path also
requires meshes with at most 65,535 triangles and coordinates in its
supported range. Explicit GL and software requests stay on those
devices. An explicitly requested RDNA device requires a supported RDNA
path. Browser photography uses the browser presenter.

The recommended sample count is 64 when the scene, current device and
memory budget support tracing, 16 on an HDR graphics presenter, four
on software, or one for a presenter that can only save a frame.
At low sample counts fine
highlights and indirect illumination can still show noise. A stationary
photo can also be integrated between event polls with
`engine_photo_sample(e,out,i,count,aperture,focus,softness)`. Supply
indices in order starting at zero, with the same camera, scene and
lens settings. Only the last call needs an output buffer. Changing the
scene or lens cancels the still on the next step. A redraw, recovery,
`engine_shutter_cancel(e)` or closing the engine releases unfinished
photo resources. A traced photo leaves the preview image intact.

The film working set counts the live preview against the configured
nonzero `engine_limits` budget. Vulkan uses at most 2,097,152 working
pixels per tile at 52 bytes per pixel, subject to the device's storage
range. HSA also caps storage at half the GPU's memory. Large frames use
overlapping tiles with identical
full-frame sampling coordinates. A 16-pixel margin covers eight pixels
of variance filtering and eight of optical bloom on each interior edge.
Once the shot resolves, the temporary acceleration structures, textures,
modules and tile storage are released. The preview device stays available.
Precompiled kernels ship with the SDK. To rebuild from the source checkout,
run `python3 scripts/gen-engine-rays.py` for Vulkan (glslangValidator and
spirv-val required) or `FLEXSCRIPT=/path/to/flexscript python3 scripts/gen-engine-film.py`
for HSA. Append `--check` to compare against the checked-in bundles.

In a browser, `await host.expose({aperture:58, focus:5550, softness:85})`
uses the requested dimensions even when the interactive preview is
smaller. Omit `samples` or set it to zero for automatic selection. For a
specific count use 2–256. On WebGPU, eligible stills of 8–31 samples use
three bounces and 32–256 use five. The compute tracer uses the same
perspective, lighting and material requirements as the WebGPU preview,
independently of the interactive quality profile. A moving shutter,
technical overlays and selection use rasterization.

The WebGPU film borrows compatible meshes, maps and mesh BVHs from the
preview when their geometry revisions match. It builds its own full-detail
instance tree. It stores
linear radiance and variance in 32-bit floats and denoises at three scales
before bloom and tone mapping. A tile holds at most 524,288 working pixels
at 48 bytes each, with the same 16-pixel overlap as native. A separate
RGBA8 texture holds the completed crops. Only the final image is presented.
The photo can be larger than the preview. Use `canvas.width` and
`canvas.height` for the published image dimensions. The preview keeps
its own size and history for picking, cancellation and the next render.

If tracing cannot start, the automatic count drops to the raster budget.
WebGPU and WebGL 2 raster photos require floating-point targets and
`ENGINE_POST` and accumulate into RGBA16F. Software uses the same
display-sample accumulator as native, also available via `engine_expose`
in Wasm without a presenter. The presenter yields to the browser between
samples. Supply an AbortSignal in `signal` or call `host.render()` to
interrupt it. An optional `onProgress(done,total)` reports progress in
full-frame sample equivalents across tiles. A false return means the
exposure was interrupted, unsupported or over budget.

### A moving exposure

Animate the local poses and camera at each sample to capture motion blur,
including the changing lighting, reflections and shadows. For example, at
25 fps a 180° shutter spans 20,000 microseconds. The SDK divides it into
equal time intervals centred on the frame and visits them out of order.
Use absolute animation time for each pose.

```flex
let i=0;
while i<12 {
    let dt=engine_shutter_offset(i,12,20000);
    animate(e,frame_time_us+dt);
    if !engine_shutter_sample(e,out,i,12,20,5550,45) {return 0;}
    i=i+1;
}
```

`animate` is the application's pose function. `out` receives the final
RGBA8 image only after the last sample. Start at index zero and submit
2–256 consecutive samples at the same dimensions. `engine_shutter_cancel(e)`
abandons the exposure, as does an ordinary render. A fixed pose can use
`engine_expose` to reuse the visibility list across lens samples.

On the browser presenter, pass `shutterUs: 20000` and a synchronous
`onPose(offsetUs, index, count)` callback to `host.expose`. Update the
scene inside this callback. A false return cancels the exposure. Both
APIs restore the unjittered camera and light after each sample and leave
the application at its most recently supplied pose.

Useful visual references include Three.js examples of
[HDR lighting](https://threejs.org/examples/webgl_materials_envmaps_hdr.html),
[clearcoat](https://threejs.org/examples/webgl_materials_physical_clearcoat.html)
and [transmission](https://threejs.org/examples/webgl_materials_physical_transmission.html).
Meridian uses its own procedural assets and SDK shaders.

## Budgets and measurements

`engine_limits(e,min_millipixels,distance,gpu_bytes,retain_frames)` defaults
to a 0.5 pixel diameter, unlimited distance, 256 MiB estimated GPU storage
and 60 unused frames of retention. Zero disables a size, distance or memory
limit. Unused GPU assets can retire sooner under pressure. The scene keeps
immutable CPU data until close so it can recover a lost device.

`engine_profile(e,ENGINE_ADAPTIVE,16667)` starts at full quality and uses
elapsed microseconds with hysteresis. On the browser the presenter keeps
one asynchronous completion marker to notice when the GPU falls behind.
`engine_work_us(e)` returns the last timing input, the greater of CPU
submission time and the age of unfinished work at the marker. It is an
estimate of load. `ENGINE_FRAME_US` reports CPU time separately.
Vulkan waits for each frame and uses those timings to keep full lighting
density when the GPU can sustain the requested rate.
For adaptive WebGPU camera motion the presenter also times completion of
submitted ray frames. Four slow frames lower the lighting sample cap. Ten
fast frames can raise it. Stationary samples do not adjust this cap.
`engine_interacting(e,1)` favours responsiveness, and
`engine_interacting(e,0)` requests full sampling again. These timing
decisions preserve display-space LOD, shadow maps, local shadows, haze,
reflections and the display curve. Planar mirrors keep updating during
camera motion unless the GPU memory budget requires a lower quality level.
For a fixed policy use `ENGINE_FULL`,
`ENGINE_BALANCED` (coarser LOD, half shadow size, no post or mirror) or
`ENGINE_FAST` (also skips depth prepass and shadows).
If a frame exceeds the memory budget, adaptive mode tries less expensive
quality levels on the current GPU before switching devices. It remembers
the affordable level across idle frames. A larger budget or smaller
working set lets it try the higher levels again.

For an offscreen OpenGL scene with fixed quality, a zero time budget
opts into external pacing. With `engine_profile(e,ENGINE_FULL,0)` the
raster preview flushes commands and returns before GPU completion.
`ENGINE_FRAME_US` then measures CPU submission. Pixel readback still
waits for the image. A presenter using another shared GL context must
synchronize rendering and texture reuse in both directions and bound its
queue. Pass a normal budget such as 16667 to restore blocking submission.
Adaptive profiles and other backends require a positive budget.

Read `engine_stat(e,field)` after a successful frame. For a raster photo
the counters describe the last internal sample except for exposure totals.
`engine_photo_method(e)` reports `ENGINE_PATH_TRACED`,
`ENGINE_RASTERIZED` or, for a single preview frame, `ENGINE_RAY_TRACED`,
independently of `engine_backend(e)`. For logs,
use `engine_photo_method_name(e)` and `engine_photo_reason_name(e)`.
Traced stills report the whole scene in `ENGINE_INSTANCES` and
`ENGINE_TRIANGLES`, peak working memory in `ENGINE_GPU_BYTES`, retained
preview memory in `ENGINE_RESIDENT_BYTES`, and the bounce limit and tile
count through `engine_photo_bounces(e)` and `engine_photo_tiles(e)`.
Ray previews report the camera-visible set separately from the active
instances used by secondary rays. Traced photos skip visibility culling.

| Fields | Meaning |
| --- | --- |
| `ENGINE_TRANSFORMS`, `ENGINE_BOUNDS`, `ENGINE_TESTED` | Recomputed poses, refitted bounds and instance visibility tests |
| `ENGINE_VISIBLE`, `ENGINE_CULLED`, `ENGINE_GROUPS_CULLED`, `ENGINE_OCCLUDED`, `ENGINE_COARSE` | Visible and rejected geometry, skipped branches, occlusion and display LOD |
| `ENGINE_PASSES`, `ENGINE_BATCHES`, `ENGINE_DRAW_CALLS`, `ENGINE_TRIANGLES`, `ENGINE_SHADOW_UPDATES` | Planned pass mask and batch count, actual submissions including filters, triangles executed and shadow refreshes. Cached frames issue zero draws and zero triangles |
| `ENGINE_UPLOAD_BYTES`, `ENGINE_GEOMETRY_BYTES`, `ENGINE_TEXTURE_BYTES`, `ENGINE_INSTANCE_BYTES`, `ENGINE_UNIFORM_BYTES` | Data sent to the device, total and by class |
| `ENGINE_DISPATCHES`, `ENGINE_AS_BUILDS` | Vulkan or WebGPU compute dispatches and acceleration structures built or refitted this frame. A changed ray preview runs six dispatches. A settled one runs zero |
| `ENGINE_RAY_WIDTH`, `ENGINE_RAY_HEIGHT` | Lighting grid of the last ray preview, or zero without one. Compare with `engine_width(e)` and `engine_height(e)` for the displayed image |
| `ENGINE_PRESENT_BYTES` | RGBA bytes uploaded to the window for a traced preview, included in `ENGINE_UPLOAD_BYTES`. Zero offscreen and on WebGPU, which copies the output on the GPU |
| `ENGINE_GPU_BYTES`, `ENGINE_RETIRED`, `ENGINE_CACHE_HITS`, `ENGINE_FALLBACKS` | Estimated SDK allocations excluding driver overhead, eviction count, reuse and device changes |
| `ENGINE_BUDGET_STEPS` | Optional probe or quality reductions needed to fit this frame into the device memory budget |
| `ENGINE_PLAN_US`, `ENGINE_FRAME_US` | Planning and total frame time in microseconds. Vulkan waits for tracing to complete. WebGPU preview work can outlast submission |
| `ENGINE_SAMPLES`, `ENGINE_LINEAR_SAMPLES`, `ENGINE_EXPOSURE_US` | Completed sample count, samples integrated before tone mapping and total time before PNG encoding |

The [regression benchmark](../../tests/render/engine.flex) uses 1,024
independently tinted instances. It checks one draw per geometry pass,
zero draws and uploads at rest and one 80-byte instance upload for one rotation
with stable draw order. Hiding an instance or changing a texture can
reorder a batch and require a larger range.

The second case animates one pivot in a bank of 512 mechanical gauges.
Each has a fixed dial, a pivot, a needle and an enamel tip. The pivot
rotation changes three of 2,048 transforms and two of 1,536 visible mesh
records. The test checks five bounds refits, a shadow refresh and 160
bytes uploaded on OpenGL, with no geometry upload. Frame times are
reported for the local device and are never used as pass criteria.
Pass `--benchmark` for repeated EGL measurements. After three warm-up
frames, the test records 51 stationary and 51 moving frames for each
scene. It waits for GL completion per frame and reports median planning
time, median completion latency and the 95th percentile in microseconds.

From a checkout or unpacked library bundle, run the CPU suite or enable EGL and the Node
Wasm tests. The optional Chromium test exercises both graphics APIs using
SwiftShader, compares presented frames and checks the offline controls.
On a ray-query GPU add `--rays` for preview and photo tests, including
reprojection, occlusion, blended layers, [glass optics](../../tests/render/glass.flex),
coloured shadows, incremental updates, resource recovery, cancellation
and tile seams. This also runs the
[Sunroom benchmark](../../tests/render/ray-kitchen.flex).
It discards eight warm-up moves and reports the median and 95th percentile
of 61 timed camera moves, then checks the 64-sample image, idle redraw
and a single lemon edit. Add `--window` to include presentation. Use
`--film` alone to exercise automatic native photography, which can use
Linux HSA on gfx1201 when Vulkan ray queries are unavailable.

After `--web`, pass `--rays` to the Chromium harness to test the actual
embedded WGSL module. The orrery module supplies a small test scene for
shadow, alpha blending, glass, reflection, refit, cancellation and tile checks. The kitchen
module measures 61 warmed camera moves per profile, including WebGPU
completion, and compares the last moving frame and the first stopped
frame with a settled view at the same pose. It optionally takes a
path-traced photo. Use `--hardware`
for a physical Vulkan adapter. Without it, the harness enables compute
on SwiftShader for correctness tests. The larger kitchen test is intended
for hardware. Set `FLEXSCRIPT_RAY_CAPTURE=build/render/web` to write the
first, settled, moving and photo frames as PNGs with that prefix.

```sh
mkdir -p build
flexscript scripts/test-render.flex -o build/test-render
build/test-render --compiler flexscript
build/test-render --compiler flexscript --engine-gl --web
build/test-render --compiler flexscript --benchmark
SDL_VIDEODRIVER=offscreen build/test-render --compiler flexscript --gpu --window
SDL_VIDEODRIVER=offscreen build/test-render --compiler flexscript --rays --window
node tests/render/browser.mjs build/render/orrery.wasm chromium
node tests/render/browser.mjs build/render/orrery.wasm chromium --compact --photo
node tests/render/browser.mjs build/render/kitchen.wasm chromium --compact --photo
node tests/render/browser.mjs build/render/kitchen.wasm chromium --compact --webgl
node tests/render/browser.mjs build/render/kitchen.wasm chromium --hardware --compact --webgl --photo
node tests/render/browser.mjs build/render/kitchen.wasm chromium --compact --software --photo
node tests/render/browser.mjs build/render/orrery.wasm chromium --rays
node tests/render/browser.mjs build/render/orrery.wasm chromium --hardware --rays
node tests/render/browser.mjs build/render/orrery.wasm chromium --hardware --programs
node tests/render/browser.mjs build/render/kitchen.wasm chromium --hardware --rays --photo
node tests/render/browser.mjs build/render/impact.wasm chromium
node tests/render/browser.mjs build/render/impact.wasm chromium --webgl
node tests/render/browser.mjs build/render/impact.wasm chromium --software
```

On a supported Radeon device, pass `--engine-rdna` with
`FLEXSCRIPT_RDNA_KERNELS` set to the matching raster kernel directory.
This adds a live terrain deformation and rigid fragment test to the
standard suite.
