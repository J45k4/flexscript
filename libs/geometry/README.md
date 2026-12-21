# Procedural geometry

[geometry.flex](geometry.flex) is a native Linux CPU library in ordinary
Flexscript. A field graph can combine analytic shapes, triangle meshes and
sparse voxel grids. Sample it directly, sculpt a baked grid, extract triangles
or split a solid into debris. The core needs neither a display nor a device.

## Run it

From the repository root, use a current Flexscript compiler.

```sh
tests/geometry/run.sh
tests/geometry/run.sh --examples
```

The runner uses `build/flexscript-rt` by default. Set `FLEX_COMPILER` to
choose another compiler. All outputs go into `build/geometry-test/`.

- [Sculpt a stone](examples/sculpt.flex) combines a capsule and sphere, adds
  two noise scales, bores a hole, carves and paints a region, and writes
  `stone.glb` plus a co-located OpenVDB fog grid in `stone.vdb`.
- [Shatter a torus](examples/shatter.flex) takes an asset mesh, builds a
  signed field, scatters interior sites and exports six separate
  `shard-*.glb` meshes with cut materials. It prints each piece's volume
  and centroid for use as mass and pivot inputs.

The examples use the optional [asset adapter](assets.flex). The following
standalone program needs only the core. Save it as
`build/geometry-test/minimal.flex` and compile with
`build/flexscript-rt build/geometry-test/minimal.flex -o build/geometry-test/minimal`.

```flex
import "../../libs/geometry/geometry.flex";

fn main() {
    let g=geo_graph_new(4);
    let stone=geo_sphere(g,0,0,0,65536,1);
    let drill=geo_cylinder(g,0,0,0,16000,98000,2);
    let field=geo_difference(g,stone,drill,2);
    let mesh=geo_tessellate(field,0,0,0,8192,5);
    geo_graph_free(g);
    let ok=mesh && geo_count(mesh)>0;
    // The pair geo_triangles(mesh), geo_count(mesh) is ready for the renderer.
    geo_mesh_free(mesh);
    return !ok;
}
```

## Coordinates, records and ownership

- The world is right-handed and Y-up. Positions, lengths, signed distances
  and uniform scale use signed Q16 words. One metre is 65536. Negative
  distances are inside. Zero is the surface.
- A vector is three consecutive signed i64 words. A triangle is **80 bytes**,
  ordered `ax ay az bx by bz cx cy cz material`. Material IDs are positive
  and 1-based. The first three vertices wind counter-clockwise from outside.
- Output buffers passed to queries are caller-owned. A sample is two words
  `distance material`. A normal is three Q16 words. A bounds output is six
  words `minX minY minZ maxX maxY maxZ`.
- Constructors return zero on invalid parameters, allocation failure or
  work limits. Successful empty meshes and grids are nonzero handles.
  Query functions writing through output pointers return 1 on success,
  0 on failure unless specified below. Use only live handles and adequately
  sized arrays. Free functions accept zero.
- Graphs own their nodes, copied source triangles, sampled grid snapshots and
  cell planes. `geo_graph_free(g)` releases all of them. Output grids and
  meshes are independent. Release them with `geo_grid_free(v)` and
  `geo_mesh_free(m)`. A result never takes ownership of an input.

## Build a field

Create `g=geo_graph_new(capacity)`. Every constructor returns a field handle
usable as an input to subsequent nodes of the same graph. Reuse an earlier
handle for instancing or branching. Nodes are immutable, so a failed append
leaves earlier fields valid. `geo_graph_count(g)` reports occupied slots.

