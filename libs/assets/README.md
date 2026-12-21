# Flexscript assets

Load a mesh or a sampled glTF pose into CPU memory, edit the triangles and write a game asset or a film interchange file. These modules target native Linux x86-64. They use the existing Flexscript runtime and its integer and floating-point helpers. Import, geometry and export run without a renderer, GPU device, format SDK or subprocess.

| Module | Public entry points |
| --- | --- |
| [import.flex](import.flex) | Read OBJ, glTF, GLB and native Alembic caches, inspect meshes, materials, textures and nodes |
| [vdb-read.flex](vdb-read.flex) | Read named scalar fields from native OpenVDB caches into sparse or dense memory |
| [paint.flex](paint.flex) | Bind images from the optional image codecs to generated or imported materials |
| [geometry.flex](geometry.flex) | Construct, refine, deform, measure, simplify and cut meshes |
| [export.flex](export.flex) | Write GLB, OBJ with MTL, USDA, MaterialX, Alembic, OpenVDB and Radiance HDR, read and sample HDR |
| [core.flex](core.flex) | Minimal mesh storage, construction and accessors, also included by the modules above |

## Run from the repository root

```sh
mkdir -p build/asset-test
build/flexscript-rt tests/assets/inspect.flex -o build/asset-test/inspect
build/asset-test/inspect tests/assets/fixtures/panel.gltf tests/assets/fixtures/concave.obj

build/flexscript-rt tests/assets/cook.flex -o build/asset-test/cook
build/asset-test/cook
build/asset-test/inspect build/asset-test/hill.glb build/asset-test/hill-lod.glb

tests/assets/run.sh
```

[inspect.flex](../../tests/assets/inspect.flex) accepts one or more paths and prints triangle counts, material counts and Q16 bounds. With no arguments it opens the bundled panel. [cook.flex](../../tests/assets/cook.flex) displaces a subdivided grid, builds a reduced mesh, checks both GLBs by reading them back and bakes a two-second skinned morph clip to 49 Alembic samples at 24 fps.

[run.sh](../../tests/assets/run.sh) compiles and runs the seven suites and both examples. It creates its fixtures and outputs under `build/asset-test/`. The checked-in fixtures are self-contained and include a relative MTL file. No network downloads are needed. Set `FLEX_COMPILER` to override the compiler path.

## Read and own a mesh

This example uses imports relative to a source file in the repository root.

```flex
import "libs/assets/import.flex";

fn main() {
    let a=asset_read("tests/assets/fixtures/panel.gltf");
    if !a {return 1;}
    let i=0;
    while i<asset_count(a) {
        let t=asset_triangles(a)+80*i;
        let material=asset_material(a,load64(t+72));
        let uv=asset_uv(a,i,0);
        let normal=asset_normal(a,i,0);
        // Consume or copy the borrowed data here.
        i=i+1;
    }
    asset_free(a);return 0;
}
```

- `asset_read(path)` selects the default glTF scene, falling back to scene 0. Without a scene table it visits all roots. A standalone mesh table with no graph receives identity nodes. An import must produce at least one triangle.
- `asset_read_scene(path,scene)` accepts a zero-based scene, or `-1` for default selection. OBJ accepts only `-1`.
- `asset_read_pose(path,scene,animation,seconds)` bakes a zero-based glTF animation at a signed Q16 time in seconds. Use `32768` for half a second. Each track clamps at its endpoints. Animation `-1` uses the file's static transforms and weights. Each call parses the asset again, so this API is intended for offline sampling.
- `asset_read_ex(path,scene,error)` and `asset_read_pose_ex(path,scene,animation,seconds,error)` take an optional pointer to one writable word. It receives zero on success or a static diagnostic string pointer on failure. Paths and returned strings use NUL-terminated UTF-8.
- Reads, constructors and mesh-producing operations return an owned asset pointer or zero on failure. `asset_free(a)` releases one owned result and returns zero. `asset_free(0)` is safe. Free every successful result once, including empty meshes from solid cuts.
- `asset_clone(a)` copies the mutable arrays and material records. Derived meshes can outlive their sources. Immutable strings, image bindings and source nodes may share a reference-counted pool. Independent reads are reentrant. Synchronize concurrent mutation, derivation and release of related assets.
- Accessors return borrowed host pointers. Keep the owning asset alive, and leave internal pointers, bindings, strings and node records untouched. All `out` parameters below refer to caller-owned writable storage. In-place operations and writers return `1` on success and `0` on failure.

