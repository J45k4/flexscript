# SetaScript shader targets

SetaScript shader modules compile directly to **GLSL 450 core** for desktop
OpenGL, **GLSL ES 300** for WebGL2, or **WGSL** for WebGPU. The shared typed frontend and emitters are
written in Flexscript. Emission needs no graphics driver or external shader
compiler; the graphics API compiles the resulting text when creating a program
or pipeline. The self-hosted WebAssembly compiler emits identical shader text.

```sh
build/stage2 --target glsl examples/seta/shaders/triangle-vertex.seta -o build/triangle.vert
build/stage2 --target glsl-es examples/seta/shaders/triangle-vertex.seta -o build/triangle-es.vert
build/stage2 --target wgsl examples/seta/shaders/triangle-vertex.seta -o build/triangle.wgsl
```

`.seta` selects SetaScript automatically. `--language seta` also works. Each entry
file contains an empty `plugin ... v1 {}` header and one shader module. Compile each
stage separately. These targets accept shader modules, not ordinary CPU
programs, and cannot be combined with `--word-io buffered` or another target.

## Shared shader functions

The bundled compiler accepts local imports between the plugin header
and the shader. An imported file may contain imports, structs and typed
helper functions. Keep the shader stage, resources and `main` in the entry
file. For example, put the following in `paint.flex`.

```flex
fn tint(c: vec3f) -> vec3f { return c * vec3f(1.0,0.7,0.4); }
```

```seta
plugin visuals.paint v1 {}
import "paint.flex";
shader fragment {
    output pixel: vec4f location(0)
    fn main() -> void { pixel = vec4f(tint(vec3f(0.8)),1.0) }
}
```

