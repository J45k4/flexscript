# GPU functions in Flexscript

A pipeline call assigns roles to typed functions in a normal `.flex` program.
The CPU calls the renderer, and the typed functions execute on the GPU.
See the [complete headless example](../examples/pipelines/main.flex). It
advances three vertices under gravity and draws two materials from the same
buffer. Readback checks both the computed velocity and the framebuffer.

Build and run from the repository root with a local bootstrap compiler.

```sh
build/flexscript-head compiler/main.flex -o build/flexscript-pipelines
build/flexscript-pipelines examples/pipelines/main.flex -o build/pipeline-example
FLEX_RENDER_BACKEND=gl build/pipeline-example
```

The example exits with zero on success. Run the compiler checks with
`build/flexscript-pipelines scripts/test-pipelines.flex -o build/test-pipelines`
and `build/test-pipelines build/flexscript-pipelines`.

## Retained engine passes

Use `engine_pipeline(scene, vertex, fragment)` to draw scene nodes with
typed Flexscript functions. This complete native example draws a gradient
using one generated triangle. Its functions also compile for the browser.

```flex
import "engine";

struct SkyPoint { position: vec4f, uv: vec2f }

fn corner(vertex_index: u32) -> SkyPoint {
    let uv = vec2f(select(0.0, 2.0, vertex_index == 1u),
                   select(0.0, 2.0, vertex_index == 2u));
    return SkyPoint(vec4f(uv*2.0 - 1.0, 0.0, 1.0), uv);
}
fn sky(p: SkyPoint) -> vec4f {
    let horizon = vec3f(0.98, 0.56, 0.36);
    return vec4f(mix(horizon, vec3f(0.12, 0.16, 0.31), p.uv.y), 1.0);
}
fn main() {
    let e = engine_create(640, 360, 8, ENGINE_AUTO);
    if !e || !engine_passes(e) {return 1;}
    let program = engine_pipeline(e, corner, sky);
    let tri = engine_geometry(e, ENGINE_GENERATED, 0, 3, 0, 0, 0, 0);
    let node = engine_drawable(e, 0, program, tri, 0, 0, 0);
    let ok = engine_flags(e, node, ENGINE_NO_CULL) && engine_render(e)
             && engine_capture(e, "sky.png");
    engine_close(e);
    return !ok;
}
```

Start a programmable scene with `engine_passes` before creating nodes.
On Wasm, create all initial pipelines before calling `connectEngine`.
The compiler emits both WebGPU and WebGL 2 shaders for the browser, and
OpenGL 4.5 shaders on Linux. Only reachable typed functions and resources
enter each stage. The runtime keeps the compiled programs across frames.

Engine vertex functions use clip depth from `-w` to `w`. WebGPU emission
converts it to `0` through `w`. Window coordinates and render-target image
origins differ by API. `origin_top_left()` is true for WebGPU. A fragment
function can also return a record with `color: vec4f` followed by `depth: f32`
to write its own depth in the interval `[0,1]`.

`Uniform<T>` and `Texture2D` parameters use separate block and image
tables. Each starts at slot zero, with vertex parameters first. A resource
shared between stages or accessed by a helper can be declared at module
scope. Use distinct slots within each table. Explicit bindings do not
advance the parameter counters.

```flex
uniform lights: array<vec4f, 4> binding(0);
texture surfaceMap binding(0);
struct Draw { variant: vec4i, transform: mat4f }
uniform draw: Draw binding(8);

fn paint(p: SkyPoint) -> vec4f {
    return sample(surfaceMap, p.uv) * lights[draw.variant.x];
}
```

