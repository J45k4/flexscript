# Editable surfaces and characters

`import "cad";` exposes the cage, modifier, paint, skin and groom APIs. They
work on the CPU in native Flexscript and WebAssembly. A cage is an indexed
triangle mesh with persistent vertex IDs. Use one for an open garment,
eyelids or a deforming solid. Keep the low resolution cage as the source.
Evaluate sculpts, keys, skin and guide motion there before subdivision.

## A first edit

```flex
import "cad";

fn main() {
    cad_begin_with_budget("large");
    let neutral=cad_uv_box(cad_cage(cad_box(20,30,40)));
    let center=cad_cage_point(neutral,0);
    let raised=cad_grab(neutral,center,12000,cad_point_um(0,0,1800));
    let key=cad_shape_key(neutral,raised);
    let half=cad_shape_apply(neutral,key,500);
    let fine=cad_cage_subdivide(half,2);
    m_assert(fine,cg_error);
    let tex=cad_texture(256,256,0x293449ff);
    m_assert(cad_paint_face(tex,fine,0,300000,300000,8,0xebb977ff,850),cg_error);
    let body=cad_cage_solid(fine);
    m_assert(body,cg_error);
    return 0;
}
```

All storage uses the CAD arena, except for a Cinema rig and timeline owned
by the caller. Begin each build with `cad_begin()` or
`cad_begin_with_budget("large")` or `"xl"`. Check `cg_error` and the return
value before using results. Scratch allocations can be discarded at an arena
checkpoint only when all references to them are gone. A long-lived editor
can retain the neutral surface, editable positions, keys and textures below
a checkpoint and copy out each evaluated frame before restoring it.

## Geometry

- `cad_cage(solid)` indexes a tessellated CAD shape. To supply an open mesh,
  call `cad_cage_indexed(points,faces)`. Both arguments are `cg_array()`
  values. Append points with `cg_push(points,cad_point_um(x,y,z))` and
  oriented, zero-based triples with `cg_push_face(faces,cg_v(a,b,c))`.
  The constructor copies the arrays. Points may share a position, but each
  triangle needs three different IDs. Each axis is limited to ±5000 mm.
- `cad_cage_vertices(c)` and `cad_cage_triangles(c)` give counts.
  `cad_cage_point(c,i)` and `cad_cage_face(c,i)` return borrowed triples
  of signed 64-bit words. XYZ positions use nanometres. Treat the triples
  and `cad_cage_points(c)` and `cad_cage_faces(c)` arrays as immutable.
  `cad_cage_normals(c)` returns one unit normal per vertex scaled by 10⁹.
- `cad_cage_subdivide(c,levels)` uses Loop subdivision. Interior edges
  share an odd vertex, open edges use their midpoint and the two boundary
  neighbours have weight 1/8 each. Each level makes four triangles per
  input triangle. The evaluator checks the selected budget, winding, edges
  and connected vertex fans. UV seams stay split. Use level zero as a
  pass-through. A positive level changes connectivity and needs new skin
  and groom bindings if more animation follows.
- `cad_cage_solid(c)` requires a closed, consistently oriented mesh with
  positive volume. Coincident or collapsed geometry can make a pose
  unsuitable for manufacture. Convert at the export boundary. A solid
  keeps geometry only. `cad_subdivide(solid,levels)` is the direct route
  for a closed part.

## Sculpting, shape keys and modifiers

All brushes return another cage. They sample the input once with a cubic
falloff to zero at the radius. The centre and a grab delta are points, for
example `cad_point_um(3000,0,0)` for a 3 mm offset.

| Call | Effect |
| --- | --- |
| `cad_grab(c,center,radius_um,delta)` | Translate the affected points |
| `cad_inflate(c,center,radius_um,depth_um)` | Move along incident normals. A negative depth carves |
| `cad_smooth(c,center,radius_um,strength)` | Blend towards the mean of unique edge neighbours, 0 to 1000 |
| `cad_shape_key(neutral,target)` | Store the signed delta of every point. Inspect one with `cad_shape_delta(key,i)` |
| `cad_shape_apply(c,key,weight)` | Add a key at −1000 to 1000. Applying successive keys preserves previous edits |
| `cad_taper(c,axis,start,end)` | Scale about the bounds centre perpendicular to the axis. End factors are 1 to 10000, with 1000 for unit scale |
| `cad_cage_twist(c,axis,millidegrees)` | Rotate over the chosen axis extent by up to four turns either way |

