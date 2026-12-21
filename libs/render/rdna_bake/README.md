# Native RDNA4 fleet lighting

From the repository root, run

```sh
build/flexscript-head compiler/main.flex -o build/flexscript-pipelines
libs/render/rdna_bake/bake.sh
```

This needs Linux, an AMD gfx1201 GPU, access to the device and the ROCm HSA
runtime used by [lib/hsa.flex](../../../lib/hsa.flex). Set `FLEXSCRIPT` to
override the compiler path. The default bake uses Flexscript for the host and
all GPU kernels. The shell script builds the host, compiles each kernel with
`--target rdna-gfx1201`, runs the host and publishes the validated result at
`build/droplet/rdna/light.rgba`. The compiler writes AMDHSA ELF code objects
directly. HSA loads the binaries and dispatches the GPU work. There is no
C++, GLSL, Vulkan, HIP compiler or LLVM stage in the bake.

## How the tracer works

The scene is the static 20 × 10 × 10 lattice from the Droplet film. Each cell
contains a radius-1.24 sphere and cell spacing is (15, 11, 15). The regular
spacing lets all 2,000 ships reuse the same 786,432 primary ray queries.
The GPU computes intersections with integer arithmetic on its compute units.
It does not invoke dedicated ray accelerators or traverse arbitrary mesh BVHs.

1. `samples.flex` builds deterministic Q20 origins and directions. Each
   64 × 64 normal map has 64 rays per texel for each of three distributions.
2. `trace.flex` walks the difference lattice and solves the near intersection
   with each candidate sphere. Six-unit steps put a sample within three units
   of every possible hit. Adding the radius still leaves the sample inside
   the hit cell's minimum half-width of 5.5. A secondary query checks for a
   blocker when a surface reflects the planet.
3. `visibility.flex` translates the first-hit offsets to each receiver and
   rejects cells outside the fleet. `bounce.flex` gathers diffuse light twice
   using ping-pong buffers and a quantized hit-normal lookup. Direct incident
   energy uses the disk centres and sampled visibility.
4. `resolve.flex` filters diffuse channels across neighbours with pole and
   seam handling, packs RGBA and writes in the film's flight order.

Changes to spacing, radii, dimensions or route require corresponding changes
to the tracer, resolve pass, flight-order reference and film. Intersections
are approximate near tangencies. The lighting stays fixed during breakup.

## Checks

The host checks a subset of GPU nearest hits against exhaustive CPU search
and checks every output tile before publication. For additional independent
solar-cone and route checks, run `libs/render/rdna_bake/bake.sh --check`
with Python and NumPy installed. To inspect the generated instructions,
run `llvm-objdump -d --mcpu=gfx1201 build/rdna_bake/trace.hsaco`.

## Atlas format

Read as linear RGBA8 UNORM, 4096 × 2048, first row at negative latitude.
Tile origin in pixels is 64 × (id % 64, id / 64) with integer division.
Local UV is (atan2(n.y,n.x)/(2π)+0.5, asin(n.z)/π+0.5).
Wrap longitude within the tile and clamp latitude to texel centers when filtering.
The last 48 tiles are zero.

- R measures solar disk visibility, with a 0.012 radian angular radius.
- G measures cosine-weighted hemisphere visibility to infinity.
- B stores the square root of linear indirect luminance. Decode with B × B.
  This includes diffuse light from up to two other hulls and their mirror
  reflections of the planet. Direct sky and sun at the receiver are excluded.
- A measures visibility of the planet disk with angular radius acos(0.68).

Visibility is one for clear rays. R and A exclude the receiver and carry no
surface cosine. Apply the local BRDF separately. The bake uses 64 samples per
texel and a tile-local 5 × 5 binomial filter on G, linear indirect luminance and A.