| Call | Meaning |
| --- | --- |
| `geo_sphere(g,x,y,z,r,id)` | Centre and radius |
| `geo_box(g,x,y,z,hx,hy,hz,id)` | Centre and three half-extents |
| `geo_cylinder(g,x,y,z,r,h,id)` | Y-axis cylinder with flat ends and half-height h |
| `geo_capsule(g,ax,ay,az,bx,by,bz,r,id)` | Rounded segment, including coincident endpoints |
| `geo_torus(g,x,y,z,major,minor,id)` | Ring about Y with major radius greater than minor radius |
| `geo_plane(g,x,y,z,nx,ny,nz,id)` | Negative half-space behind the specified normal |
| `geo_mesh_field(g,triangles,count,solid)` | Indexed triangle copy, mode 1 for closed solids or 0 for unsigned distance |
| `geo_grid_field(g,v,backgroundId)` | Snapshot with trilinear distance and a fallback material for empty space |
| `geo_union(g,a,b)`, `geo_intersection(g,a,b)` | Minimum and maximum, left input wins a tie |
| `geo_difference(g,a,b,cut)` | Remove b from a. Use cut=0 to inherit b's ID |
| `geo_smooth_union(g,a,b,k)`, `geo_smooth_intersection(g,a,b,k)`, `geo_smooth_difference(g,a,b,k,cut)` | Polynomial blend of width k. IDs follow the winning input |
| `geo_offset(g,a,d)`, `geo_shell(g,a,h)` | Positive d grows a solid. A shell keeps the band from −h to +h |
| `geo_material(g,a,id)` | Override all labels |
| `geo_translate(g,a,x,y,z)`, `geo_scale(g,a,s)` | Translation and positive uniform scaling about the origin |
| `geo_rotate(g,a,x,y,z)` | X then Y then Z around the origin in millidegrees |
| `geo_mirror(g,a,axes)` | Reflect the positive side of each selected axis, using X=1, Y=2, Z=4 |
| `geo_noise(g,a,period,amplitude,seed)` | Subtract bounded, smooth value noise from the field |

Use `geo_sample(f,x,y,z,out)` for distance and material, or
`geo_distance(f,x,y,z)` for just distance. The latter returns
`geo_invalid()` on failure. `geo_normal(f,x,y,z,step,out)` estimates the
unit gradient with central differences. It fails where the gradient vanishes.

Mesh queries use a balanced bounding volume hierarchy for nearest features
and a half-open +X ray test for parity. The latter handles shared edges
without counting both adjacent triangles. Input winding can vary. Supply
a closed, non-self-intersecting shell for a signed solid. Nested closed shells
alternate solid and empty. For open sheets use unsigned mode and optionally
`geo_shell` to add thickness. Zero-area triangles are skipped. A mesh with
no usable triangle is rejected. Equal-distance labels use the earliest
source triangle.

CSG, noise, interpolation and brushes preserve a useful zero level. Distances
away from the surface can cease to be metric. Use `geo_grid_redistance`
when a subsequent operation needs distances to the edited surface.

## Sparse volumes and sculpting

`geo_grid_new(step,band)` creates an empty, origin-aligned lattice. Integer
indices `i,j,k` correspond to world coordinates `i*step,j*step,k*step`.
Hashed 4×4×4 bricks store a constant pair or 64 individual pairs. The
implicit exterior is `(+band,0)`. Distances clamp to ±band and an exterior
sample at +band drops its label. A band of at least two sample spacings
usually gives a useful margin for interpolation and edits.

- `geo_voxelize(f,step,band,minX,minY,minZ,maxX,maxY,maxZ)` samples lattice
  points inside inclusive **world** bounds. A hierarchy rejects boxes beyond
  the exterior band. `geo_voxelize_stats` takes one more argument for three
  output words holding visited regions, skipped regions and lattice probes.
  Outside the window the volume returns the background, so leave a margin.
- `geo_mesh_voxels(triangles,count,solid,step,band)` automatically expands
  mesh bounds by band and releases its temporary index.
- `geo_grid_set(v,i,j,k,d,id)` mutates one lattice sample.
  `geo_grid_get(v,i,j,k,out)` reads one. `geo_grid_sample(v,x,y,z,out)`
  interpolates in world space and takes the nearest contributing labelled
  corner for material. `geo_grid_clone(v)` copies and recompresses bricks.
