# A shared scene for games and film

The public entry point is [rdna.flex](../rdna.flex). A device can show a
[raster preview](../raster/README.md), accumulate paths, pick objects and
write multilayer images. Both modes consume the same [world](../../scene/world.flex)
and [materials](../materials/sample.flex). A host can run headlessly or
present the RGBA buffer through a window of its choice.

## Try it

From the checkout root, on Linux x86-64 with an HSA `gfx1201` device,
run the [complete example](../../../examples/orbit/minimal.flex).

```sh
examples/orbit/build.sh build/orbit minimal
build/orbit/minimal
```

It saves `preview.png`, `beauty.png` and `beauty.exr` under `build/orbit/`.
It verifies the same object is under the centre pixel in both modes.
The executable looks beside itself for the kernels and writes its results
there. Pass a directory as its first argument to use another set. Build
only the kernels with `examples/orbit/build.sh build/orbit kernels` for
use in your own host. The game and demonstration scenes are optional.
The [game bridge](../../game/rdna.flex) accepts existing portable
`game_scene` vertex batches and perspective `game_view` cameras. See
[the bridge test](../../../tests/orbit/bridge.flex) for a marked static
prefix, independently transformed objects, picking and a moving exposure.

## Own the scene and renderer separately

1. Call `hsa_open()`, then `rdna_create(directory,RDNA_PREVIEW)` or
   `rdna_create(directory,RDNA_FILM)`. The directory holds matching
   `.hsaco` modules. Contexts are lazy and stay warm after switching modes.
   Serialize access to the shared HSA queue.
2. Allocate `scene_new(maxObjects,maxMaterials,maxLights)` and populate it.
   Call `cine_look(world,...)` to write the current camera. For motion
   guides supply the previous camera to `cine_look(world+128,...)` and
   `scene_previous` for moving rigid poses. Static objects default to the
   same previous position. `scene_reset` clears the live counts, bindings
   and optional effects. Supply both cameras again when changing shots.
3. Use `rdna_quality(device,samples,bounces,denoise,exposure)` and
   `rdna_select(device,mode)` outside an active exposure. Samples are
   1–4096, bounces 0–32, exposure 0–1048576 in Q12. Denoising accepts
   0–5 cross-bilateral passes on the indirect term, `RDNA_LEARNED`
   for the [trained spatial filter](../learned/README.md) or `RDNA_VARIANCE`
   for the [sample variance filter](variance.flex).
4. Call `rdna_draw(device,world,width,height,rgba,ids)` once per static
   frame. Output is tightly packed RGBA8 from the upper left. Allocate
   four bytes per pixel plus eight per pixel for optional IDs. Pass zero
   to omit IDs. The film pick is the first primary sample. Background is
   zero. Changing the mode does not require replacing the world.
5. After a film exposure use `rdna_exr(device,filename,space,compression)`.
   Use `COMP_REC709` or `COMP_ACESCG` with `COMP_EXR_NONE` or `COMP_EXR_RLE`.
   Export before replacing or cancelling the frame. The linear result
   precedes bloom, lens ghosts, display curve, exposure and film grain.
6. Release the device with `rdna_destroy`, the world with `scene_drop`
   and all owned meshes, assets, simulations and maps before `hsa_close()`.
   The device does not own those resources. Check return values. Native
   path dispatch errors terminate the host with an HSA diagnostic.

The renderer accepts up to 8192 per dimension and 16,777,216 total pixels.
The main path buffers use roughly 400 bytes per pixel, in addition to
assets, acceleration structures, HSA overhead, optional passes and host
readback. Check available memory before increasing dimensions.

### Sample variance filter

With `RDNA_VARIANCE`, two extra 64-bit planes accumulate per-pixel second
moments. Each resolve estimates the standard error of the direct and
indirect RGB means separately. Three spatial passes use both estimates
along with depth, surface normals, albedo and object ID to protect sharp
reflections. Filtering changes the displayed beauty and leaves both raw
lighting passes intact. After at least 16 spectral samples a final pass
reduces false colour by averaging chromaticity over a 7 × 7 neighbourhood.
It preserves linear luma to within one Q12 step, respects object IDs and
albedo discontinuities and reduces its strength as samples accumulate.
With a single sample the filter falls back to two cross-bilateral passes.
There is no estimate of frame-to-frame error.
The mode costs an additional 16 bytes per pixel. The renderer reuses
that allocation for subsequent frames of the same size.

## Progressive rendering and shutters

