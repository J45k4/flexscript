# CPU effect geometry

Import `libs/fx/geometry.flex`. Allocate once per batch and reuse both the CPU
storage and a `render_packed_mesh`. Each quad costs 216 bytes and emits six
triangle-list vertices. Use a material with float3 position, float3 normal,
float2 UV and uint packed at locations 0–3. The material decides how to shade
the quad, for example by sampling a soft sprite with its UVs.

```flex
// Setup with an existing renderer device and material.
let bytes=fx_geometry_bytes(4096);
let batch=fx_geometry_init(alloc(bytes),bytes);
let mesh=render_packed_mesh(device);
render_material_state(material,1,0);

// Each frame after updating the view and simulation.
fx_geometry_reset(batch);
let right=render_view_right(view);
let up=render_view_up(view);
fx_beam(batch,start,end,facing,80,0xff55cfff);
fx_trail(batch,history,samples,24,facing,160,0xb0ffffff);
fx_sim_billboards(batch,sim,right,up);
if fx_geometry_count(batch) && fx_geometry_upload(batch,mesh) {
    render_mesh_draw(mesh,material,1,0,fx_geometry_count(batch));
}

// At shutdown.
render_mesh_close(mesh);
syscall(11,batch,bytes,0,0,0,0);
```

Positions and directions are pointers to three signed 64-bit words. Positions,
full widths and radii use millimetres. Supply orthonormal right and up axes in
millionths. Their cross product is the front normal. For camera-facing strips
use a vector toward the camera, such as the negated view forward vector.
Strides are bytes. Append functions return quads added, while
`fx_geometry_count` returns vertices. Invalid or oversized shapes add nothing.
Particle batches stop when full and preserve input order. Sort translucent
particles back to front before batching when required.

- `fx_ribbon(batch,points,n,stride,facing,startWidth,endWidth,packed)` joins
  adjacent XYZ samples and interpolates width. U follows sample index and V
  crosses the strip. Avoid coincident or end-on tangents. A trail takes
  oldest-to-newest samples and tapers to zero at the oldest point. A beam
  uses two endpoints and constant width.
- `fx_decal(batch,center,right,up,width,height,lift,packed)` draws a flat
  rectangle offset along the normal. Use a small positive lift to avoid
  depth fighting. It does not project onto curved surfaces.
- `fx_shockwave(batch,center,right,up,maxRadius,thickness,age,lifetime,segments,packed)`
  expands linearly for ages strictly between zero and lifetime, in matching
  time units. U wraps once and V runs inward. Use at least three segments.
- `fx_billboards(batch,records,n,stride,right,up)` reads five 64-bit words per
  record holding X, Y, Z, diameter and packed value. Diameters below 2 mm
  are skipped. `fx_sim_billboards` reads the CPU simulation directly, packing
  opacity and RGB as `0xAARRGGBB`. Both emit camera-aligned squares with full
  UVs. Rotation and atlas frame selection are outside these helpers.

Run the device-free checks from the repository root with
`build/flexscript-head tests/fx/geometry.flex -o /tmp/test-fx-geometry && /tmp/test-fx-geometry`.