- `geo_grid_step`, `geo_grid_band`, `geo_grid_bricks` and `geo_grid_dense`
  query spacing, band, allocated brick count and individually sampled brick
  count. Direct edits may leave empty bricks allocated until cloning.
- `geo_grid_union(a,b)`, `geo_grid_intersection(a,b)` and
  `geo_grid_difference(a,b,cut)` return fresh grids. Both inputs must
  have matching step and band. Combine different lattices through field
  snapshots and bake at a common resolution.
- `geo_grid_begin(v,cursor)` initializes two caller-owned words.
  `geo_grid_next(cursor,out)` returns 1 for each labelled sample in five
  words `i j k distance material` and 0 at the end. Keep the grid unchanged
  during iteration. Order is unspecified.
- `geo_grid_fog(v,width,out,capacity)` emits four words per active sample
  `i j k densityQ16` for `asset_vdb_write`. Pass out=0 to count first.
  Capacity counts records. The result is a count or −1 on error. Width
  zero selects the negative interior. Otherwise density ramps from 1 to 0
  between −width and +width, where width is at most band.

Brush calls return **new grids**, so retaining a previous result supports
undo. The centre and radius are world Q16. The untouched bricks are copied.

| Call | Effect |
| --- | --- |
| `geo_brush_add(v,x,y,z,r,blend,id)` | Deposit a sphere with optional smooth union |
| `geo_brush_cut(v,x,y,z,r,blend,id)` | Carve a sphere and label the exposed area |
| `geo_brush_paint(v,x,y,z,r,id)` | Change active labels without moving the surface |
| `geo_brush_smooth(v,x,y,z,r,strength)` | One simultaneous six-neighbour average with radial falloff and Q16 strength 0–65536 |
| `geo_brush_inflate(v,x,y,z,r,amount)` | Offset existing active samples with linear falloff. A negative amount deflates |

Blend and absolute inflation are limited by band. `geo_grid_redistance(v)`
extracts the surface and remeasures signed distances on the same lattice.
It carries nearest-face IDs and requires a closed extraction. Sub-voxel
details lost during the original bake cannot be recovered.

## Surface extraction and adaptive tessellation

`geo_tessellate(f,x,y,z,step,depth)` samples a cube centred at the given
world point. The side is `step * 2^depth`. A conservative gradient bound
and rounding margin let the octree skip empty and solid regions. Crossing
leaves all have spacing step, avoiding transition cracks.
`geo_tessellate_stats` accepts a final three-word output for visited cells,
skipped regions and tested finest cells. Leave the entire surface inside
the cube for closed output. The extractor does not cap a cropped shape.

`geo_grid_surface(v)` directly walks the sparse volume. The first negative
corner owns each crossing cell, including cells spanning missing bricks.
Both paths split each cube into six tetrahedra and interpolate crossings
in a consistent direction. An exact zero counts as outside. The closest
labelled tetrahedron sample supplies the face ID.

`geo_refine(f,triangles,count,maxEdge,tolerance,passes)` adds detail to an
existing mesh. An edge splits if it exceeds maxEdge or its midpoint's
absolute field value exceeds tolerance. Shared edges use identical tests
and projected midpoints, including across material seams. Triangles with
one or two split edges get transition triangles. Vertices of the input
are retained. Supply a mesh near the requested level set for projection.
The function fails on singular projections or collapsed output faces.
Pass f=0 for piecewise-linear refinement by length alone. Pass maxEdge=0
for field error alone. Passes (1–12) bound work, so the final tolerances
are targets.

Use `geo_mesh_new(initialCapacity)` and `geo_mesh_append(m,a,b,c,id)` to
build a buffer from pointers to three vectors. `geo_count(m)` counts faces.
`geo_triangles(m)` and `geo_triangle(m,index)` borrow the buffer until its
next growth or release. Indices start at zero. `geo_mesh_bounds(m,out)`
queries its extents. `geo_collapsed(m)` counts degenerate faces skipped
during extraction, including exact grid-vertex crossings.

