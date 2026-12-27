# Hybrid CAD compute

A plain `import "cad";` uses the CPU and works in native programs, the
restricted VM and WebAssembly. A native Linux x86-64 host can also import
`cad/hybrid.flex` and open one compute session. The same CAD calls then
choose a backend per batch. All six GPU kernels are written in Flexscript
and compiled offline for AMD RDNA 4 `gfx1201`. The current runtime selects
the first visible HSA GPU. The Radeon RX 9070 XT is the tested device.

For a cross-platform application that imports `cad/hybrid.flex`, use
the [browser modules](../../docs/wasm.md) for a WebAssembly build.
The browser accepts `auto` and `cpu` and exposes ordinary CPU statistics.
Native HSA code and callbacks stay out of the browser module.

## Run a native example

Save this program as `build/sheet.flex` after creating the build directory.
Pass a trusted directory containing the code objects built below. A missing
device or code object leaves the corresponding work on the CPU.

```flex
import "cad";
import "cad/hybrid.flex";

fn main(argc,argv) {
    if argc!=2 || !cad_compute_open("auto",load64(argv+8)) {return 2;}
    cad_begin();
    let sheet=cad_gyroid(20,20,650,12);
    let status=0;
    if cg_error {m_print(2,cg_error);status=1;}
    else {m_print(1,m_int(cg_count(sheet)));m_print(1," triangles\n");}
    m_print(2,j_encode(cad_compute_stats()));m_print(2,"\n");
    cad_compute_close();
    return status;
}
```

From the Flexscript root, use a compiler with the `rdna-gfx1201` target.
Set `FLEX_COMPILER` to its absolute path if it is outside PATH.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEX_COMPILER:-flexscript}
mkdir -p build/cad-kernels
for task in gyroid cells normals pairs slices warp
do
    "$compiler" --target rdna-gfx1201 "libs/cad/kernels/${task}_rdna.flex" \
        -o "build/cad-kernels/$task-v1-gfx1201.hsaco"