## Renderer layout

All numeric array elements are signed 64-bit words. One world unit or one normal/UV unit is `65536` in Q16. One material unit is `4096` in Q12. Mesh positions are world-space, right-handed, Y up. glTF uses meters. OBJ units and axes pass through unchanged. Geometry uses counterclockwise front faces. Reflections exchange the second and third corners along with their attributes.

| Accessor | Layout |
| --- | --- |
| `asset_count(a)`, `asset_capacity(a)` | Live triangles and allocated triangle slots |
| `asset_triangles(a)`, `asset_triangle(a,i)` | Base pointer and one record. Each 80-byte record is `ax ay az bx by bz cx cy cz materialId`. Coordinates use Q16. The final word is a positive, 1-based integer |
| `asset_uvs(a)`, `asset_uv(a,i,corner)` | UV0 base and one pair. Six Q16 words per triangle ordered `au av bu bv cu cv` |
| `asset_uvs_set(a,set)`, `asset_uv_set(a,i,corner,set)` | UV array and checked pair for set 0 or 1. The checked pair returns zero for an absent set. The optional second array uses the same layout |
| `asset_normals(a)`, `asset_normal(a,i,corner)` | Nine Q16 words per triangle, one XYZ vector per corner |
| `asset_attributes(a,i)` | Bit mask. `1` means UV0, `2` means explicit or smoothed normals, `4` means UV1. A cleared normal bit uses computed face normals. Degenerate faces can have zero normals |
| `asset_source_node(a,i)` | Zero-based node index or `-1` for an untagged face, including OBJ, generated primitives and new cut caps |
| `asset_bounds(a,out)` | Six Q16 words in order `minX minY minZ maxX maxY maxZ`. Returns zero for empty input |

Triangles, corners and nodes use zero-based indices. Invalid pointer lookups return zero. `asset_node_count(a)` includes unselected nodes. `asset_node_parent(a,id)` and `asset_node_mesh(a,id)` return `-1` for absent or invalid indices. `asset_node_name(a,id)` returns the source name or an empty string for an unnamed node. `asset_node_world(a,id)` returns a 16-word column-major affine Q16 matrix for a selected node, with translation at words 12–14. An unselected node has no world matrix. These matrices record the imported pose. Later geometry edits leave this provenance intact.

### Materials and textures

`asset_material_count(a)` includes declared materials and any required default. `asset_material(a,id)` addresses a 160-byte record for IDs `1..asset_material_count(a)`. glTF index 0 maps to ID 1. A primitive lacking a material gets an extra default record if needed. `asset_material_name(a,id)` returns the name.

| Byte offsets | Meaning |
| --- | --- |
| 0, 8, 16 | Linear base red, green and blue in Q12 |
| 24, 32, 40 | Q12 metallic, roughness and peak emission |
| 48 | Base opacity in Q12 |
| 56, 64, 72 | Linear Q12 emissive RGB after emissive strength |
| 80, 88, 96 | Alpha mode (0 opaque, 1 mask, 2 blend), Q12 cutoff, double-sided flag |
| 104 | Name pointer |
| 112, 120, 128, 136, 144 | Texture bindings for base color, metallic-roughness, normal, occlusion and emissive |
| 152 | Unlit flag |

`asset_material_texture(a,id,slot)` returns a binding or zero. Slots 0–4 are ordered as in the table. Slot 5 is the linear red channel of the transmission texture. `asset_texture_bytes(t)` and `asset_texture_size(t)` expose the encoded PNG, JPEG or WebP. `asset_texture_mime(t)` returns the detected media type. `asset_texture_uri(t)` returns a relative name or an empty string for embedded data. Import checks signatures and declared types. Full pixel validation and decoding belong to the consumer, for example `image_decode` from [the image codecs](../image/codecs.flex).

Use `asset_set_glass(a,id,transmission,ior)` to change the optical factors.
The Q12 ranges are 0–4096 for transmission and 4096–16384 for refractive
index. Read them back with `asset_transmission` and `asset_ior`. The
defaults are zero and 6144 (1.5). These are independent of base opacity.
The [water clock](../../examples/tide/README.md) exports water at 5460
(approximately 1.333).