## Voronoi shattering

Sites are consecutive XYZ triples in Q16. Use a hand-authored list or call
`geo_scatter(f,sites,n,seed,spacing,clearance,minX,minY,minZ,maxX,maxY,maxZ)`.
Deterministic rejection sampling makes up to 256n attempts. The return
value is the number written, possibly fewer than n, or −1 for invalid input.

`geo_voronoi(g,f,sites,n,index,inset,material)` intersects a field with one
nearest-site region using its bisector half-spaces. Inset is per piece, so
adjacent pieces have a nominal gap of twice inset. The material applies to
cut faces. Sites must be distinct and indices begin at zero.

`geo_shatter(f,sites,n,inset,material,x,y,z,step,depth)` extracts every
piece with the same window and lattice, without consuming graph capacity.
`geo_fragment_count(pieces)` gives the site count. `geo_fragment_site`
and `geo_fragment` take the collection and an index and return borrowed
pointers. An unsampled piece has an empty mesh. `geo_fragment_take`
transfers mesh ownership and clears its slot. `geo_fragments_free`
releases the collection and every remaining mesh.

`geo_mass(m,out)` writes four words for a closed oriented mesh, signed
volume in Q16 cubic metres and uniform-density centroid XYZ in Q16 metres.
It returns 0 for empty or zero-volume meshes. A small nonzero volume can
round to zero in Q16.

This method can cut through cavities because each fragment is an implicit
solid. Separate surface extractions approximate the shared boundaries.
Expect small gaps and volume error near ridges even with zero inset.
Reduce step to improve resolution. For direct polygon clipping of suitable
asset meshes see [the asset clipper](../assets/clip.flex).

## Integration and limits

Import [assets.flex](assets.flex) for `geo_asset_field(g,a,solid)` and
`geo_asset(m,materials)`. The latter builds a new asset with the requested
material table size, default materials, flat normals and no UVs.
`geo_asset_grouped(m,materials)` additionally puts all triangles of each
material in one stable run to reduce draw calls on export. Remeshing
preserves IDs but cannot recover original corner attributes. Use asset UV
and normal generation before textured export.

The existing renderer accepts `geo_triangles(m),geo_count(m)` in its
[CPU tree builder](../render/rdna_mesh/builder.flex). Its own per-tree
limits are 65535 faces, IDs 1–65535 and coordinates in [−4096,4096) metres.
The geometry library accepts coordinates through +4096 inclusive. Split
larger outputs for that renderer.

- Geometry uses signed integer arithmetic, with extra precision for
  orientation and binary64 accumulation for mass. Coordinates and positive
  sizes are bounded by 4096 metres. Nested inverse transforms are bounded by
  ±8192 metres per axis. The maximum uniform scale factor is 256.
- Graphs accept up to 65536 nodes, depth 128 and 4096 expanded node visits
  per root evaluation. Mesh fields accept up to 1572864 input faces.
  Growable meshes and a full fracture result allow 4194304 output faces.
  Site lists allow up to 1024 entries. Shattering evaluates each cell
  separately and tests its other sites, so large lists are expensive.
- A sparse grid arena has a 512 MiB limit. A bake can visit 8388608 regions
  and probe about 33554432 lattice points. A brush covers at most 65 bricks
  per axis and 262144 bricks in total. Surface octrees allow depth 1–24
  and 16777216 visited cells. Direct grid extraction visits at most
  33554432 negative samples.
- Surface quality is limited by the lattice, Q16 rounding and the supplied
  topology. Small features, tangencies and self-intersections can produce
  missing features or nonmanifold output. Check closedness before treating
  a result as a physical solid. See the [numerical and topology tests](../../tests/geometry/).