An axis is 0 for X, 1 for Y or 2 for Z. Applying a key, skin or groom
binding requires the same vertex count and the same triangle IDs in the
same order, including winding.

Pass an ordered JSON array to `cad_modifiers(c,steps)`. The same steps can
live in a PuppyCAD v4 history feature. Import `cad/author.flex` and pass
the following object to `cad_project_add_solid_tool(project,config)`.
The selected body must still form a valid solid after the full stack.
`{"kind":"subdivide","levels":1}` also works as a standalone feature.

```json
{
  "kind": "surface-stack",
  "steps": [
    {"kind":"taper","axis":2,"start":1000,"end":850},
    {"kind":"twist","axis":2,"millidegrees":12000,"suppressed":true},
    {"kind":"shape-key","weight":350,"steps":[
      {"kind":"grab","center":[2,0,4],"radius":6.25,"delta":[0,1.5,0]}
    ]},
    {"kind":"subdivide","levels":1},
    {"kind":"inflate","center":[0,2,4],"radius":5,"depth":0.35},
    {"kind":"smooth","center":[0,2,4],"radius":5,"strength":200}
  ]
}
```

JSON lengths use millimetres. Radius and depth resolve to whole
micrometres. A nested key cannot contain subdivision or another key.
The stack accepts up to 256 steps counting nested and suppressed rows,
and up to four million total input vertices plus triangles across live
steps. Normal CAD time and mesh limits also apply. For standalone CSG
nodes use `type` for the outer operation and `source` for its input.
The history stores operations on solids. Application-specific textures,
skeletons, open cages and animation state need their own asset storage.

## UVs and paint

UVs belong to triangle corners, so splitting an island never tears a
geometric seam. Both axes use 0 to 1,000,000 with V increasing downwards.

- `cad_uv_planar(c,uAxis,vAxis)` projects bounds onto two different axes.
  `cad_uv_box(c)` assigns six tiles by dominant normal with gutters. These
  are basic projections. Overlap is possible on concave surfaces.
- `cad_uv_copy(c)` makes an independent UV layer or a zero-filled one.
  `cad_uv_set(c,face,corner,u,v)` edits that layer in place. Copy first
  when keeping an older mapping since point edits share the layer.
  `cad_uv_corner(c,face,corner)` reads a pair of words.
  `cad_uv_hit(c,face,b,d)` interpolates with barycentric corner weights
  `(1000000-b-d,b,d)`.
- `cad_texture(width,height,rgba)` creates a straight-alpha RGBA8 raster up
  to 4096 pixels per side, subject to the selected work budget. Colours
  use `0xRRGGBBAA`. Read `cad_texture_width(t)`, `cad_texture_height(t)`,
  `cad_texel(t,x,y)` or the top-to-bottom byte buffer `cad_texture_pixels(t)`.
- `cad_paint_uv(t,u,v,radius,rgba,opacity)`,
  `cad_paint_stroke(t,u,v,u2,v2,radius,rgba,opacity)` and
  `cad_paint_face(t,c,face,b,d,radius,rgba,opacity)` blend into the texture
  in place. The radius is in pixels and opacity is 0 to 1000. Break
  strokes at island jumps to avoid painting across the atlas.

## Skinning

Build `w=cad_skin_weights(c)` and call
`cad_skin_weight(w,vertex,bone,amount)` with 1 to 1000. A weight of zero
removes the bone. Each vertex accepts four different bones and the actual
sum is used for normalization. Unassigned points remain fixed. After
binding and evaluating a Cinema skeleton, call `cad_skin(c,w,skeleton)`.
The solver uses Cinema's Q16 metre transforms and applies their displacement
to the original nanometre coordinates. The rest pose retains CAD precision.
See the [animated two-bone example](tests/character.flex) for a complete
clip including the matching release calls.

## Hair and flexible guides

`cad_groom(lines)` takes an array of 1 to 1024 root-to-tip point arrays.
All lines need the same 3 to 32 samples and adjacent samples at least 10 µm
apart. All roots stay pinned in the local frame.

