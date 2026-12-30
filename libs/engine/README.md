# Retained 3D scenes

Start with `import "engine";`. Build a scene once, share its meshes and
materials, then animate local transforms. The SDK selects the device, finds
visible objects, picks display detail, batches compatible instances and
updates the resources for each pass. See the [small working program](../../docs/render.md#building-a-3d-application)
or the [complete animated scene](../../examples/render/orrery-scene.flex).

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
build/render/kitchen --width 960 --samples 4 --stats
flexscript examples/render/kitchen-page.flex -o build/render/kitchen-page
build/render/kitchen-page --compiler flexscript
```

Open `build/render/sunroom.html` locally. Click a surface to set focus,
then select **Refine** and **Save PNG**. No server or network is required.

## Run Meridian

Meridian is a mechanical orrery with linked moving parts, a luminous stone
sun, a turned brass chapter ring and a polished tabletop. The same
Flexscript scene runs in a window, in a browser and offscreen. All of its
geometry, textures and lighting are generated locally.

![A brass orrery with a glowing sun, an enamel globe and a ringed planet reflected in a dark stone tabletop](../../examples/render/meridian.webp)

*Studio lighting, 2,048 × 1,280, 128 samples. The native OpenGL renderer
produced this frame with the capture command below. The WebP is for this
guide only. The running example builds the scene from scratch.*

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
Moving the view cancels an unfinished exposure. Meridian samples 16 times
on supported GPU devices and four times on software.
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
| Linux desktop | Configured RDNA4 preview on compatible hardware, OpenGL 4.5 window, then software canvas |
| Linux headless | Configured RDNA4 preview, surfaceless EGL OpenGL 4.5, then CPU RGBA |
| Browser | WebGPU, WebGL 2, then Wasm rasterization and Canvas 2D |
| Wasm without a presenter | Software RGBA in linear memory |

Explicit `ENGINE_GL`, `ENGINE_RDNA`, `ENGINE_WEBGPU`, `ENGINE_WEBGL2` and
`ENGINE_SOFTWARE` requests are strict. Use `engine_backend(e)` to check the
active device after rendering. AUTO can switch when the required features
or buffers are unavailable. `engine_recover(e)` retries native selection
and reuploads from the retained CPU assets. The browser presenter offers
`await host.restore()`. Both preserve node IDs and local poses.

To opt into the [RDNA4 preview](../render/raster/README.md), set
`FLEXSCRIPT_RDNA_KERNELS` to a trusted directory of matching gfx1201
kernels, or use `engine_open_with_kernels(title,w,h,capacity,backend,dir)`.
The preview accepts a perspective view, bounded triangle counts and a
subset of materials. A scene using the full lighting stack, mapped normals,
selection, a planar reflector or multi-sample photography uses the next
compatible device in AUTO. The separate [RDNA4 path tracer](../render/path/README.md)
remains available for film workflows.

In a native window, drain events with `engine_update(e)` or read individual
borrowed GUI events with `engine_poll(e)`. Both handle resize and quit.
If several windows share the GUI queue, use one `gui_poll(event)` loop
and offer each event to each scene with `engine_event(e,event)`. It
returns zero for input targeting a different window. A global quit applies
to every scene. Check `engine_running(e)` before submitting another frame.
Call `engine_render(e)` after updates and check its result. For a still,
`engine_capture(e,path)` saves the last successful frame. `engine_rgba(e)`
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
host.render()
// When the view closes
host.close()
instance.exports.engine_close(scene)
```

Use BigInt for Flexscript integer arguments in JS. Avoid retaining memory
views across Wasm calls that could grow memory. On a connected canvas,
`host.render()` plans, submits and presents a frame in one call. An unchanged
scene reuses the visible pixels. Call `host.render({force:true})` if another
component has drawn over the canvas or cleared it.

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
  target 144,000 pixels or fewer. At larger display sizes adaptive quality
  can reduce each axis to 85% or two thirds during sustained load. Use
  `engine_width` and `engine_height` for the actual backing size. A browser
  presenter can opt out with `{adaptiveResolution:false}` as the fourth
  argument of `connectEngine`. Headless renders keep their exact dimensions.

Groups with bounds entirely outside the frustum skip traversal. Occlusion
uses conservative interiors of solid primitives, up to 32 screen rectangles.
Arbitrary meshes, transparent materials and alpha cutouts cannot act as
occluders.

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
Mesh and texture constructors copy and deduplicate immutable data.
Release scratch space with `engine_buffer_free(buf,bytes)`.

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
| `engine_glass(e,rgb,ior,roughness,thickness)` | Tinted dielectric. IOR in thousandths, e.g. 1,520 for crown glass. Thickness in mm |
| `engine_surface(e,rgb,opacity,texture,emission,gloss)` | Opacity 0 to 255. Gloss equals 1,000 minus roughness |
| `engine_texture(e,rgba,w,h)` | Top-down RGBA8, up to 4,096 per side. Native `engine_decode_texture(e,data,bytes)` accepts encoded image data |
| `engine_maps(e,material,normal,orm)` | Tangent-space +Y normal and linear red occlusion, green roughness, blue metalness multipliers |
| `engine_cutout(e,material,cutoff)` | Texture alpha threshold 1 to 255 on opaque materials. Use 0 to ignore or −1 to blend |
| `engine_wrap(e,material,u,v)` | `ENGINE_CLAMP`, `ENGINE_REPEAT` or `ENGINE_MIRROR` on each axis |

Variants return new or interned material IDs. Assign them with
`engine_set_material(e,id,material)`. Use `engine_tint(e,id,rgb)` for a
per-instance base colour override or −1 to clear it. Instances with
different scalar properties can share one draw if the mesh, texture
bindings and pass agree. Transparent objects retain stable back-to-front
order by centre depth. Intersecting transparent geometry can still need
separate meshes.

The GL and WebGPU adapters generate mip chains for surface maps once at
upload. LOD uses gradients from before the UV wrap, and averaged normal
length increases roughness on distant detail. The memory estimate includes
the whole chain. Texture transfer counters count the original pixels.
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
is a shortcut for slot zero. Emissive materials brighten themselves. Place
an emitter to illuminate their surroundings.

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
On GPUs the shader integrates the projected solid angle and approximates
the specular integral using the four corners in GGX half-vector space.
Software uses a directional approximation with the average half extent.
Only the key sun casts a shadow map.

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

The shared [GPU shaders](../render/shaders/engine-fragment.seta) use GGX,
Smith masking, Fresnel, image lighting and a clearcoat layer. Full quality
with floating-point post targets adds linear HDR, depth-based contact
shading, bloom, edge reconstruction and a filmic display curve. The key
light casts shadows. Local lights approximate finite emitters. Glass
samples the opaque image, so it cannot refract offscreen content or another
pane. The mirror draws opaque geometry at half resolution. Software uses
per-vertex lighting and simpler map, shadow and post filters. It omits the
mirror. A scene can look different across device classes.

Use `engine_indirect(e,radius,occlusion,bounce)` to replace the standard
contact filter on full-quality HDR perspective images. Radius in mm
(1–100,000) limits the search for nearby surfaces. Occlusion 0–2,000
controls attenuation and bounce 0–1,000 controls diffuse colour picked up
from those surfaces. A radius of zero restores the standard filter. This
estimate uses visible colour and depth. It cannot shade from offscreen
surfaces or trace multiple bounces. Photography varies the sample
directions across the exposure.

For native photography, call `engine_photo(e,path,samples,aperture,focus,softness)`
or `engine_expose(e,out,samples,aperture,focus,softness)` with a caller-owned
RGBA8 buffer. Use `engine_photo_samples(e)` for the SDK's interactive
sample count, also the default for `host.expose()`. A result of one
means the presenter can save its current frame. More than one sample
requests full quality and restores the camera and quality policy afterwards.
The sample count is 1–256, aperture
is pupil **radius** in mm, focus is axial distance in mm (0 uses the
target), and softness is the sun's angular radius in milliradians. Use a
perspective view for nonzero aperture. GL with post combines the exposures
in a 32-bit floating-point linear buffer before tone mapping. Other paths,
including an insufficient float-target budget, use an approximate linear
average of display samples. This is sampled raster photography.

In a browser,
`await host.expose({samples:16, aperture:58, focus:5550, softness:85})`
renders at the requested dimensions even when the interactive preview is
smaller. On WebGPU and WebGL 2 this requires floating-point targets and
`ENGINE_POST` and accumulates into an RGBA16F target. Software uses the
same display-sample accumulator as native, also available directly via
`engine_expose` in Wasm without a presenter. The presenter yields to
the browser between samples. Supply an AbortSignal in `signal` or call
`host.render()` to interrupt it. An optional `onProgress(done,total)`
receives the submitted sample count. A false return means the exposure was
interrupted, unsupported or over budget. The presenter never publishes a
partially accumulated photo.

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
`engine_interacting(e,1)` favours responsiveness, and
`engine_interacting(e,0)` requests restoration. Adaptive quality keeps
planar reflections up to date as the camera moves, even when it reduces
shadow detail or skips post-processing. The renderer can still drop the
mirror to fit the GPU memory budget. Stationary frames restore detail.
For a fixed policy use `ENGINE_FULL`,
`ENGINE_BALANCED` (coarser LOD, half shadow size, no post or mirror) or
`ENGINE_FAST` (also skips depth prepass and shadows).
If a frame exceeds the memory budget, adaptive mode tries less expensive
quality levels on the current GPU before switching devices. It remembers
the affordable level across idle frames. A larger budget or smaller
working set lets it try the higher levels again.

Read `engine_stat(e,field)` after a successful frame. Counters describe
the last internal sample of a photograph except for its exposure totals.

| Fields | Meaning |
| --- | --- |
| `ENGINE_TRANSFORMS`, `ENGINE_BOUNDS`, `ENGINE_TESTED` | Recomputed poses, refitted bounds and instance visibility tests |
| `ENGINE_VISIBLE`, `ENGINE_CULLED`, `ENGINE_GROUPS_CULLED`, `ENGINE_OCCLUDED`, `ENGINE_COARSE` | Visible and rejected geometry, skipped branches, occlusion and display LOD |
| `ENGINE_PASSES`, `ENGINE_BATCHES`, `ENGINE_DRAW_CALLS`, `ENGINE_TRIANGLES`, `ENGINE_SHADOW_UPDATES` | Planned pass mask and batch count, actual submissions including filters, triangles executed and shadow refreshes. Cached frames issue zero draws and zero triangles |
| `ENGINE_UPLOAD_BYTES`, `ENGINE_GEOMETRY_BYTES`, `ENGINE_TEXTURE_BYTES`, `ENGINE_INSTANCE_BYTES`, `ENGINE_UNIFORM_BYTES` | Data sent to the device, total and by class |
| `ENGINE_GPU_BYTES`, `ENGINE_RETIRED`, `ENGINE_CACHE_HITS`, `ENGINE_FALLBACKS` | Estimated SDK allocations excluding driver overhead, eviction count, reuse and device changes |
| `ENGINE_BUDGET_STEPS` | Optional probe or quality reductions needed to fit this frame into the device memory budget |
| `ENGINE_PLAN_US`, `ENGINE_FRAME_US` | CPU planning and frame submission time in microseconds. Asynchronous GPU execution can outlast submission |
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

```sh
mkdir -p build
flexscript scripts/test-render.flex -o build/test-render
build/test-render --compiler flexscript
build/test-render --compiler flexscript --engine-gl --web
build/test-render --compiler flexscript --benchmark
SDL_VIDEODRIVER=offscreen build/test-render --compiler flexscript --gpu --window
node tests/render/browser.mjs build/render/orrery.wasm chromium
node tests/render/browser.mjs build/render/orrery.wasm chromium --compact --photo
node tests/render/browser.mjs build/render/kitchen.wasm chromium --compact --photo
node tests/render/browser.mjs build/render/kitchen.wasm chromium --compact --webgl
node tests/render/browser.mjs build/render/kitchen.wasm chromium --compact --software --photo
```