For a procedural texture, import [paint.flex](paint.flex) and call
`asset_bind_image(a,id,slot,image,uvSet)` with an image from
[image_create](../image/core.flex). It returns a fresh sampler or zero.
Colors use sRGB bytes in slots 0 and 4. Other maps use linear data bytes.
The new binding owns an encoded copy of the pixels. Release the input
image after the call. Use `asset_copy_material(out,dstId,source,srcId)`
from [edit.flex](edit.flex) to copy the name, factors and all maps between
two assets. Assets keep allocated image data until their resource pool
is released.

Binding offsets 8, 16, 24 and 32 hold glTF wrap S, wrap T, magnification and minification enums. Offset 40 holds Q12 normal scale or occlusion strength. Offsets 48, 56, 64, 72 and 80 hold Q16 offset U/V, scale U/V and rotation in radians. `asset_texture_set(t)` returns 0 or 1, or `-1` for a missing binding.

`asset_texture_uv(t,u,v,out)` transforms a raw Q16 pair with scale, rotation and offset. `asset_texture_corner_uv(a,i,corner,slot,out)` selects the material's coordinate set and applies the same transform. Both write two unwrapped Q16 words. Apply sampler wrapping separately. Raw UVs preserve the file's convention. OBJ map bindings flip V for top-origin image sampling.

## Import coverage

### glTF 2.0 and GLB

- The reader accepts UTF-8 JSON, GLB version 2, relative external buffers, embedded BIN chunks and padded base64 data URIs. It validates container lengths, alignment, buffer ranges, accessor extents, strides, sparse indices and component types. Sparse accessors may overlay a strided base or a zero-filled base.
- Primitives can be indexed with unsigned 8-, 16- or 32-bit indices or unindexed. Triangles, strips and fans expand into triangle records. Lines and points are skipped. Supported inputs include floating-point positions and normals, normalized integer UVs and `KHR_mesh_quantization`. The first two UV sets are retained.
- Scene traversal composes column-major matrix or TRS nodes, visits each selected instance separately and checks the graph for cycles, duplicate parents and invalid roots. Positions are quantized after world-space composition. Normals use an inverse transpose followed by normalization. Missing normals and singular transforms use face normals.
- Node morph weights override mesh defaults. Position and normal deltas apply before linear-blend skinning. Up to four consecutive `JOINTS_n` and `WEIGHTS_n` pairs supply sixteen influences per vertex. Weights are renormalized. Joint world transforms multiply inverse bind matrices, which default to identity.
- Animation channels support translation, rotation, scale and morph weights. STEP holds the previous key. LINEAR interpolates vectors and weights and uses shortest-arc quaternion SLERP. CUBICSPLINE uses time-scaled Hermite tangents and renormalizes rotations. The result is a static sampled mesh. There is no live player, animation mixing or skeleton export.
- The supported subset of `KHR_animation_pointer` addresses node TRS and weights, plus declared material properties. It can sample whole base color and emissive vectors, metallic and roughness factors, alpha cutoff, emissive strength, transmission, refractive index, normal scale, occlusion strength and texture transform offset, scale and rotation. Material targets require float output accessors and an explicit destination field. Unknown destinations and individual vector components fail when the clip is sampled.
- Metallic-roughness materials retain base RGBA, emissive RGB, alpha mode and cutoff, double-sided state, six texture bindings and sampler parameters. Supported extensions also include `KHR_materials_transmission`, `KHR_materials_ior` for indices from 1 to 4, `KHR_materials_emissive_strength`, `KHR_materials_unlit`, `KHR_texture_transform` and `EXT_texture_webp`.
- Unsupported required extensions fail the read. Draco, meshopt, Basis/KTX2, cameras, lights, artist-authored tangent frames, vertex colors and custom attributes have no decoder or preserved output stream. Extra optional properties can be ignored. Images and materials are read even when the selected scene does not reference them. The reader performs structural and range checks for the data it consumes. Use a schema validator to audit an entire document.

### Wavefront OBJ and MTL

