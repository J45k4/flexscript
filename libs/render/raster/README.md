# RDNA4 tile rasterizer

This is a synchronous, single-sample viewport renderer for the [shared world](../../scene/world.flex).
The ordinary Flexscript kernels compile directly to gfx1201 AMDHSA code objects.
The host uses [HSA](../../../lib/hsa.flex) on Linux. It needs access to the Radeon
render device and `/dev/kfd`. There is no graphics context or HIP dependency.

## Build and call

Run from the repository root. Set `FLEXSCRIPT` to select another compiler.
The default is `build/flexscript-rt`.

```sh
libs/render/raster/build.sh build/raster-test
```

The script emits ten `raster-*.hsaco` files. They can share a directory with
the path tracer's modules. Rebuild the set together when updating the host.

```flex
import "libs/render/raster/raster.flex";

fn main() {
    h_assert(hsa_open(),"HSA required");
    let ctx=raster_create("build/raster-test");
    h_assert(ctx,"raster context");
    let w=scene_new(8,4,2);
    sc_v(w,0,0,5*65536);
    sc_identity(w+24);
    store64(w+88,-65536);
    store64(w+96,65536);
    let red=scene_material(w,sc_rgb(4096,250,100),0,2000,0);
    scene_sphere(w,red,0,0,0,65536);
    scene_sun(w,30000,45000,54000,sc_rgb(4096,3800,3400),5700,0);
    let rgba=alloc(960*600*4);
    let ids=alloc(960*600*8);
    h_assert(raster_render(ctx,w,960,600,rgba,ids),"raster frame");
    h_assert(load64(ids+(300*960+480)*8)==1,"centre pick");
    raster_destroy(ctx);
    scene_drop(w);
    hsa_close();
    return 0;
}
```

- `raster_create(dir)` returns a context or zero. Open HSA first. A trailing
  slash is optional. Reuse the context across frames and changes of resolution.
- `raster_device_bytes(ctx)` counts the rasterizer's device allocations,
  including page rounding. `raster_device_limit(ctx, bytes)` caps their growth
  and rejects limits below current usage. Zero restores unrestricted growth.
  Account for caller-owned meshes, textures, modules and host memory separately.
  `raster_upload_bytes(ctx)` reports the packed scene upload after a successful
  submission, including the triangle lookup table.
- `raster_render(ctx,w,width,height,rgba,ids)` returns 1 on success and 0 on
  invalid arguments, allocation failure or a reported HSA error. Supply writable,
  non-overlapping host buffers. Rows start at the top left with no padding.
  `rgba` receives four bytes per pixel in R, G, B, A order with alpha 255.
  Pass 0 for `ids` to skip picking. Otherwise it receives the signed 64-bit
  instance ID at object offset 16 for every pixel. Background pixels receive 0.
  An object whose ID is 0 still contributes color and occludes objects behind it.
- `raster_destroy(ctx)` releases renderer allocations and modules. Call it
  before closing HSA. The caller retains the scene, meshes, textures, gas
  buffers and HSA runtime. Serialize callers sharing the HSA queue.

The maximum image dimension is 8192 on either axis and the maximum area is
16,777,216 pixels. The focal ratio must be positive and at most 128 in Q16.
A submission can contain up to 16,777,216 source triangles, subject to
available memory. No call to `scene_build` is needed. The renderer copies the
camera, live instances, materials and lights each frame without changing the
world or the path tracer's pointers. Mesh and texture handles must remain valid
until the call returns.

## Geometry and visibility

The camera uses the same Q16 eye, right, up, forward and focal-to-sensor-height
ratio as [cine_look](../../cinema/camera.flex). Pixel centres lie at half-integer
coordinates. The two optional Brown-Conrady radial coefficients from
`scene_lens` change the sample positions for visibility and shading together.
Setup expands the frustum to include geometry visible through the lens.
The near plane is 64 Q16 units, about 0.98 mm. There is no fixed far clip
plane. Use the same metre-scale coordinates as the path renderer.

Boxes use twelve triangles and a conservative mask for faces facing the eye.
Capped cylinders and spheres select 8 to 128 sectors by projected radius. All
solids use shared, immutable unit templates with per-instance transforms.
Path meshes reuse the GPU leaves in source order plus their normal, UV and
material records. The instance material overrides triangle materials when
nonzero. Otherwise the asset material offset at instance byte 248 is applied.
A host-only mesh can supply a count at byte 80 and a pointer at byte 88.
Each triangle is ten signed 64-bit words containing three Q16 XYZ vertices
and a positive one-based material ID. This fallback uses the geometric normal
and the two source barycentrics as UVs.

1. GPU setup transforms each source triangle, clips against the near and four
   side planes in homogeneous coordinates, then triangulates the clipped
   polygon. Intersections retain the source barycentrics. Extra triangles are
   counted even if the buffer fills so setup can grow and replay safely.
2. Each projected triangle selects one bin size from 8, 64 or 512 pixels to
   limit duplication. A count pass, range allocation and fill pass build exact
   variable-length lists. Only two allocation counters cross back to the CPU.
