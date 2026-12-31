# Native surface and solid operations

The optional [hybrid compute session](hybrid.md) accelerates built-in
deformations, field sampling, cell classification and face normals.
The same API, mesh validation and geometry limits apply on CPU and GPU.

Use `import "cad";`. The implementation uses Flexscript geometry and memory
primitives. No external geometry engine is needed. A solid can feed another
operation directly.

This guide has an open channel for a 30 × 8 × 4 mm slider moving 20 mm
along X. For a convex slider, the hull of its two end positions covers
the whole straight stroke. The clearance adds 0.25 mm on each side.

```flex
import "cad";

fn main() {
    cad_begin();
    let slider=cad_box(30,8,4);
    let sweep=cad_hull_pair(slider,cad_move(slider,20,0,0));
    let tool=cad_clearance(sweep,250);
    let housing=cad_move(cad_box(46,14,10),2,-3,-3);
    let part=cad_subtract(housing,tool);
    let mesh=cad_mesh(part,"housing","Housing","#168783");
    m_assert(!cg_error,cg_error);
    let stl=cg_stl(mesh);
    m_assert(stl,"The housing is not exportable");
    m_print(1,j_encode(mesh));
    return 0;
}
```

The channel is 8.5 × 4.5 mm. The remaining housing has a volume of
4,680.5 mm³. For a concave slider, a convex hull fills every recess.
Use a Minkowski sum with a box spanning the stroke and the clearances
to follow the profile more closely.

`cad_begin()` resets errors and the standalone work budget. Check `cg_error`
before using a result. An empty Boolean intersection or an erosion without
a feasible placement can be a valid empty solid. A v4 modifier needs a
nonempty result. STL export validates the supplied mesh after conversion to
float32, including winding, edge pairing and the triangle fan around each
vertex. Cleanup and STL validation reject overlapping segments on the same
line even when their endpoints differ. These tests cannot exclude every
possible self-intersection. The binary STL buffer must fit in one arena
block (less than 16 MiB). Export larger assemblies in parts.

## Coordinates and units

Document dimensions and angles are decimal millimetres and degrees.
`cad_*` convenience functions accept integer millimetres and degrees.
Arguments ending in `_um` below are **micrometres**. For finer control,
pass integer nanometres and millidegrees to the corresponding `cg_*`
functions. A native point list is a `cg_array()` of `cg_v(x,y,z)` in
nanometres. Use `cg_push` to append, `cg_count` for length and `cg_at` to
retrieve a point.

| Flexscript call | Effect |
| --- | --- |
| `cad_cleanup(shape)` | Weld positions, clean duplicate faces and validate a closed surface |
| `cad_repair(vertices,indices,tolerance_um)` | Read JSON XYZ triples in mm and a JSON array of flat zero-based triangle indices. Zero requests cleanup only. |
| `cad_repair_indexed(text,tolerance_um)` | Read a numeric JSON mesh directly from text and apply the same repair rules. |
| `cad_simplify(shape,tolerance_um)` | Contract edges with local plane, link and orientation checks |
| `cad_hull(shape)`, `cad_hull_pair(a,b)`, `cad_hull_points(points)` | 3D convex hull of a solid, two solids, or a point list |
| `cad_minkowski_sum(a,b)` | Set of all sums of points in A and B |
| `cad_minkowski_difference(a,b)` | Set of translations t such that B + t lies inside A |
| `cad_clearance(shape,margin_um)` | Dilate with a centred axis-aligned cube for positive values. Erode with the same cube for negative values. |
| `cad_subdivide(shape,levels)` | Smooth a closed control mesh with [Loop subdivision](characters.md) |
| `cad_refine(shape,edge_mm)` | Subdivide long edges with shared midpoint vertices |
| `cad_twist(shape,degrees,chord_um)` | Rotate along Z around the XY centre with adaptive edge splits |
| `cad_bend(shape,degrees,chord_um)` | Bend X into an arc in the XZ plane with adaptive edge splits |
| `cad_surface_points(shape)`, `cad_warp(shape,targets)` | Read indexed surface points and map each to one new point |
| `cad_implicit_sphere(radius,cells)` | Sample a sphere around the origin |
| `cad_gyroid(size,period,band_thousandths,cells)` | Sample a finite gyroid sheet. For example, `cad_gyroid(20,20,650,10)` uses a dimensionless band of 0.65. |
| `cad_gyroid_clipped(size,period,band_thousandths,cells)` | Sample both sides of the sheet independently and close the ends on the box faces. |
| `cad_isosurface(field,level)` | Extract a triangulated level set from a scalar grid |