`rdna_refine(d,world,width,height,rgba,ids)` starts or replaces a static
preview and returns the number of samples displayed. Continue with
`world=0`. The image is the running mean. A new world restarts a changed
view. `rdna_refine_next(d,nextWorld,width,height,rgba,ids)` continues the
same exposure after an animation step. A zero return signals a failure or
invalid request. Stop at the configured sample count. Use `rdna_cancel(d)`
before changing modes or abandoning a preview. The [game bridge test](../../../tests/orbit/bridge.flex)
compares progressive and single-call output, including object IDs.

For offline motion blur, use the following loop with the configured
sample count. The [Orbit renderer](../../../examples/orbit/main.flex)
implements it with a cut list, pose sampling, simulation and depth passes.

```flex
h_assert(rdna_begin(d,width,height,deep),"exposure");
let j=0;
while j<samples {
    let us=cine_sample_us(center_us,shutter_us,j,samples);
    evaluate_scene(world,us);
    h_assert(rdna_sample(d,world),"camera sample");
    j=j+1;
}
h_assert(rdna_resolve(d,rgba,ids,16,0,0,4096),"resolve");
```

Here `evaluate_scene` belongs to the application. The last three resolve
arguments are an optional [linear grade and temporal history](look.flex),
a cut token, and a Q12 display multiplier. Choose 8 or 16 bits per channel,
allocating four or eight bytes per pixel respectively. Both outputs are
display-referred. Submit a world on the first sample. A zero world on
later samples reuses the upload. The device borrows world resources until
the next upload, resolve or cancellation. Keep object labels alive until
the EXR is written.

## Coordinates and shading

| Quantity | Representation |
| --- | --- |
| Positions, radii, half-extents, uniform scale and unit vectors | Signed Q16, 65536 per metre or unit |
| Axes | Right-handed, Y up. A camera at positive Z can look toward the origin |
| Mesh, primitive and camera rotation | Microradians. Objects use Rz Ry Rx |
| Linear color and gains | Q12, 4096 for unity. `sc_rgb` packs three unsigned 16-bit lanes |
| Metallic, roughness and transmission | 0–4096 |
| Camera | Focal length in micrometres, focus in Q16 metres, f-number in Q16. See [cinema](../../cinema/README.md) |
| Motion | Current minus previous pixel position. Positive is right or down |

Use `scene_material` and the sphere, box, cylinder or mesh constructors.
Instance a single uploaded mesh repeatedly with `scene_instance`. One
[mesh tree](../rdna_mesh/README.md) holds up to 65,535 triangles. For
larger [imported assets](../../assets/README.md), `path_asset` splits
the upload into trees. Release the CPU asset after upload. Call
`path_asset_bind` once per palette per world reset, then
`path_asset_instance` for each pose. The GPU asset owns its texture and
geometry allocations until `path_asset_drop`. `path_hdr_open`,
`path_hdr_bind` and `path_hdr_drop` provide Radiance environment maps.

Both renderers share the glTF base color, metallic-roughness, normal,
occlusion, emissive and transmission bindings, UV0 and UV1, texture transforms,
wrapping, nearest and bilinear sampling. Base color and emissive maps
decode sRGB. Other maps are linear. The current filters have no mip chain.
The preview uses approximate transparency and lighting. Film rays use
stochastic blend coverage, shadows and indirect bounces.

The [wavefront kernels](build.sh) dispatch camera, traversal, materials,
direct lighting, shadow rays, scattering, integration and presentation
separately. The path tracer combines GGX and diffuse scattering with
next-event sampling and power-heuristic multiple importance sampling for
finite analytic emitters. Directional and spherical lights use `scene_sun`
and `scene_bulb`. Sample cost grows with lights, pixels and bounce count.
The [instance tree](../../scene/split.flex) uses a deterministic 16-bin
surface area heuristic. [Traversal](traversal.flex) reads packed 32-byte
nodes, rounds the slab bounds outwards and reuses reciprocal ray directions.

- `scene_glass` controls transmission and Q12 index of refraction.
  `scene_dispersion` enables wavelength-dependent refraction. Use
  a multiple of 16 camera samples for `scene_spectral`. Input spectra
  are reconstructed from RGB. The [camera](camera.flex) uses the largest
  cycle of 16, 32 or 64 paths that divides the exposure. Every cycle visits
  all 16 wavelengths. Longer cycles [allocate](bands.flex) extra paths to
  the bands with the strongest colour response. The final CIE projection
  compensates for that sampling probability. Dispersion and photon lookup
  use the original wavelengths. The sample order avoids near alignment
  with subpixel jitter to reduce coloured fringes on silhouettes. The
  [spectral test](../../../tests/orbit/spectrum.flex) compares a neutral
  edge with the geometric coverage of the same primary rays.