Relative imports resolve from the importing file. Repeated dependencies
are loaded once. The same helper source can be imported by a typed
Flexscript pipeline. For example, the standard engine fragment shader
and [programmable materials](flex-pipelines.md#shading-a-material) share
[surface.flex](../libs/render/shaders/surface.flex).

## A fragment shader

```seta
plugin visuals.tinted_texture v1 {}

shader fragment {
    input uv: vec2f location(0)
    output pixel: vec4f location(0)
    texture image binding(0)
    uniform tint: vec4f binding(2)

    fn main() -> void {
        pixel = sample(image, uv) * tint
    }
}
```

This is typed SetaScript, with no embedded GLSL or WGSL strings. Helpers,
arithmetic, branches and bounded loops compile from the same source for both
targets. The entry point in both outputs is `main`. Generated internal names
are deliberately mangled; bind resources and attributes using their declared
binding numbers and locations.

WebGL2 has no shader-side binding qualifiers for textures or uniform buffers.
For `glsl-es`, bind uniform block `sw_blockN` using `uniformBlockBinding`, and
assign sampler uniform `sw_r4000+N` to texture unit N (for example binding 2
produces `sw_r4002`). Vertex attributes and fragment outputs keep their explicit
locations. Interstage varyings link by location-derived names. Resource names
are also binding-derived, so changing declaration order across stages cannot
create conflicting global names. Give shared uniform structs the same name and
field layout in both stages. Other structs may appear in any declaration order. WebGL2 supports vertex/fragment stages only;
compute modules and storage buffers require desktop GLSL or WGSL.

## Types and functions

Shader modules support `bool`, `i32`, `u32`, `f32`, `vec2f`/`vec3f`/
`vec4f`, corresponding `vecNi` and `vecNu` integer vectors, and square matrices `mat2f`,
`mat3f`, and `mat4f`.
Functions declare their parameter and return types; `void` is available for
functions, and `main` must have no parameters and return `void`.

```seta
fn tint(value: vec3f, amount: f32) -> vec3f {
    let result = vec3f(0.0)
    for step in 0..2 { result += value * amount }
    return clamp(result, vec3f(0.0), vec3f(1.0))
}
```

- Locals are mutable and optionally annotated (`let x: f32 = 1.0`). Function
  parameters can also be assigned. Block scopes support shadowing.
- Bare integer literals are `i32`; append `u` for `u32`. Decimal or exponent
  literals are `f32` (`1.0`, `1e-3`). Exponent magnitudes are limited to 38.
  Literals outside the finite f32 range are rejected. Shader integer widths
  are actual 32-bit types, independent of the CPU frontend's word representation.
- Use explicit numeric scalar constructors for conversions: `f32(index)`.
  Use `if` or `select` for bool/numeric conversions. Vector constructors support scalar
  splats, matching scalar/vector components and same-width numeric vector
  conversions. Read components with `xyzw` or `rgba` swizzles. A single
  component of a writable vector can be assigned, including `value.x += 1.0`.
- Matrices take columns or all scalar components in column-major order.
  `mat3f(model)` extracts the upper left 3×3 of a `mat4f`. Index matrices by
  column, so `models[i][3].xyz` reads a translation. Matrix multiplication
  works with a scalar, a matching vector on either side, or a matching matrix.
- Numeric arithmetic allows a vector and a matching scalar. Comparisons
  produce scalar bools. `and`, `or`, `not` preserve short circuit evaluation.
  Shift signed or unsigned integers by a `u32` count or a literal from 0 to 31.
  Vector shifts accept one count or a matching unsigned vector. Keep dynamic
  counts below 32. `bitcast_u32(x)` and `bitcast_f32(x)` reinterpret the
  bits of floats and unsigned integers, preserving vector width.
- Structs group typed fields; see [Structs](#structs).
- `if`/`else`, returns, assignments, compound assignments and literal-bounded
  `for i in low..high` loops are supported. Loop indices are read-only; bounds
  and iteration counts are limited to one million. Use `break` and `continue`
  inside loops. `discard` is available only in fragment shaders.
- Helper calls may refer to later definitions. Recursion is rejected, and
  non-void functions must return on every path. Outputs start at zero before
  the entry function, including conditionally assigned outputs.

Math builtins include `sin`, `cos`, `acos`, `atan`, `atan2(y, x)`, `abs`, `sign`,
`sqrt`, `inversesqrt`, `exp`, `log` (natural logarithm), `exp2`, `log2`, `floor`, `ceil`, `round`, `fract`, `mod`, `normalize`,
`length`, `distance`, `dot`, `cross`, `reflect`, `transpose`, `min`, `max`, `clamp`,
`mix`, `step`, `smoothstep`, and `pow`. Floating-point `mod(x, y)` uses
`x - y * floor(x / y)`. Integer remainder uses `%`.

`select(a, b, test)` evaluates both values and returns `b` when the scalar
boolean test is true. Use `if` for operations that must be guarded, such
as indexing an array with a potentially negative instance ID.

## Textures and derivatives

- `texture_load(image, coords, level)` reads an unfiltered texel as `vec4f`.
  Use `vec2i` for 2D and `vec3i` for 3D images, an `i32` mip level and
  in-bounds coordinates. `origin_top_left()` returns true for the WGSL target
  and false for the GL targets.
- `sample(image, uv)` uses implicit LOD in fragment shaders.
  `sample_level(image, uv, lod)` takes an explicit f32 level in any stage.
  `sample_grad(image, uv, dx, dy)` takes explicit gradients. Use `vec2f`
  coordinates and gradients for 2D textures and `vec3f` for cube maps and 3D textures.
- `texture_size(image, level)` returns a `vec2i` width and height at the
  given i32 mip level for 2D textures and cube faces. For a 3D texture the
  result is a `vec3i` containing width, height and depth.
- Fragment derivatives `dpdx`, `dpdy`, and `fwidth` accept floats and float
  vectors. Calculate gradients before divergent branches and before wrapping
  atlas coordinates with `fract`. WebGPU validates derivative uniformity.
- `sample_compare(depth, uv, reference)` returns a filtered f32 shadow
  comparison in the fragment stage. `sample_compare_level(depth, uv, reference)`
  always samples mip zero and works in divergent control flow and other stages.
  Configure the comparison function and filtering on the host. Linear
  filtering gives hardware 2×2 PCF.
- Texture parameters in helpers use `texture2d`, `texture3d`, `texture_cube`, or
  `depth_texture`. WGSL receives the corresponding sampler as a second
  parameter. Texture handles cannot be copied to locals, stored in structs
  or returned from functions.

```seta
fn atlas_tile(image: texture2d, st: vec2f) -> vec4f {
    return sample_grad(image, fract(st), dpdx(st), dpdy(st))
}
```

## Fixed arrays

```seta
struct Instances { models: array<mat4f, 64> }
uniform instances: Instances binding(2)
```

Use `array<T, N>` for a fixed array. Index with i32 or u32 and use
`array_length(values)` for the u32 count of a fixed array or storage buffer.
Literal indices are checked at compile time. Guard dynamic indices in the shader.
A local array constructor takes exactly N elements, for example
`array<vec2f, 2>(vec2f(1.0, 0.0), vec2f(0.0, 1.0))`.
Arrays are one-dimensional with 1–4096 elements and a 64 KiB layout limit.

Uniform and storage struct array elements must have a portable 16-byte
alignment. Use three- or four-component numeric vectors, `mat3f`, `mat4f` or
host-shareable structs. Wrap smaller values in a padded struct when needed.
A `mat2f` is local to shader calculations because its column stride differs
between std140 and WGSL. A `mat3f` uses three 16-byte columns on the host.

## Structs

```seta
struct Light { color: vec3f, intensity: f32, direction: vec2f }
struct Particle { position: vec3f, light: Light, id: u32 }
uniform sun: Light binding(0)
buffer particles: Particle binding(1) read_write
```

Struct declarations precede functions, alongside the interface declarations.
Fields are separated by commas or newlines. They can use numeric types,
booleans, fixed arrays and structs declared earlier. A struct cannot contain itself. Construct a
struct with every field in declaration order, as in `Light(color, 1.0, dir)`. Read
and assign fields with `value.field`, and chain field access through nested
structs. Structs can be locals, parameters, return values, uniforms and storage
buffer elements. They cannot be interstage inputs/outputs, and they cannot be compared
or used in arithmetic.

Structs with only host-shareable fields can be used in buffers. They use one layout on every
target, following std140 rules:
scalars align to 4 bytes, `vec2` to 8, larger vectors, matrices, arrays and nested structs
to 16 bytes, and a struct's size rounds up to 16 bytes. A `vec3f` followed by a
scalar packs into its last four bytes. GLSL declares struct storage buffers
`std140` (scalar buffers stay `std430`), so the array stride equals the struct
size. WGSL members carry explicit `@size` padding so they land on the same offsets.
Each emitted struct carries the layout as a comment, which is the host ABI:

```text
// layout Particle size 64: position@0 light@16 id@48
```

`tests/shaders/structs-compute.seta` is executed on OpenGL and WebGPU, and the
host checks the result bytes at these offsets on both.

## Stages and interfaces

Interfaces precede function definitions. Locations are 0–15. Vertex outputs
and fragment inputs at the same location must have matching types; integer
varyings use flat interpolation. Fragment color outputs are `vec4f`.

| Declaration | Stage and direction | Type |
| --- | --- | --- |
| `builtin(position)` | Vertex output; fragment input | `vec4f` |
| `builtin(vertex_index)` | Vertex input | `u32` |
| `builtin(instance_index)` | Vertex input | `u32` |
| `builtin(front_facing)` | Fragment input | `bool` |
| `builtin(frag_depth)` | Fragment output | `f32` |
| `builtin(global_id)` | Compute input | `vec3u` |
| `builtin(local_id)` | Compute input | `vec3u` |
| `builtin(workgroup_id)` | Compute input | `vec3u` |

Vertex shaders require a `builtin(position)` output. Compute modules declare
their workgroup size: `shader compute(64, 1, 1) { ... }`. Each dimension must be
1–256 and their product at most 256. Inputs are read-only.

The host still owns camera transforms, draw calls, visibility, attachments,
resource creation and pipeline layout. Coordinate conventions follow each API:
OpenGL clip depth is −1…1 and WebGPU clip depth is 0…1, with differing viewport
and texture conventions. Renderer adapters must account for these conventions;
the compiler does not silently modify positions or UVs.

## Resource ABI

Bindings are 0–63 and share one namespace in the source; overlapping bindings
are rejected. WGSL uses bind group 0. Device-specific resource and attachment
limits are checked when the host creates its pipeline.

| Source declaration | GLSL/OpenGL | WGSL/WebGPU |
| --- | --- | --- |
| `uniform value: TYPE binding(N)` | One std140 uniform block at N | Uniform buffer at group 0, binding N |
| `buffer data: TYPE binding(N) read` | Read-only std430 storage block at N | Read-only storage buffer at N |
| `buffer data: TYPE binding(N) read_write` | Writable std430 storage block at N | Writable storage buffer at N |
| `texture image binding(N)` | Combined `sampler2D` at texture unit N | `texture_2d<f32>` at N and sampler at N+1 |
| `texture3d field binding(N)` | Combined `sampler3D` at texture unit N | `texture_3d<f32>` at N and sampler at N+1 |
| `texture_cube env binding(N)` | Combined `samplerCube` at texture unit N | `texture_cube<f32>` at N and sampler at N+1 |
| `depth_texture shadow binding(N)` | `sampler2DShadow` at texture unit N | `texture_depth_2d` at N and `sampler_comparison` at N+1 |

Every texture reserves N and N+1, so its largest starting binding is 62.
Use `unit(U)` to map logical bindings to a dense set of OpenGL texture units.
For example, `texture_cube env binding(12) unit(4)` emits a desktop sampler
named `sw_r4012` at GL unit 4. In WebGL2 the host sets that sampler to 4.
WebGPU still uses bindings 12 and 13. Units must be unique within the shader.
The [world fixture](../tests/shaders/world-fragment.seta) uses all 16 units
with two comparison samplers, a cube map, 13 regular textures and three
uniform blocks. Actual texture and block limits depend on the device.

Uniforms support numeric scalars, vectors, `mat3f`, `mat4f`, compatible arrays
and host-shareable structs. Each uniform has its own buffer. Pad scalars and
vectors to a 16-byte allocation for std140 compatibility. Group related
values in a struct to share a buffer.

Storage buffers currently support compute-stage runtime arrays of scalar
`i32`, `u32` or `f32` (four-byte stride) or of host-shareable structs (stride
equals the padded struct size). Indexing requires an integer;
read-only buffer writes are rejected. Guard indices explicitly using
`array_length`, as in [vector-compute.seta](../examples/seta/shaders/vector-compute.seta).
The compiler does not add cross-API bounds behavior or synchronize buffer access.

## Verification

Install `glslangValidator` (for example Debian's `glslang-tools`), then run:

```sh
build/stage2 scripts/test-shaders.flex -o build/test-shaders
build/test-shaders build/stage2

mkdir -p build/shaders
for source in examples/seta/shaders/*.seta tests/shaders/*.seta; do
  name=$(basename "$source" .seta)
  build/stage2 --target glsl "$source" -o "build/shaders/$name.glsl"
  build/stage2 --target wgsl "$source" -o "build/shaders/$name.wgsl"
done
build/stage2 scripts/shader-gpu-run.flex -o build/shader-gpu-run
build/shader-gpu-run --dir build/shaders
bun scripts/shader-webgpu-test.js --dir build/shaders --browser chromium
```

The native check uses EGL/OpenGL 4.5. The browser adapter uses an isolated,
temporary Chromium profile and localhost endpoint, then closes both. It selects
SwiftShader for reproducible WebGPU checks. Each execution check verifies 12,288
pixels across color, texture and cube map pipelines, plus 129 f32 compute outputs
across a partial final workgroup. WGSL modules additionally pass the browser's
independent shader validator. The surface test checks 4,096 pixels for matrix-indexed cube
faces, bit conversions, gradients and discard. These checks establish
correctness on the tested adapters, without measuring performance. `scripts/test-wasm.flex` verifies shader output equality
from native and self-hosted Wasm compilers.

The shared high-level water configuration is in
[`libs/render/material.flex`](../libs/render/material.flex). Setaworld's pool
uses SetaScript water vertex/fragment modules compiled for all three backends;
its adapters capture scene color and a clipped planar reflection before drawing
the water. Appearance lives in the material configuration and SetaScript shader.

## Current boundaries

This is a general shader compiler target with an initial typed subset. It does
not yet provide a material DSL or automatically replace Setaworld's handwritten
shaders. Shader imports cannot load CPU programs or remote URLs.
Atomics, barriers, dynamic loop
bounds, multi-component swizzle writes and conditional `?:` expressions are
not implemented. Use `if`/`else` for lazy conditional evaluation. Return a
struct to carry multiple results from a helper.

Numeric edge cases, constant-expression legality and derivative uniformity
also follow the target shader language and device validator. This frontend
does not promise CPU word arithmetic, bit-exact floating point across APIs or
identical handling of undefined operations. GLSL/WGSL target specifications:
[GLSL 4.60](https://registry.khronos.org/OpenGL/specs/gl/GLSLangSpec.4.60.pdf)
and [WGSL](https://www.w3.org/TR/WGSL/).

## Flexscript pipeline calls

[GPU functions in Flexscript](flex-pipelines.md) describes how to select
typed vertex, fragment and compute functions directly from a `.flex` program
and bind their resources through the native renderer.