Refine, twist and bend reuse the indexed triangles when no edge needs
splitting. If a split is needed, the earlier triangles are copied once
in their original order. Twist and bend still move the vertices. All
three operations still run the usual surface and volume checks.

The scan charges three work units per triangle in every compute mode.
Each twist or bend computes one signed angle per indexed vertex per
round. The scan and the split pass share these angles. A difference above
90° forces a split even if complete turns put the midpoint back on the
chord. For tolerances up to 1000 mm, the scan checks each component before
squaring the midpoint error. Larger tolerances use the rounded distance.
The CPU remembers recently accepted edges and reuses sine and cosine
values for identical millidegree angles. A hash collision triggers a
fresh calculation.

The weld index grows with the number of unique vertices. This keeps
midpoint lookups short when a small input goes through many rounds of
refinement. Resizing preserves vertex IDs and the earliest match within
the weld tolerance. Each vertex relinked counts against the work budget.

At each used vertex A, an oriented triangle ABC links neighbour B to C.
The links must form one cycle through every incident triangle. This
checks that each edge has two opposite traversals and rejects shells
that share only a vertex. In the compact validator each worker checks
up to 128 links per vertex in a private table. The caller checks every
larger group against the same rule with one reusable table indexed by
vertex ID. STL export repeats the check independently for each part
after converting its coordinates to float32.

Once pairing is established, the overlap check visits the accepted
triangles in face order. It tests each edge once, in the direction of
increasing vertex ID. Endpoints may touch, but overlapping interiors on
the same line fail validation.

The first segment on a line defines a grid cell. Two 64-bit masks track
equal-length segments up to 64 cells away on either side, in any order.
The validator verifies the line and grid alignment with integer arithmetic.
A different length, an off-grid endpoint or a greater distance switches
that line to a balanced interval tree. The existing cells are copied into
the tree before the new segment is accepted. Hash probes, grid checks,
replayed cells and tree visits count toward the work budget.

On a team of four or more lanes the dense validator can partition line
hashes into 16 groups for meshes with at least 8,192 triangles. A unique
hash cannot have another segment on that line. For every repeated hash,
all segments go through exact line and interval tests in encounter order.
If a group exceeds its capacity or probe budget, validation retries from
the original edge stream.

The clearance cube grows each side by the requested amount. Angled faces
can move farther in their normal direction. For a different clearance
profile, pass a centred tool of the desired shape to a Minkowski operation.
General nonconvex inputs use convex decomposition. The cost increases with
the number of interacting cells.

## Editing a surface

Welding and hull creation preserve first-encounter order. A hull plane
carries an integer rejection threshold for points clearly inside it.
Candidates in the tolerance band still use the signed orientation test.
Native square roots use an initial binary64 estimate followed by exact
integer comparisons, including on both sides of a perfect square.

For ordinary polygon meshes, edge repair uses coarse prefix masks to
prune candidate vertices. Full coordinate and cross-product tests decide
which vertices split the edge. Equal projections switch to the original
spatial tree to preserve its tie break. Masks are temporary.

Simplification validates the input fans and checks edge overlap, then
reuses a scratch array of oriented incidences while trying neighbouring
vertices. A successful contraction ends the trial. Affected neighbours
are reconsidered and failed link tests can retry after other changes.
The final surface must still have positive outward volume.

## Reusing an indexed mesh

`cad_repair_indexed(text,0)` accepts an array containing XYZ triples in
millimetres followed by a flat list of zero-based triangle indices.

```flex
let tetra="[[[0,0,0],[1,0,0],[0,1,0],[0,0,1]],[0,2,1,0,1,3,1,2,3,2,0,3]]";
let body=cad_repair_indexed(tetra,0);
m_assert(body && !cg_error,"Expected a closed tetrahedron");
```