The reader accepts positive and negative indices for `v`, `v/vt`, `v//vn` and `v/vt/vn`. A face uses one consistent form and must refer to vertices already declared. It handles comments, CRLF, backslash continuations, homogeneous vertices, concave simple polygons and smoothing groups. Ear clipping projects a polygon onto its dominant plane and rejects self-intersecting or collapsed outlines. Explicit normals take priority. Material names can include spaces, and a `usemtl` without a declaration gets a neutral named record.

MTL fields include `Kd`, `Ke`, `Pm`, `Pr`, `Ns`, `d` and `Tr`. Shininess maps to roughness with `sqrt(2/(Ns+2))`. Plain `map_Kd`, `map_Ke` and `norm` paths are relative to the MTL file. Texture map options, quoted library names with whitespace, vertex colors, free-form surfaces, lines, object names and group names are outside the supported subset.

### Input and memory limits

Paths are limited to 4,095 bytes. Inputs must be nonempty regular files. Dependencies resolve from the supplied file's directory. The reader rejects absolute paths, parent traversal, symbolic links within the dependency path, schemes, backslashes, embedded control characters, URI queries and fragments. glTF percent escapes are decoded before component checks. The supplied top-level path is caller-selected. There is no network retrieval.

| Resource | Upper bound |
| --- | --- |
| Source or dependency | 128 MiB each, encoded image payload 64 MiB |
| Allocation | 512 MiB per temporary or retained arena. Separate mesh arrays use 216 bytes per triangle slot plus 48 bytes when UV1 is allocated, and 160 bytes per material |
| Mesh | 2,097,152 triangles, 65,536 materials including any default |
| Position, UV and stored matrix words | Absolute Q16 integer up to 137,438,953,471, just below 2,097,152 scene units |
| JSON | Depth 64 from root depth 0, 1,048,576 values, 256 unique members per object, 256 bytes per number |
| glTF tables | 4,096 buffers, 262,144 views and accessors each, 6,291,456 elements per accessor, 65,536 nodes and meshes each, 16,384 images and skins each |
| Hierarchy and deformation | 128 nodes per chain, 128 morph targets per primitive, 33,554,432 instanced triangle-target pairs, 67,108,864 animation time and output components checked per sample |
| OBJ and cuts | 1,024 corners per face or cap loop, bounded intersection and ear tests |

Operations can fail earlier if a temporary arena, work budget, index range or host allocation is exhausted. For example, subdivision increases triangle count by a factor of four per level. File data is bounded on read. As with other native pointer APIs, callers must supply correctly sized buffers and valid asset handles.

## Construct and edit geometry

Import [geometry.flex](geometry.flex) alongside [import.flex](import.flex) for processing files, or on its own for generated meshes. Distances, axes expressed as vectors, heights, normals and UVs use Q16. Counts, indices and axis selectors are integers.

`asset_create(capacity,materials)` allocates a fixed-capacity empty mesh with one or more white, opaque, nonmetallic materials of roughness 1. `asset_append(a,corners,id,attributes)` copies three consecutive eight-word corners. Each corner is `x y z u v nx ny nz`, all Q16. Initialize unused fields to zero. Set flag 1 for UV0 and flag 2 for supplied unit normals. The call returns zero for invalid input or full capacity. `asset_set_uv1(a,i,uvs)` copies six more Q16 words for a triangle with UV0.

### Generators

[asset_lathe(profile,rows,segments,materials,crease)](lathe.flex)
revolves a section about Y. Each row is three 64-bit words containing Q16
radius, Q16 height and the material ID of the segment to the next row.
Use ascending height along the outside for outward normals. Repeat the
first row at the end for a hollow ring. Begin and end on the axis for a
capped solid. The final material ID is ignored. The crease parameter is
a Q16 cosine. See [the chapter ring](../../examples/tide/clock.flex).

Each standard single-material generator returns an owned mesh with UVs, normals and material ID 1. Boxes, grids, spheres and round solids are centered about the origin. Cylinders, cones and tori use the Y axis. Choose radii and tessellation coarse enough to keep distinct positions on the Q16 lattice.