In this example, supply four colors with `engine_block(e,0,data,64)`, an
image with `engine_image` and a variant between 0 and 3. Block 8 is the
engine's per-draw state. See the [complete two-pass fixture](../tests/render/programs.flex)
and [scene API](../libs/engine/README.md#programmable-passes).

### Shading a material

Call `engine_passes(e)` once before creating any meshes or nodes. For an
ordinary opaque material use `engine_add(e,parent,mesh,material)` as usual.
To paint a luminous stripe over the same material, supply just a fragment
function. This example uses a standard UV mesh such as `engine_sphere`.

```flex
fn band(v: EngineVertex) -> vec4f {
    let light = engine_material_radiance(v);
    let stripe = 1.0 - smoothstep(0.005,0.01,abs(v.uv.y - 0.5));
    let glow = vec3f(0.05,0.8,1.3) * stripe;
    return vec4f(engine_display(light + glow),1.0);
}
fn striped(e,mesh,material) {
    let colour = engine_pipeline(e,engine_uv_vertex,band);
    let node = engine_add(e,0,mesh,material);
    if !node || !colour || !engine_surface_shader(e,node,colour) {return 0;}
    return node;
}
```

Use `engine_surface_shader(e,node,0)` to restore the stock finish. The
node keeps its material, maps and shadow caster throughout. Register
each pipeline once and share its handle across instances. See
[materials.flex](../examples/render/materials.flex) for a runnable scene.
`engine_uv_vertex` and `engine_mesh_vertex` return an `EngineVertex` with
clip `position`, world position `world` in metres, `normal`, tinted RGB
`colour` and `uv`. Use the latter vertex function for tagged RGBA geometry,
which has no UVs. If you animate a vertex, reuse its world position for
`engine_project(world)` and `engine_shadow_vertex(world)` in the two passes.

Pick a helper based on how much of the material you want to supply.

- `engine_material_radiance(v)` evaluates the node's finish and maps.
  Call it in uniform control flow because it takes screen derivatives.
- `engine_lit(world,normal,colour,roughness,metallic)` gives display RGB.
- `engine_radiance(world,normal,colour,roughness,metallic,coat,ao)`
  gives linear RGB for combining with emission, fog or other light.
  Use display RGB for the base colour. Roughness, metallic, clearcoat and
  ambient visibility are in 0 through 1. Use 1 for an unoccluded surface.
- `engine_mapped_radiance(world,axis,normal,colour,roughness,metallic,coat,ao,variance)`
  separates the geometric normal from the perturbed shading normal.
  Pass zero variance for a smooth normal field.
- `engine_anisotropic_radiance(world,normal,colour,roughness,metallic,coat,ao,grain,strength)`
  uses the brushed material response with a world-space direction such as
  the tangent of an animated lock of hair. Strength runs from 0 to 1.
  Zero strength or a direction parallel to the normal gives isotropic light.
- `engine_eye()`, `engine_sun_direction()`, `engine_sky_light(direction)`
  and `engine_shadow(world,axis)` expose the current view, direction to
  the sun, diffuse sky light and directional visibility.
- `engine_lamp_radiance(delta,n,eye,albedo,roughness,metallic,power,reach,radius)`
  adds a finite source in a shared local coordinate system. Pass a vector
  to the lamp, unit normal and direction to the viewer, **linear** albedo
  and RGB power, and distances in metres. The scene's four ordinary light
  slots are already evaluated by the surface helpers.

Use `engine_display(linear)` once after combining linear contributions.
Application blocks and images use slots 0 through 7 in their respective
tables. The engine provides `epDraw` at uniform slot 8 and reserves
uniform slot 9 and images 8 through 12 for lighting and material maps.

## Graphics

```flex
struct Vertex {
    position: vec3f,
    uv: vec2f
}
struct Surface {
    position: vec4f,
    uv: vec2f
}
fn transform(vertex: Vertex, camera: Uniform<mat4f>) -> Surface {
    return Surface(camera * vec4f(vertex.position, 1.0), vertex.uv);
}
fn shade(input: Surface, texture: Texture2D) -> vec4f {
    return sample(texture, input.uv);
}
fn make_material(device) {
    return render_pipeline(device, transform, shade);
}
```

The call returns a normal renderer material. The first vertex record maps to
mesh attributes in field order, starting at location zero. Plain numeric vertex
parameters also consume attributes. Use `vertex_index: u32` and
`instance_index: u32` for the hardware indices. A vertex result can be a
clip-space `vec4f` or a record containing `position: vec4f`. Other fields
become interpolated varyings in declaration order. Integers use flat interpolation.

Use that same record as the first fragment parameter. Its `position` is the
fragment's window coordinate. A standalone first `vec4f` also receives this
coordinate. A constant fragment function can omit inputs. Return a `vec4f`
for color attachment zero.

Resources receive consecutive bindings in parameter order, vertex first,
then fragment. A texture reserves two slots. In this example the camera uses
block 0 and the image uses texture unit 1. Bind them before drawing.

```flex
render_pipeline_uniform(material, 0, camera_matrix, 64);
render_pipeline_texture(material, 1, image);
render_mesh_draw(mesh, material, 0, 0, count);
```

Use `Uniform<T>` for explicit uniform blocks. The texture helper binds 2D
textures. `Texture3D` and `TextureCube` use the renderer's explicit target
API. Uniform data follows [shader layout rules](shaders.md). Pad a scalar
block to 16 bytes and upload numeric values in their actual 32-bit format.

## Compute

```flex
fn update(id: vec3u, values: Buffer<f32>, factor: f32) {
    if id.x < array_length(values) {
        values[id.x] *= factor;
    }
}
fn run_step(device, data_buffer, factor_buffer, count) {
    let kernel = compute_pipeline(device, update, 128);
    if !kernel { return 0; }
    render_compute_buffer(device, kernel, 0, data_buffer);
    render_compute_uniform(device, kernel, 1, factor_buffer);
    return render_compute_dispatch(device, kernel, (count + 127) / 128, 1, 1);
}
```

Create the program once and reuse it across frames. The first ordinary compute
parameter is the global invocation ID. `Buffer<T>` is read/write and
`ReadBuffer<T>` is read-only. Elements may be `i32`, `u32`, `f32` or a
host-shareable struct. Other value parameters become uniforms. The call takes
one to three literal workgroup dimensions with a product of at most 256.
Dispatch counts are workgroups. Guard partial workgroups in the kernel.
Bindings are context state, so rebind before switching workloads. Dispatch
issues a memory barrier for subsequent storage, vertex, index, indirect,
uniform and buffer-readback use. Close a compute program early with
`render_delete(device, 1, kernel)` or let device teardown release it.

## Compilation boundaries

- Use direct function names at the call site. The compiler specializes the
  reachable typed helpers, checks the stage interface and embeds GLSL for
  native OpenGL 4.5. Wasm engine pipelines carry GLSL ES 3.00 and WGSL.
  The driver compiles the embedded text at pipeline creation.
  The compiler does not need external shader files or a shader generation step.
- Typed functions use the [shader arithmetic and control-flow subset](shaders.md).
  Typed helpers can be imported from other `.flex` modules. A no-argument GPU
  function needs an explicit return type, including `-> void`. Use typed
  parameters for other GPU functions. Untyped CPU functions keep word semantics.
  CPU calls into typed helpers, GPU calls into CPU functions, dynamic function
  values and recursion are unsupported.
- The compiler validates each instantiated GPU call graph. Unused typed bodies
  are scanned for syntax boundaries only. Structs used by other structs must
  be declared first. Limits are 512 typed declarations and 512 distinct stage
  specializations per compilation, plus the shader frontend's per-stage limits.
- Existing standalone SetaScript shader targets remain available for WGSL,
  WebGL2 and explicitly declared interfaces.
