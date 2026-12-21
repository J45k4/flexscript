# Stackless triangle queries for gfx1201

Import `builder.flex` on the host. Pass `mesh_build(triangles,count)` a
contiguous array of 80-byte records. Each record holds ten little-endian
64-bit words, in order Ax Ay Az Bx By Bz Cx Cy Cz material. Coordinates
are signed Q16. Material must be 1 through 65535. Counts from 0 through
65535 are valid. An empty tree accepts a null array. Invalid input or an
allocation failure returns zero. Check the result before uploading.

Upload exactly `mesh_bytes(tree)` bytes starting at the returned address.
The tree owns a copy of the triangles and contains no absolute pointers.
The host allocation also includes 16 bytes per triangle of temporary sort
space beyond the upload range. The median builder sorts by centroid on
the longest box axis, taking O(n log² n) time and O(log n) call depth.

Import `query.flex` in a kernel and pass the uploaded device address to
`mesh_hit(tree,ox,oy,oz,dx,dy,dz)`. See `kernel.flex` for one ray per lane
and `test.flex` for the corresponding HSA dispatch.

* Origins and vertices must lie in [-4096, 4096) on each axis, in world
  units. Raw words range from -268435456 through 268435455. The builder
  validates vertices. The caller must enforce the origin range.
* Use a unit direction rounded to signed Q16 (one is 65536). The ray is
  O + t D. Traversal uses the supplied vector without renormalizing it.
* A miss returns zero. For a hit, `hit & 4294967295` is the distance
  rounded down in Q16, `(hit >> 32) & 65535` is the material, and
  `(hit >> 48) & 65535` is the zero-based original triangle index.
  Test for nonzero because a valid hit can be a negative signed word.
* Both windings and shared edges are accepted. Degenerate triangles,
  coplanar rays and distances below one Q16 tick are ignored. Equal
  quantized distances select the lowest original index.

## Layout and arithmetic

An eight-byte total byte count precedes 2n−1 preorder nodes for n>0.
Each node uses 80 bytes. A leaf has the packed index and material in
its first word and nine coordinates following it. A branch starts with
zero, then XYZ minima, XYZ maxima, a byte offset from this node to the
first node beyond its subtree, and two unused words. On a box hit the
next node is the left child. On a miss traversal adds the skip offset.
The box test uses separating axes against a segment ending one tick
beyond the best distance so equal-distance candidates remain visible.

The edge tests use signed scalar triple products with no epsilon.
Differences have magnitude below 2^29, so cross components fit below
2^59. Splitting each component at bit 32 keeps the low-limb dot sum
below 3 × 2^61 in magnitude. The high limb includes its signed carry.
Plane division uses the two limbs for 32 quotient bits. A unit ray
crosses at most the scene diagonal (under 14190 units), comfortably
inside the unsigned Q16 range. This approach trades integer operations
for exact boundary decisions even at grazing incidence.

## Verification

Run `libs/render/rdna_mesh/test.sh` from the repository root with HSA,
a gfx1201 GPU, Python 3 and `build/flexscript-rt`. Set `FLEXSCRIPT`
to override the compiler. The script builds a direct `--target rdna-gfx1201`
code object and compares every packed result with an independent Python
integer brute-force Möller–Trumbore reference. Cases include empty and
maximum-size scenes, overlapping faces, backfaces, misses, degenerate
geometry, a determinant of one and seeded oblique triangles at two scales.
The standalone example compiled with 116 VGPRs, 48 SGPRs and zero private
segment bytes. Register counts depend on the caller and compiler.

## Hardware traversal

Use the same validated tree and upload `mesh_leaves(triangles,count)` from
[leaves.flex](leaves.flex) as a second array of 64-byte records. The GPU
base must be 64-byte aligned and fit in the low 48 bits. Keep both buffers
immutable during dispatch. [hardware.flex](hardware.flex) provides
`mesh_hw_hit(tree,leaves,ox,oy,oz,dx,dy,dz)`. Origins, directions, hit
packing and original primitive order match the integer version. The branch
tests still run on compute units. The leaf test executes the RDNA4
`image_bvh64_intersect_ray` instruction.

The accelerator takes float32 vertices and uses approximate division.
An isolated triangle can exclude a vertex on its boundary. Use `mesh_hit`
for exact closed-edge coverage, very thin faces or exact ties. The test
suite exercises both implementations. The hardware suite checks material
and primitive IDs exactly on interior and exterior rays, and allows Q16
distance error of four ticks plus terms proportional to coordinate magnitude
and distance. The determinant-one and isolated apex cases belong to the
integer suite.