| Function | Parameters and result |
| --- | --- |
| `asset_box(width,height,depth)` | Full dimensions, twelve triangles, separate face normals |
| `asset_grid(nx,nz,width,depth)` | XZ plane with `nx × nz` cells and upward normals |
| `asset_heightfield(samples,nx,nz,width,depth)` | Row-major `(nx+1) × (nz+1)` Q16 heights, X fastest. Zero pointer gives a plane. Normals follow the height gradient |
| `asset_sphere(radius,segments,rings)` | UV sphere with `2 × segments × (rings-1)` triangles and a split longitude seam |
| `asset_torus(major,minor,segments,rings)` | Ring radius must exceed tube radius |
| `asset_frustum(bottom,top,height,segments)` | Bottom and top radii, capped at each nonzero end. One radius may be zero |
| `asset_cylinder(radius,height,segments)`, `asset_cone(radius,height,segments)` | Equal radii or a pointed top |

### Operations returning new meshes

| Function | Behavior |
| --- | --- |
| `asset_transform(a,matrix)` | Apply a 16-word column-major affine Q16 transform. Translation is at byte offsets 96, 104 and 112. Reflections also reorder attributes |
| `asset_translate(a,x,y,z)` | Translate world positions |
| `asset_join(a,b)` | Concatenate geometry and materials, remap IDs and node indices, and copy resources. Mesh indices retain their source-local meaning |
| `asset_displace(a,samples,w,h,scale,bias)` | Bilinear sampling from a signed Q16 grid, X fastest. Clamp UV0 to the unit square. Move each corner along its normal by `bias + scale × sample`, then rebuild flat normals. UV and normal seams can separate |
| `asset_subdivide(a,levels)` | Midpoint refinement, 0–10 levels. Interpolate both UV sets per face |
| `asset_loop_subdivide(a,levels)` | Loop vertex and edge rules with boundary handling and regenerated smooth normals. Requires consistently oriented adjacency. Coincident positions weld within a source node |
| `asset_lod(a,cell)` | Cluster positions on a Q16 cell grid, average them, and remove collapsed, duplicate and inverted faces. Keep per-corner attributes from the surviving faces |
| `asset_lod_target(a,limit)` | Search up to 20 cell sizes for a nonempty result at or below a triangle budget. Return zero if no qualifying candidate is found. Topology can change. Rebuild normals if needed |
| `asset_clip(a,nx,ny,nz,d)` | Keep `dot(n,position) <= d`, with each normal component in [-1,1]. Interpolate both UV sets and normals at intersections |
| `asset_clip_solid(a,nx,ny,nz,d,capMaterial)` | Require a closed oriented input. Seal the cut with outward normals, planar UV0 and an existing material ID |
| `asset_voronoi_cell(a,sites,count,index,capMaterial)` | Intersect a solid with the nearer half-space for each other site. Pass 1–128 distinct Q16 XYZ triples. Call once per zero-based index to fracture the object |

Clipping can return a valid empty mesh. A zero pointer signals failure. Solid cuts support separate simple boundary loops. Branches, holes requiring a multiply connected cap and unresolved sub-grid slivers can fail. The algorithm checks the resulting edge closure. Use a cap material that needs only UV0. These operations cover plane and Voronoi cuts, with no arbitrary mesh-against-mesh Boolean solver.

### In-place shading and read-only measurements

- `asset_flat_normals(a)` replaces the shading vectors with normalized face normals. `asset_smooth_normals(a,crease)` uses area-weighted normals at coincident positions within a source node. The Q16 crease is a cosine threshold. Use `-65536` for full smoothing or `32768` for a 60-degree crease.
- `asset_planar_uv(a,axisU,axisV)` projects against the bounds on two different axes, 0 for X, 1 for Y, 2 for Z. `asset_box_uv(a)` selects the dominant plane. `asset_spherical_uv(a,cx,cy,cz)` unwraps longitude near the seam. These functions replace UV0 and preserve UV1.
- `asset_tangent(a,i,corner,out)` and `asset_tangent_set(a,i,corner,set,out)` write four Q16 words, orthogonalized XYZ and handedness ±65536. The former uses UV0. Collapsed derivatives or missing UVs return zero. Tangents are local triangle derivatives without cross-face MikkTSpace averaging.
- `asset_topology(a,out)` writes seven counts in order. They are unique positions, edges, boundary edges, inconsistently oriented two-face edges, edges with more than two faces, degenerate triangles and vertex-connected components. This scan welds equal positions across the whole mesh.
- `asset_is_closed(a)` requires nonempty geometry and zero counts for the four edge and degeneracy defects. The test does not detect global self-intersections or prove a manifold vertex neighborhood. `asset_area_q16(a)` returns surface area. `asset_volume_q16(a)` returns signed volume for an oriented closed mesh. Both use Q16 and return zero on empty input.