3. Each 64-lane workgroup owns an 8 by 8 pixel tile. Each lane evaluates signed
   64-bit edge equations on a 1/256-pixel grid under the top-left rule. It keeps
   the largest positive reciprocal depth. The visibility key rounds the FP32
   value to 16 explicit fraction bits to suppress speckling on coincident
   faces. Surfaces closer than about 15 parts per million in depth can tie.
   Source order resolves ties deterministically. Each eight-byte visibility
   record retains the triangle and full FP32 depth for interpolation.
4. Only visible fragments are shaded. Perspective-correct interpolation uses
   the clipped barycentrics and reciprocal depths. The shader samples wrapping
   Q12 textures and local checker, panel, window and stripe finishes. It uses
   GGX direct lighting, metallic and roughness controls, emission and
   environment reflection. The sky supports constant, gradient, HDR map and
   [planetary atmosphere](../path/atmosphere.flex) modes.
5. The optional effects pass composites clipped exhaust and heated gas before
   tone mapping. It reads a live or cached GPU grid with trilinear
   interpolation and supports rotated volumes and padded solver cells.
   The rasterizer and path tracer share the [heat transfer and turbulence
   functions](../path/density.flex). Call `scene_volume_detail(world,ms,strength)`
   to enable turbulence on the simulation clock. Neither effect changes
   picking. The last GPU writer targets pinned HSA memory, then the host
   copies to caller buffers.

## Glass and water

Only a scene containing transmission needs the extra 24 bytes per pixel.
The [peel pass](peel.flex) finds opaque geometry behind the front surface
and estimates the depth of the first exit. The [refraction pass](refraction.flex)
projects Snell's law through that depth as a locally parallel slab.
It samples the lit opaque image in linear color with bilinear filtering
and rejects foreground taps. The environment supplies off-screen light.
The pick buffer still names the visible front surface.

The approximation handles one refractive layer. Nested dielectrics,
multiple internal reflections and off-screen occluders need film mode.
An index of 1 leaves the transmitted image in place.

## Preview limits

The rasterizer uses a pinhole camera and one centre sample per pixel.
Ray-traced reflection, dispersion, cast shadows, indirect bounces, depth of field,
motion blur and film post-processing are left to the path renderer. Lights
use their centre direction with a radius floor on point-light attenuation.
The gas preview uses up to 16 intervals per visible segment for raw fields
and up to 32 with turbulence enabled. It samples each interval at its
midpoint. Thin density features can fall between samples on a long ray.

Planet radiance is cached across camera translations and object edits.
Rotation, lens, image size and planet or sun direction changes invalidate it.
Above 1,048,576 pixels only this procedural background uses one sample per
2 by 2 footprint with bilinear reconstruction. Geometry, visibility, picking
and the other background modes stay at output resolution.

## Verification and timings

```sh
tests/raster/run.sh
tests/raster/run.sh --path --bench
```

The first command builds the raster kernels and tests in `build/raster-test`.
The 1,084 frames exercise odd sizes, both 8,192-pixel axes, output guards,
signed and zero IDs, camera and instance edits, lens distortion, clipping,
shared edges, reciprocal depth, dense bins, host and GPU meshes, textured
UVs through clipping, material offsets and overrides, lights, glass, HDR
maps, sky cache invalidation, gas retiming and effect occlusion. A glass plate test checks
2,958 transmitted pixels against an analytic solution, including 1,667
that cross a stripe boundary. The independent integer ray test
compares 3,361,792 pixel centres, allowing only boundary differences within
1/16 pixel. On the tested GPU, 32 boundary samples differed.

`--path` interleaves both renderers on a single world and checks that every
byte of the shared scene survives the raster call. Across three views,
including positive and negative radial distortion, 147 of 248,832 IDs
differed at silhouettes. All interior picks agreed.

`--bench` saves `station.png` and `rings.png` in the same private build
directory. Each measurement uses three warm-ups and 21 changing-camera frames.
Wall time includes scene submission, GPU work, synchronization and both host
outputs. It excludes context creation, scene construction, camera animation,
PNG encoding and presentation. The station uses the Orbit fixture and its
procedural planet. The rings use three instances of one 12,288-triangle mesh,
a sphere, four capped cylinders, a floor and three lights.

Measured on 2026-12-21 with an AMD Radeon RX 9070 XT (gfx1201) and Intel
Core i7-8700K on a shared desktop. Both runs use the planet shader with
cities, aurora and moon. The second run overlapped a separate Orbit render.
Counts are before clipping and face culling. The benchmark prints the
current counts as the Orbit fixture evolves.

| Scene | Pixels | Objects | Triangles | Median | p95 | Concurrent median | Concurrent p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Station | 960 × 400 | 1,280 | 15,360 | 7.071 ms | 10.607 ms | 14.951 ms | 70.950 ms |
| Station | 1920 × 1080 | 1,280 | 15,360 | 14.811 ms | 34.930 ms | 33.745 ms | 153.380 ms |
| Rings | 960 × 600 | 9 | 38,732 | 6.526 ms | 10.557 ms | 6.609 ms | 32.670 ms |
| Rings | 1920 × 1080 | 9 | 41,740 | 15.912 ms | 27.831 ms | 38.030 ms | 114.028 ms |
