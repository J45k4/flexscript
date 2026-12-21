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
  native OpenGL 4.5. The driver compiles the embedded text at pipeline creation.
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