## Interchange

All writers use caller-selected output paths. Create parent directories first. Each file is staged as an exclusive sibling and renamed on successful completion. A failed write removes the staging file. The OBJ and MTL pair uses two separate renames, so an error on the second rename can leave an updated MTL. The generic writer limit is 1 GiB per file. GLB and OBJ have smaller limits of 128 MiB.

| Function | Output and limits |
| --- | --- |
| `asset_write_glb(a,path)` | Single world-space glTF 2.0 mesh, interleaved float32 positions, normals, up to two UV sets, PBR materials, samplers, transforms and embedded encoded images. Primitive runs preserve triangle order with at most 8,192 adjacent material/UV runs. Normal maps get per-corner tangents from their UV set, with a perpendicular fallback at collapsed UVs. Zero normals fail the write. Float32 rounding may change large Q16 coordinates |
| `asset_write_obj(a,path)` | Expanded triangle corners with UV0, normals and factor-only materials in `<path>.mtl`. Generated names use `material_1` and so on. The output basename must avoid whitespace, control characters, `#`, backslashes and colons |
| `asset_write_usda(a,path)` | Text OpenUSD stage in meters, Y up. One Mesh, face-varying normals, `st` and optional `st1`, material-binding subsets and UsdPreviewSurface factors |
| `asset_write_materialx(a,path)` | MaterialX 1.39 document with one `standard_surface` and `surfacematerial` per material, including metalness, roughness, emission and opacity. Materials share the generated `Material_1` naming used by the USD and Alembic writers |
| `asset_write_alembic(a,path)` | Static Ogawa PolyMesh with expanded world-space vertices, face-varying UV0 when present, normals, bounds and a FaceSet per used material |
| `asset_write_alembic_frames(frames,count,fps,path)` | Uniform time sampling beginning at zero. Pass an array of 1–65,535 live asset pointers and an integer rate of 1–1,000 fps. Frames must share triangle order, triangle count, material IDs and UV0 presence per triangle. The caller guarantees corresponding corners across frames |
| `asset_write_motion_usda(reader,palette,path)` | Write one [time-sampled mesh](mesh-usda.flex) from a native Alembic reader and the material table of an asset. Supports animated topology, normals, optional UV0 and changing face sets. Each material ID in the cache must exist in the palette |

These mesh exports flatten the input scene. They omit the original rig, hierarchy, instancing, morph targets and animation channels. Alembic stores baked sample positions and normals. Its object comparison digests are specific to this writer. Texture graphs are omitted in the USDA and MaterialX bridges. USD and MaterialX are export formats.

### Animated OpenUSD shots

Import [shot.flex](shot.flex) for a separate, relocatable layer referencing
one model with a default prim. This layer carries the model transform, a
physical camera, render resolution, frame rate, shutter and distant lights.
The [courier exporter](../../examples/orbit/export.flex) is a working example.

1. Use `asset_shot_create(capacity,fps,width,height,shutter)`. The capacity is
   1–65,535 frames. Supply an integer rate of 1–1,000 fps, dimensions of
   1–65,536 pixels and a shutter angle of 0–360,000 millidegrees.
2. Append up to 16 lights with `asset_shot_sun(shot,light)`, passing each
   handle returned by `scene_sun`. Power is an approximate match across
   renderers. Each light direction and angular diameter is preserved.
3. Use `asset_shot_frame(shot,matrix,camera,fstop,cut)` once per frame. The
   matrix is the Q16 affine transform used by `asset_transform`. Pass a
   [cinema camera](../cinema/camera.flex), the Q16 f-number and a cut
   identifier. Inputs are copied. At each change of cut the camera and
   optics hold across the adjacent shutters. Model motion stays continuous.
4. Call `asset_write_shot_usda(shot,path,model)`. Supply the paths with the
   same directory prefix and distinct names. The model basename accepts
   letters, digits, dot, underscore and hyphen with a USD, USDA or USDC
   extension. The reference stays relative. Move both files together.