1. Set `cad_groom_material(g,recovery,drag)` using 1 to 1000 per tick.
   Higher recovery pulls the guides towards their original shape. More
   drag damps them faster. An optional `cad_groom_sphere(g,center,radius_um)`
   sets one collision proxy. Use radius zero to disable it.
2. Create `binding=cad_groom_binding(c,g)`. Call
   `cad_groom_attach(binding,vertex,guide,t)` to map a mesh vertex to the
   root (0), tip (1000000) or an interpolated point. A Catmull-Rom spline
   interpolates the displacement between nodes, giving the visible hair a
   continuous tangent. Multiple textured locks may follow the same curve.
3. At 60 Hz call `cad_groom_step(g,ax,ay,az)` with local acceleration in
   mm/s². Transform gravity and wind into the head frame and subtract the
   acceleration of the root. Use `cad_groom_apply(c,binding)` on the rest
   cage each frame or sample a displacement with `cad_groom_delta(g,i,t)`.
   Call `cad_groom_reset(g)` after a teleport or to replay from rest.

The shared [guide solver](../physics/strands.flex) runs damped Verlet
integration plus three distance and contact sweeps. It resolves the
last link against a spherical scalp where possible. It models grouped
motion, with no strand-to-strand collisions, twist or fluid simulation.
Run [the groom test](tests/groom.flex) for a complete binding and replay.

### Rendering a groom

Import [`cad/groom-shader.flex`](groom-shader.flex) in a typed shader to
drive a detailed surface from the same guides. These helpers use floating
point coordinates in the artist's choice of units. Keep the rest geometry,
displacements, ribbon half-widths and fibre spread in the same units.

* `groom_sample5(p1,p2,p3,p4,t)` interpolates four displacements relative
  to the pinned root at normalized distance `t` from 0 to 1. This is the
  five-node form of the solver's Catmull-Rom interpolation.
* `groom_turn(v,fromAxis,toAxis)` rotates a cross-section between two
  unit tangents. `groom_lift(n,axis,outward,height,scale)` scales the
  height above a backing surface and returns an offset, normal and tangent.
  Supply a unit normal, fibre tangent and outward direction. A scale of
  one preserves the shape. A height of zero keeps a root fixed.
* `groom_follower(seed,copy,t,spread)` gives a fine strand local offsets.
  Hold the seed and copy number constant along the curve. Multiply X by
  the ribbon half-width, add Y across the ribbon, then offset along the
  crest normal by Z. Lowering spread keeps the strands closer together.
* `groom_sheen(axis,n,halfVector,shift,power)` evaluates a cylindrical
  highlight. Pass a unit tangent, normal and light/view half vector.
  A larger positive power narrows the highlight.
* `groom_edge(center,axis,ray,edge,radius,pixelSize)` expands a centreline
  into a camera-facing ribbon. Supply the tangent and a ray from the eye
  to the centre, with edge 0 on one side and 1 on the other. Give the
  radius and the size of one pixel at this depth in model units. Project
  the resulting XYZ and interpolate W (radius in pixels) and the edge
  coordinate to the fragment shader.
* `groom_coverage(edge,radiusPixels)` returns the filtered opacity for
  these ribbons. Draw them with alpha blending after opaque surfaces.
  Keep depth testing on and depth writes off.
* `groom_facing(n,axis,view,bias)` adjusts a unit surface normal for the
  visible side of a bundle of fibres. Supply the tangent and a unit vector
  towards the viewer. Increase bias from 0 towards 1 for very fine hairs.

### Saving guide paths

`cad_groom_guides(g)` and `cad_groom_samples(g)` return the number of paths
and points per path. `cad_groom_point(g,guide,index)` copies a current point
in nanometres. Stepping or resetting the solver leaves that copy unchanged.

To capture a pose as a native PuppyCAD v4 part, import
[cad/groom-project.flex](groom-project.flex) and [cad/pcad.flex](pcad.flex).
Call `cad_project_from_groom(g,"Wind pose",600,8)` and pass the result to
`cad_project_pcad`. Each guide becomes a separate editable `pipeSweep` body
with the current control points. The diameter is in micrometres and the
section takes 6 to 32 sides. Pick a diameter small enough for the bends.
The operation checks the current CAD mesh budget and validates the whole
part once. A snapshot contains the control paths at one instant. Save the
rest cage and material parameters separately to restart the simulation.