- `scene_subsurface` uses an isotropic random walk inside a closed
  dielectric. The mean free path is in Q16 metres. `scene_caustics`
  targets one analytic light and a bounded region using a photon map
  and finite gather radius. Mixed glass can reflect or transmit photons
  before a diffuse receiver collects them. Check `path_photon_hits` after
  a sample to verify receiver deposits. Each new world upload can invalidate
  that map. Reuse an unchanged pose for multiple camera paths with
  `rdna_sample(device,0)`. See the [optical tests](../../../tests/orbit/optics.flex),
  [caustic test](../../../tests/orbit/caustics.flex) and
  [moving shutter example](../../../examples/tide/main.flex).
- `scene_volume` binds a cubic GPU gas field with optional ghost cells.
  Use [the fluid API](../../physics/fluids/README.md) for a live field.
  `scene_lens` sets radial distortion. `scene_glare` adds horizontal
  diffraction and ghosts to the display path.

## Bake lighting and gas

The optional `layers` build target supplies two more native kernels.
[path_planet_hdr](dome.flex) evaluates the same analytic background as the
camera, with four samples per texel and +X at the centre of the 2:1 map.
Write the returned image with `asset_hdr_write` and free it with
`asset_hdr_free`.

For externally shaded gas, call [path_medium_create](medium.flex) with the
kernel directory, grid side and one or two samples per cell axis. The result
side is `(side - 1) * subdivisions + 1`, up to 256. The half-step version
adds samples between existing cell centres. `path_medium_grids(ctx,w,grids)`
fills four borrowed 72-byte [OpenVDB descriptors](../../assets/README.md)
for the currently bound volume. Use them before the next bake. Release
the allocation with `path_medium_drop(ctx)`.

The [bake kernel](medium-kernel.flex) evaluates the native turbulence
and transfer function without changing the simulation. It stores natural
extinction per metre and three linear emission coefficients per metre.
Use world-space integration. The coefficient conversion reproduces
the one-step radiance in a [uniform medium](../../../tests/orbit/medium.flex).
Other renderers may interpolate differently between samples.

## Play a cached volume

Import [fog.flex](fog.flex) alongside the RDNA API. After opening HSA,
the following reads one native OpenVDB frame. The example uses a 96³
grid at the origin and places it inside a two-metre cube.

```flex
let fog=path_fog_create(96);
let r=asset_vdb_reader(file);
h_assert(path_fog_read(fog,r,"density","heat","fuel",0,0,0),"gas fields");
asset_vdb_drop(r);
h_assert(path_fog_bind(world,fog,0,0,0,131072,4096,418),"volume");
```

The three trailing arguments of `path_fog_read` give the integer lattice
origin. Pass zero for an unused channel name. Density or heat must be
present. Fields share one voxel spacing and fit a cube with 2–256 cells
per side. Each Q16 value rounds to an unsigned 16-bit Q12 lane. A failed
read preserves the previous device data. `path_fog_bind` takes Q16 origin
and extent in metres, then Q12 density and brightness. It binds one cube
to the world. The same `scene_volume_detail` and `scene_volume_rotate`
calls work with live and cached fields.

To keep multiple frames on the GPU, call `pose=path_fog_pin(fog)` after a
successful read. A nonzero result owns the last upload. You can bind that
pose directly, in any order, even after the staging buffer is destroyed.
The staging buffer now needs a fresh read before it can be bound again.
A pinned pose is read-only and uses eight device bytes per cell. Release
each pose with `path_fog_drop(pose)` after the last draw.

Finish drawing before reusing the buffer for another frame. Release it
with `path_fog_drop(fog)` before closing HSA. This is visual playback.
For continuing a simulation, use a physics checkpoint with velocities,
history and boundary state. The [service module](../../../examples/orbit/breach-clip.flex)
shows playback alongside changing Alembic geometry.

## Passes and limits

Assign stable positive 32-bit IDs with `scene_id`. Bind an array of
`[id,name_pointer]` pairs with `scene_names`. The flat writer records
beauty, alpha, Z, normal, albedo, motion, material and object IDs, direct,
indirect and two Cryptomatte ranks. Coverage tracks the first four unique
nonzero IDs per pixel and keeps the two largest counts at export. Rigid
motion does not reconstruct per-vertex motion of deforming meshes.

For deep output request `deep=1` in `rdna_begin`, then call
`rdna_deep(d,path,space)` after resolve. Use RGB paths, at most 128
samples and at most 67,108,864 pixel-samples. The file carries sorted
first-surface points across the shutter and aperture. It cannot describe
continuous gas intervals or every interface along a refracted ray.
See [compositing](../../compositor/README.md) for flattening, grading and
preserving auxiliary channels.