5. Release the shot with `asset_shot_drop(shot)`.

The stage starts at time code zero and uses metres, Y up, a 24 mm vertical
gate and square pixels. Animation is sampled at frame centres. Applications
may use different interpolation and motion blur between samples.

### Animated Alembic meshes

The [stream writer](alembic.flex) accepts changing topology. Call
`asset_abc_open(path,fps,materials,uv)` with 1–1,000 fps, 1–4,096 material
slots and a flag for UV0. Submit 1–65,535 nonempty meshes with
`asset_abc_frame(writer,mesh)`. Each submission writes the sample before
returning, so you can free the mesh immediately. The declared material
range applies to every sample. When UV0 is enabled, supply it on every
face. Finish with `asset_abc_close(writer)` or discard the temporary file
with `asset_abc_abort(writer)`. A failed append invalidates the output.
The sample index grows as needed, up to 256 MiB at 32 bytes per sample
per column. There are six mesh columns and one per declared material.
Large material tables or the 1 GiB archive limit can reduce the frame count.

The [mapped reader](abc-read.flex) handles the world-space, expanded
triangle Ogawa PolyMesh layout produced by these writers. It checks group
offsets, sample data, face sets and winding. Archives must be regular files
of at most 1 GiB. Keep a mapped file unchanged while reading it. Other
Alembic hierarchies, transforms, arbitrary properties and curve schemas
are outside this reader's scope.

- Use `asset_read(path)` for the first pose or
  `asset_read_pose(path,-1,0,seconds)` with Q16 seconds for the nearest pose.
- For repeated reads, keep an `asset_abc_reader(path)` open. Inspect it with
  `asset_abc_frames(r)` and `asset_abc_fps(r)`. Use a zero-based sample number
  or `asset_abc_index(r,seconds)`, which holds the end poses outside the clip.
- Each `asset_abc_snapshot(r,frame)` returns a new CPU mesh. Release it
  with `asset_free` and the mapping with `asset_abc_drop`. Face sets preserve
  material numbers. Supply optical properties and textures separately.

See the [Tidekeeper baker](../../examples/tide/bake.flex) for writing three
independent simulation layers, and [motion.flex](../../examples/tide/motion.flex)
for a moving shutter with independently reconstructed meshes.

### Volumes

`asset_vdb_write(path,samples,count,voxel)` writes one OpenVDB version 225 FloatGrid named `density` with fog-volume metadata, uniform scale, zero background and active-mask compression. Each sample has four signed words, integer lattice X/Y/Z followed by nonnegative Q16 density. Coordinates must fit signed 32-bit integers. `voxel` is a positive Q16 world-space voxel size. Zero densities are inactive. Duplicate active locations are rejected. An empty grid is valid.

`asset_vdb_write_dense(path,data,nx,ny,nz,ox,oy,oz,voxel)` accepts Q16 densities in X-fastest order, then Y, then Z. The origin is a signed integer lattice triple. Both entry points accept up to 16,777,216 input samples, subject to the temporary arena and a limit of 8,192 populated root regions. Dense dimensions may be 1–65,536. Other grid classes, vector fields, arbitrary transforms and time sequences require separate conversion.

`asset_vdb_write_fields(path,fields,count,nx,ny,nz,ox,oy,oz,voxel)` writes
1–256 FloatGrids to the same file. Each 16-byte entry pairs a unique name
pointer (1–255 bytes) with a borrowed dense array pointer. Each nonnegative
Q16 field has its own active mask. A field may be empty. All fields share
the above lattice and sample limits. The writer builds one sparse tree at
a time and replaces the destination only when every grid has succeeded.
See the [fixtures](../../tests/assets/exchange.flex) and the
[independent OpenUSD and OpenVDB checks](../../tests/assets/dcc.py).

Use `asset_vdb_grid(p,name,data,nx,ny,nz,ox,oy,oz,voxel)` to fill a
72-byte descriptor when individual fields need different grid scales or
origins. Pass a contiguous array of descriptors to
`asset_vdb_write_grids(path,grids,count)`. All arrays and names are
borrowed until the call returns. The [orbital cache](../../examples/orbit/layer-cache.flex)
stores simulation values and optical data in one file this way.

