import "../../libs/render.flex";

// Compute writes this vertex buffer directly. One particle per vertex.
struct Particle {
    position: vec2f,
    velocity: vec2f
}

struct Surface {
    position: vec4f,
    tint: vec3f
}

fn integrate(id: vec3u, particles: Buffer<Particle>, dt: f32) {
    let i = id.x;
    if i >= array_length(particles) { return; }
    particles[i].velocity.y -= 9.81 * dt;
    particles[i].position += particles[i].velocity * dt;
}

fn transform(vertex: Particle, tint: Uniform<vec4f>) -> Surface {
    return Surface(vec4f(vertex.position, 0.0, 1.0), tint.rgb);
}

fn shade(input: Surface) -> vec4f {
    return vec4f(expose(input.tint), 1.0);
}

fn expose(rgb: vec3f) -> vec3f {
    return rgb * 0.5;
}

fn textured(input: Surface, texture: Texture2D) -> vec4f {
    let uv = input.position.xy / 128.0;
    return sample(texture, uv) * vec4f(input.tint, 1.0);
}

fn main() {
    let d = render_open_headless(128, 128, 1);
    if !d { return 1; }
    let material = render_pipeline(d, transform, shade);
    let kernel = compute_pipeline(d, integrate, 128);
    if !material || !kernel { return 2; }

    let layout = gui__zero(alloc(96), 96);
    store64(layout + 8, 2); store64(layout + 16, 0x1406);
    store64(layout + 48, 1); store64(layout + 56, 2);
    store64(layout + 64, 0x1406); store64(layout + 80, 8);
    let mesh = render_mesh(d, 16, layout, 2);
    let data = gui__zero(alloc(48), 48);
    render_float(data, -8, 10); render_float(data + 4, -4, 10);
    render_float(data + 16, 8, 10); render_float(data + 20, -4, 10);
    render_float(data + 36, 8, 10);
    if !mesh || !render_mesh_upload(mesh, data, 3, 0x88e8) { return 3; }

    let step = gui__zero(alloc(16), 16);
    render_float(step, 1, 10);
    let uniform = render_buffer(d);
    if !render_upload(d, uniform, 0x8a11, 16, step, 0x88e4) { return 4; }
    let vertices = render_mesh_buffer(mesh);
    if !render_compute_buffer(d, kernel, 0, vertices) ||
       !render_compute_uniform(d, kernel, 1, uniform) ||
       !render_compute_dispatch(d, kernel, 1, 1, 1) { return 5; }

    let tint = alloc(16);
    render_float(tint, 1, 1); render_float(tint + 4, 1, 2);
    render_float(tint + 8, 1, 4); render_float(tint + 12, 1, 1);
    let target = render_color_target(d, 128, 128);
    if !target || !render_begin(d, target, 128, 128) ||
       !render_pipeline_uniform(material, 0, tint, 16) ||
       !render_mesh_draw(mesh, material, 0, 0, 3) { return 6; }

    // Only the test reads back. No CPU copy between compute and draw.
    render_gl(d, "glGetNamedBufferSubData", vertices, 0, 48, data, 0, 0);
    let speed = render_load_f32(data + 12, 1000);
    if speed < -982 || speed > -980 { return 7; }
    let rgb = alloc(3);
    if !render_read_rgb8(d, 64, 64, 1, 1, rgb, 3) { return 8; }
    if load8(rgb) < 127 || load8(rgb) > 128 || load8(rgb + 1) != 64 || load8(rgb + 2) != 32 { return 9; }
    // A second material reuses transform and reads a texture at binding 1.
    let variant = render_pipeline(d, transform, textured);
    let texel = alloc(4);
    gui__put32(texel, 0xff00ff00);
    let green = render_texture_2d(d, 1, 1, 4, texel, 4, 0, 0, 0);
    if !variant || !green || !render_begin(d, target, 128, 128) ||
       !render_pipeline_uniform(variant, 0, tint, 16) ||
       !render_pipeline_texture(variant, 1, green) ||
       !render_mesh_draw(mesh, variant, 0, 0, 3) { return 11; }
    if !render_read_rgb8(d, 64, 64, 1, 1, rgb, 3) || load8(rgb) != 0 ||
       load8(rgb + 1) < 127 || load8(rgb + 1) > 128 || load8(rgb + 2) != 0 { return 12; }
    if render_gl(d, "glGetError", 0, 0, 0, 0, 0, 0) { return 10; }
    render_close(d);
    return 0;
}