done
"$compiler" --native-pipeline direct build/sheet.flex -o build/sheet
build/sheet "$PWD/build/cad-kernels"
```

The example produces 7,440 triangles. One cold automatic build normally
runs entirely on the CPU. To try the GPU even for a small batch, open
the session in `"gpu"` mode. To load all code objects in
advance, call `cad_compute_probe()` once after opening the session.
The driver needs the ROCr HSA runtime and access to the GPU at run time.

## Session API

| Function | Contract |
| --- | --- |
| `cad_compute_open(mode, directory)` | Close any previous session. Return 1 for an accepted configuration and 0 for an invalid mode, missing directory argument or setup failure. Opening is lazy. `"cpu"` accepts a null directory. |
| `cad_compute_probe()` | Try the versioned code objects and return a JSON object with the stats and one `available` flag per task. This can initialize HSA. |
| `cad_compute_stats()` | Return a JSON object with `mode`, `cpu_jobs`, `gpu_jobs`, `fallbacks`, `gpu_kernels`, and, when known, `device` and `last_fallback`. Reading stats does not probe. |
| `cad_compute_reset_stats()` | Clear counts and the last error. Keep the warm runtime, modules, buffers and accumulated demand. |
| `cad_compute_close()` | Finish pending work and release session-owned resources. Calling twice is fine. An HSA session opened by the caller stays open. |

Use one session on the CAD thread. Open it outside a rebuild loop and
close it on all exit paths. The directory is copied. Mapped buffers,
kernel handles and counters survive `m_reset`. Returned JSON and shapes
belong to the ordinary arena. Call `cad_begin()` for each build. It
resets geometry limits and errors independently of the compute session.
The host owns the kernel directory. Never take a path or code object
from a project document.

Counts measure dispatchable batches. A CPU choice by policy counts as
a CPU job. A failed GPU attempt also counts as a fallback. CPU work
such as winding, validation and final mesh construction is always
performed, even when `cpu_jobs` is zero. `"gpu"` requests a device for
every supported batch and retries on CPU if preparation or dispatch
fails. For tests that require hardware, check the per-kernel counts and
require zero fallbacks.

A clipped gyroid requests signed samples and a pair of cell masks, one
for each side of the sheet. Earlier v1 code objects ignore the extra
launch words. The host checks the origin sample and the mask format
before accepting the result. If it has to recompute the batch, the
completed dispatch, fallback and replacement CPU job are all counted.

## Native CPU workers

Opening any native session enables parallel host batches, including in
`"cpu"` mode. On Linux x86-64, Flexscript checks the calling thread's CPU
affinity and uses at most ten lanes including the caller. A one-CPU
affinity mask keeps execution serial. The optional pool grows on demand.
It uses pthreads so the same process can safely call the HSA runtime.
With no worker support, the caller executes the same integer kernels.

Each call waits for all claimed ranges before returning. Only the owner
allocates arena storage or submits device commands. Workers fill disjoint
buffers. Vertex numbering, triangle order and first failures are resolved
in input order. An idle pool retires after about two seconds. Close the
session even if the last operation failed. Collect pending work before
resetting the arena or leaving the application.

The native session also resolves the monotonic clock in libc for
deadline checks. Import `cad/clock-native.flex` and call `cad_clock_open()`
to enable just that clock in a single-threaded host. One timespec slot
is retained outside the CAD arena for the process. A missing symbol or
failed clock call uses the ordinary system call. The same millisecond
deadline and work limits apply on both paths.

For release builds, the [Linux C++ backend](../../docs/linux-cxx.md)
can optimize the complete Flexscript application. Device code objects
are still built once with the RDNA target.

## Work split and automatic selection

| Task | GPU work | Minimum warm batch in `auto` |
| --- | --- | ---: |
| `gyroid` | Fixed-point scalar samples from the host sine and cosine tables | 32,768 grid points |
| `cells` | Classify the eight corners of each implicit cell against one or both levels | 32,768 cells |
| `normals` | Triangle normals while the host deduplicates vertices | 4,096 triangles |
| `warp` | Map vertices and edge midpoints for adaptive twists and bends | 1,024 points |
| `pairs` | Pack bounding-box candidates across discrete poses | 16,384 unordered pairs |
| `slices` | Pack contour and skin candidates for up to 64 slice planes | 65,536 face and plane combinations |

Automatic mode also waits until eligible work in the session represents
about 40 ms of estimated savings before opening a cold device. These
are scheduling estimates for this hardware. They do not change
geometry tolerances. An explicit probe or an already open compatible
HSA runtime skips that startup threshold. Small edits keep using the
CPU. An unavailable device is remembered until the session reopens.
Each of the two reusable staging buffers can grow to 32 MiB.

The thresholds apply to eligible device work. Automatic mode can choose
a cheaper host algorithm first.

- A checked mesh with at least 256 triangles, at most 65,536 vertices
  and a chord tolerance from 0.001 to 1,000 mm can test paired edges
  directly, even on one CPU. The host can skip certified midpoints and
  only needs one direction of each remaining edge. For large inputs
  the host groups line keys into smaller tables to improve cache locality.
  Fan lists and edge tables return to the arena after validation.
- With at least six lanes a cold session keeps the fused normal and
  face pass on the host. On fewer lanes, order-preserving deformations
  estimate 50 ns saved per triangle divided by the available lane count,
  rounded down. This estimate covers just the normals. The host still
  tests paired edges. An open GPU can compute normals concurrently with
  those checks. Explicit GPU mode continues to dispatch both kernels.
- For four or more poses of at least 64 boxes, automatic mode prefers
  the CPU sweep with four or more lanes, or with any lane count when
  the first pose has both endpoints ordered along an axis with positive
  expanded widths. Each pose checks its own ordering before filling
  contiguous runs of candidate bits. When all boxes have the same
  positive expanded width along an axis, one sorted list of starts
  suffices for both endpoints. Other widths use both endpoint lists.
  The sweep preserves the strict margin test, including tied endpoints
  and zero-width boxes. CPU mode and device fallback use the sweep from
  64 boxes even for a single pose.
- The GPU packs 32 pair tests per word. The first dispatch uses the full
  v1 grid. A kernel that can process 32 rows per group acknowledges the
  request in a spare bit above the first mask. The host clears that bit
  before returning the result. Later batches of at least 512 boxes can
  use the smaller grid until the session closes. Earlier kernels and
  hosts continue to use the full grid.
- With at least six lanes, automatic mode keeps gyroid sampling up to
  65,536 samples and cell classification up to 65,536 cells on the host.
  A medium implicit field can compute edge crossings in parallel.
  Welding and face emission follow the original cell order. Large fields
  and batches with uncertain capacity use the two-slab streaming path.
- Indexed slicing traces adjacent edges on the CPU. The GPU mask kernel
  still selects candidate faces for skin and the general cutter.

The host owns topology validation, user callbacks, narrow-phase collision
tests and Boolean operations. When selected, the warp kernel maps XYZ
coordinates and edge midpoints. A warp with at least 1,024 points can
reuse a per-session table of 90,001 signed 64-bit sine values for one
quadrant at millidegree resolution. The table follows the scalar series
exactly. A failed submission falls back to fresh CPU coordinates.

### Indexed sections

`cad_section_index(v,vertices,faces,n)` takes placed nanometre XYZ triples
and four-word face records. Each record contains three byte offsets into
the vertex array and one body ID. Coordinates must be nonnegative and
within 10 m. The index supports a single body with at most 65,536 vertices
and 32,768 faces. Rebuild it after changing the mesh or placement. The
index contains edge adjacency, interpolation coefficients and possible
loop starts. It is independent of the requested heights.

`cad_section_batch(index,planes,count)` accepts a contiguous array of
signed 64-bit Z heights in nm, including repeated or unordered heights.
It returns a `cg_array` of layers in request order. Read a layer at byte
offsets 0, 8, 16, 24 and 32 for XY points in micrometres, twice the signed
area in square micrometres, loop count, hole count and loop records. Each
loop stores the first point index, exclusive end index and signed double
area. The last point connects back to the first. A batch supports at most
16,384 planes and 524,288 candidate crossings, subject to CAD budgets.

A zero result without `cg_error` means the index or batch was ineligible.
Try a smaller batch or use the ordinary cutter. An error stops the build.
Contours alone exclude infill, support, wall offsets and toolpath timing.

### Batch overlap queries

`cad_read_bounds(text,count)` reads exactly six signed integer nm values
per box from a flat JSON array. For example, `[0,0,0,1000,2000,3000]`
describes one box. The batch validates the order of its bounds.

`cad_overlap_batch(boxes,n,frames,margin_nm)` expects a `cg_array`
with `frames * n` entries in frame-major order. Each entry is six
signed 64-bit nanometre coordinates ordered min X, Y, Z then max X,
Y, Z. Use `cg_shape_bounds(shape)` for a placed shape. Enumerate
`cad_pair_candidate(batch,frame,i,j)` with zero-based indices.
A self-pair returns zero and the order of the indices is immaterial.
All three projected intervals must overlap after adding the margin.
Exactly touching at the requested margin gives zero. A set bit calls
for an exact overlap test. A sequence of poses cannot rule out a
collision between samples.

The batch accepts 2–4,096 boxes per pose and 1–1,024 poses with at
most 262,144 boxes total. The packed mask needs fewer than 2,097,152
words. Ordinary arena, vertex, work and time limits also apply.
An invalid batch returns zero and sets `cg_error`.

## Verify and measure

The portable test needs only the base library. The device test requires
all six kernels. It compares exact samples, normals, candidate masks,
validated solids and binary STLs of the original 32-cell gyroid and three
clipped sheets, including a thin band and unequal box extents. It also
checks all 360,001 angles of a full turn, worker reuse, missing files,
a refused warp submission after packing, lazy
startup and a caller-owned HSA session.
The queue test forces a CPU fallback while a device job is pending,
alternates two masks through every queue slot, and closes with work in flight.
The final sweep compares 149 variations of gyroids, spheres, bends and
twists in all three modes. Three grids deliberately exceed the test
vertex budget. The JSON reports these cases separately from the six
kernel counters collected during the hardware-only assertions.

```sh
"$compiler" libs/cad/tests/compute.flex -o build/test-cad-compute
build/test-cad-compute
"$compiler" --native-pipeline direct scripts/test-cad-hybrid.flex -o build/test-cad-hybrid
build/test-cad-hybrid "$PWD/build/cad-kernels"
"$compiler" --native-pipeline direct scripts/bench-cad-hybrid.flex -o build/bench-cad-hybrid
build/bench-cad-hybrid "$PWD/build/cad-kernels" auto gyroid 32 12 17
```

The last three arguments select size, warm-up count and timed rebuilds.
Each mode needs a fresh process for comparable first-build times.
`gyroid` takes cells per axis, `twist` and `bend` take a chord tolerance
in micrometres, and `pairs` takes a box count for each of 17 frames.
The first operation, warm-up iterations and warm samples include staging
and all CPU validation. Repetition checks and result encoding are outside the timer.
The pair test measures broad phase only.

The dense native tests and benchmark deliberately set 100,000 triangles,
65,536 vertices, 40 million work units and 30 seconds after each
`cad_begin()`. A 32-cell sheet has 62,688 triangles. Normal projects
retain the [default limits](solid-tools.md) of 10,000 triangles, 16,000
vertices, two million work units and 1.5 seconds.