Use ordinary decimal literals in the input, with no exponent and no
nonzero digits below 1 nm. The numeric reader checks sizes, coordinates,
indices and trailing data. The lower-level `cad_read_indexed(text)`
returns raw positions and face records for placement and slicing. Only
the repair call checks for a usable closed solid. The raw layout starts
with the vertex pointer, vertex count, face pointer, face count and body
count. See [indexed sections](hybrid.md#indexed-sections) for the strides.

A large, checked surface retains the original vertex IDs, positions and
face corners. Reuse requires an exact match to the snapshot. A changed
coordinate, reordered ring or flipped face sends the surface back through
the general indexing path. Unchanged imports can share a read-only index
until subdivision needs a private copy. Every deformation still checks
for welds, invalid faces, overlapping edges and positive volume.

For regular refinement, equal-depth lattice splits can use one shared
midpoint per edge. Irregular meshes retain the adaptive splitter. A host
bend or twist can certify a short edge using a conservative bound on
chord error. Uncertain edges still get the direct midpoint test. Hull
visibility near a plane uses an exact integer determinant, with a
multiword fallback when an offset exceeds 1 m.

## Custom vertex maps and fields

Compute transformed points in Flexscript, in the same order as the input.
This example shears X by the height of each vertex.

```flex
fn shear(shape) {
    let source=cad_surface_points(shape);let targets=cg_array();let i=0;
    while i<cg_count(source) && !cg_error {
        let p=cg_at(source,i);
        cg_push(targets,cg_v(load64(p)+load64(p+16),load64(p+8),load64(p+16)));
        i=i+1;
    }
    return cad_warp(shape,targets);
}
```

Use `cg_field(lo,hi,nx,ny,nz)` for a custom implicit volume. Bounds are
native points and counts are cells. Call `cg_field_set(field,x,y,z,value)`
at each sample, including both endpoints of every axis. The position is
available through `cg_field_point(field,x,y,z)`. Samples and level are
integers in ±10¹². Values below the level are inside. Leave an exterior
border around the object.

```flex
fn sample_ball() {
    let field=cg_field(cg_v(-6000000,-6000000,-6000000),cg_v(6000000,6000000,6000000),8,8,8);
    let z=0;
    while z<=8 {
        let y=0;
        while y<=8 {
            let x=0;
            while x<=8 {
                let p=cg_field_point(field,x,y,z);
                let d=cg_distance(p,cg_v(0,0,0));
                cg_field_set(field,x,y,z,d-5000000);
                x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    return cad_isosurface(field,0);
}
```

## Editable surface modifiers

Use `subdivide` or `surface-stack` to apply the [surface operations](characters.md)
to a preceding body. Stacks store editable steps in v4 project history.

## Editable surface generators

Import `cad/author.flex` and pass the configuration to
`cad_project_add_solid_tool(project, config)`. The returned v4 feature
keeps its controls or pattern parameters. Use
`cad_project_set_generator(project, id, changes)` to change those values
on a copy. JSON `null` removes an optional field. The operation, feature
ID and type remain fixed. Unsuppress the feature and move the rollback
bar past it before editing. A failed edit leaves the input intact.

### Bicubic Bézier solid

Set `kind` to `bezier-patch`. Supply `controls` as four rows of four
XYZ control points in millimetres. Columns run along u and rows along v.
Use either a positive `thickness` measured vertically in local Z, or
a separate `bottom` control net with the same orientation. The generator
samples both surfaces, connects matching boundaries, checks the triangles
for intersections and orients the shell outward. The result is a
tessellated solid. `uSegments` and `vSegments` default to 16 each. A
grid of u by v cells produces 4 × (uv + u + v) triangles including the
side walls. The [patch test](tests/bezier-patch.flex) shows both styles.

### Perforated plate

The generator builds one continuous panel. Adjacent cells share borders
and only the exterior perimeter and aperture rims receive side walls.
This example has 30 slots because two of the 32 cells are left solid.

```json
{
  "kind": "perforated-plate",
  "size": [120, 80, 2],
  "columns": 8, "rows": 4,
  "diameter": 4, "slotLength": 14, "axis": "y",
  "pitchX": 12, "pitchY": 18,
  "segments": 16, "omit": [0, 31]
}
```

`size` gives width, depth and thickness in millimetres from the local
origin. Omit `slotLength` for circular holes. Slot length includes the
rounded ends. `axis` defaults to `x` and `segments` must be a positive
multiple of four. Default spacing divides each axis into equal cells.
An explicit pitch centers the array. For uneven spacing use `xCenters`
or `yCenters` in increasing millimetres from the minimum edge in place
of that axis's pitch. Omitted cell numbers start at zero with X changing
fastest. See [the 176-slot example](tests/perforated-plate.flex).

For imperative geometry, call `cad_bezier_patch(config)` or
`cad_perforated_plate(config)`. Use `cad_indexed_mesh(vertices, triangles)`
for a prevalidated, outward-wound shell, or `cad_repair` for triangle
soup. Calling `cad_begin_with_budget("large")` or
`cad_begin_with_budget("xl")` raises the
[evaluation limits](README.md#evaluation-budgets-and-assemblies) for
the current build. Numeric indexed input uses this same budget.

## Data-only input

Standalone `cg_mesh` nodes use the operation as `type`. A unary operation
uses `source`, and a binary operation uses `a` and `b`. References point to
earlier nodes. Generator types are `point-hull`, `repair-mesh`,
`bezier-patch`, `perforated-plate` and `implicit`.
The `implicit` type accepts `field` set to `sphere`, `gyroid`, `gyroid_clipped` or `grid`.
A grid uses
XYZ `min` and `max`, `nx`, `ny`, `nz`, a flat integer `values` array with
X varying fastest and an optional integer `level`. The standalone document
limit is 24,000 encoded bytes. Prefer the imperative API for large grids.

```json
{
  "units":"mm",
  "nodes":[
    {"id":"core","type":"box","size":[10,12,14]},
    {"id":"tool","type":"clearance","source":"core","margin":0.25},
    {"id":"result","type":"simplify","source":"tool","tolerance":0.001}
  ],
  "parts":[{"id":"cutter","name":"Cutter","node":"result"}]
}
```

For native projects use `cad_project_add_solid_tool(project,config)` from
`cad/author.flex`. The configuration uses `kind` instead of `type`. For
example, `{"kind":"twist","degrees":35,"tolerance":0.1}` targets the active
body. Use `targetId` and `toolId` for two body-generating feature IDs.
The tool is consumed unless `keepTool` is true. The authoring API returns a
modified copy on success and zero on failure.

The 0.0001 mm weld tolerance, local edge-collapse checks and midpoint chord
tests do not establish a global surface-distance bound. Check critical fits
and possible self-intersections independently. The default budget allows
10,000 triangles, 16,000 vertices, 2,000,000 work units and 1.5 seconds.
A grid has up to 64 cells per axis and may hit the geometry budget sooner.
For `cad_gyroid_clipped(20,20,150,10)`, the 20 mm box has ten equal
intervals along each axis and the band threshold is ±0.15. The equivalent
JSON field uses `"field":"gyroid_clipped"`, `"size":[20,20,20]`,
`"period":20`, `"band":0.15` and `"cells":10`. The lower-level
`cg_gyroid_clipped(size,period,band,cells)` takes an XYZ vector and period
in nanometres, and a band in millionths. The extents may differ. Use 4–64
intervals per axis with at least eight intervals per period on every axis.

The clipped sampler compensates for the average second-order interpolation
error on the six tetrahedra of a cell. It keeps both intersections when an
edge passes through the entire sheet. Box caps share the surface vertices.
A finite sampled field remains an approximation, especially near pinches.
A sheet can have disconnected pieces, even with exact box clipping.

The original `cad_gyroid` and JSON `gyroid` keep their half-cell padding.
Sampling can change connectivity. For the original 20 mm gyroid in the table,
10 and 12 cells produced one component, while 6 and 8 cells produced two.
Check the result again after changing dimensions or resolution.

Run [the regression program](tests/solid-tools.flex) from the SDK root.

```sh
FLEXSCRIPT_LIB="$PWD/libs" flexscript libs/cad/tests/solid-tools.flex -o /tmp/cad-solid-tools
/tmp/cad-solid-tools
```

The dense tests allow 30 seconds per batch because they also encode and
validate multiple meshes in the restricted VM. The refinement regression
allows 75,000 work units for a 2,048-triangle octahedron and another
35,000 for validating and exporting the STL.
A separate test expires the deadline and checks that a fresh build resets
it. For the whole program, increase the VM instruction allowance independently
of the CAD limits. Use `--jit` in place of `--interpret` to test the JIT.

```sh
FLEXSCRIPT_LIB="$PWD/libs" flexscript run --restricted --interpret \
  --fuel=500000000 --memory=256m --timeout-ms=120000 libs/cad/tests/solid-tools.flex
```