### Reading a volume

Import [vdb-read.flex](vdb-read.flex) and call `asset_vdb_reader(path)`.
The reader copies the file and indexes the field headers. Invalid input
returns zero. Query names with `asset_vdb_count(r)` and
`asset_vdb_name(r,index)`, starting at zero. `asset_vdb_voxel(r,name)`
returns the Q16 spacing. `asset_vdb_active(r,name)` returns the declared
number of sites, or −1 for an absent field.

- `asset_vdb_samples(r,name)` checks the selected tree, paired masks,
  active counts, bounds and values. It returns an array in the same
  32-byte format as `asset_vdb_write`. Empty fields have a nonzero pointer
  and zero sites. Failure returns zero. The reader owns this array.
- `asset_vdb_read(r,grid)` fills the destination of a 72-byte descriptor.
  Supply a matching scale and a box containing every active site. The
  inactive background is zero. Failure leaves the destination unchanged.
- `asset_vdb_drop(r)` releases the file, names and cached sparse arrays.
  Dense destinations belong to the caller.

The reader supports the writer's little-endian v225 fog volumes with
`Tree_float_5_4_3`, uniform scale, zero background and active-value
compression. It accepts regular files through 128 MiB within a 512 MiB
arena. Other OpenVDB encodings, tiled values, transforms and compression
codecs need conversion. The [round-trip tests](../../tests/assets/volumes.flex)
include negative lattice origins, different resolutions, empty fields,
truncation and damaged masks. The [GPU adapter](../render/path/fog.flex)
uploads selected fields to the shared renderer.

### Environment maps

`asset_hdr_read(path)` and `asset_hdr_create(width,height)` return an owned image or zero. Release it once with `asset_hdr_free(h)`. `asset_hdr_width(h)` and `asset_hdr_height(h)` return the dimensions. Each dimension is limited to 32,767 and the image is limited to 16,777,216 pixels. `asset_hdr_pixels(h)` gives the top-left, row-major buffer. `asset_hdr_pixel(h,x,y)` returns one checked pixel. Each pixel is three 64-bit linear RGB words in Q16, with values from zero to 70,368,744,177,663 inclusive.

`asset_hdr_write(h,path)` writes a Radiance RGBE file. The reader accepts both axis orders, axis reversal, flat pixels, legacy repeats and modern per-channel RLE. The writer emits `-Y +X` order with RLE for widths of at least eight pixels. Shared-exponent RGBE quantization is lossy. There is no exposure, gamma or color-space conversion and no OpenEXR support here.

`asset_hdr_sample(h,u,v,out)` writes three Q16 words from a bilinear equirectangular lookup. Longitude wraps and latitude clamps. `asset_hdr_direction(h,x,y,z,out)` uses a nonzero direction. Positive X is the image center, positive Z is three quarters of the way across, and positive Y points to the top.

## Verification fixtures

- [panel.gltf](../../tests/assets/fixtures/panel.gltf) covers selected scenes, nested TRS, reflection, normalized UVs, an embedded PNG, emissive strength and texture transforms.
- [layers.gltf](../../tests/assets/fixtures/layers.gltf) exercises two independent UV sets, the five core glTF texture slots, tangent handedness and different coordinate sets per binding.
- [pose.gltf](../../tests/assets/fixtures/pose.gltf) covers inverse bind matrices, normalized weights, morph targets and five animation clips.
- [pointer.gltf](../../tests/assets/fixtures/pointer.gltf) animates node translation, base color and alpha, metallic factor, emissive color and a texture offset through JSON pointers.
- [sparse.gltf](../../tests/assets/fixtures/sparse.gltf) combines sparse positions, quantized normals and 32-bit indices.
- [concave.obj](../../tests/assets/fixtures/concave.obj) and [finishes.mtl](../../tests/assets/fixtures/finishes.mtl) exercise relative indices, a concave outline, folded smooth faces and PBR factors.
- [malformed.flex](../../tests/assets/malformed.flex) builds and corrupts binary GLB and external-buffer fixtures. [animation.flex](../../tests/assets/animation.flex) additionally mutates time, output, bind and joint data. [fracture.flex](../../tests/assets/fracture.flex) checks edge closure and total volume on deterministic oblique cuts.
