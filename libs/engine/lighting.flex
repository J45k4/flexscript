// The same BRDF, sky atlas, area lights, soft shadow filter and display
// transform as engine-fragment.seta. The scheduler binds these resources
// separately from the eight application blocks and images.
import "../render/shaders/surface.flex";

uniform epLighting: EngineRig binding(9);
texture epProbe binding(8);
texture epShadow binding(9);
texture epBaseMap binding(10);
texture epNormalMap binding(11);
texture epOrmMap binding(12);

fn epFrame() -> EngineFrame { return epLighting.view; }
fn epEmitters() -> EngineEmitters { return epLighting.lamps; }
// Arbitrary vertex programs have no CPU volume for tracing local emitters.
fn epLampVisibility(point: vec3f, n: vec3f, l: vec3f, radius: f32) -> f32 { return 1.0; }

fn engine_eye() -> vec3f { return epLighting.view.eye.xyz; }
fn engine_sun_direction() -> vec3f { return epLighting.view.sun.xyz; }
fn engine_sky_light(direction: vec3f) -> vec3f {
    return epIrradiance(epUnit(direction)) * epLighting.view.sun.w;
}
fn engine_project(world: vec3f) -> vec4f {
    let v = epLighting.view;
    let clip = v.camera * vec4f(world - v.pan.xyz, 1.0);
    if v.screen.z == 1.0 {
        clip.z = v.screen.w * (2.0 * (clip.w - v.pan.w) / (v.forward.w - v.pan.w) - 1.0);
        clip.w = v.screen.w;
    }
    return clip;
}

// Shadow-only vertex programs can share the exact same skinning, wind or
// displacement helper as their colour pass. Clip conversion is automatic.
struct EngineDepth { position: vec4f, depth: f32 }
fn engine_shadow_vertex(world: vec3f) -> EngineDepth {
    let q = epLighting.view.lightCamera * vec4f(world, 1.0);
    return EngineDepth(q, q.z * 0.5 + 0.5);
}
fn engine_shadow_depth(v: EngineDepth) -> vec4f {
    let z = clamp(v.depth, 0.0, 1.0) * 255.0;
    return vec4f(floor(z) / 255.0, fract(z), 0.0, 1.0);
}
// Analytic plane slope for an equal-axis orthographic light volume. No
// screen derivatives, so a custom material can branch before shading.
fn engine_shadow(world: vec3f, receiver: vec3f) -> f32 {
    if epLighting.view.settings.y < 1.0 { return 1.0; }
    let sun = engine_sun_direction();
    let m = epLighting.view.lightCamera;
    let p = (m * vec4f(world, 1.0)).xyz * 0.5 + vec3f(0.5);
    let axis = (m * vec4f(receiver, 0.0)).xyz;
    if origin_top_left() { p.y = 1.0 - p.y; axis.y = -axis.y; }
    let dx = vec3f(axis.z,0.0,-axis.x);
    let dy = vec3f(0.0,axis.z,-axis.y);
    let visibility = epVisibility(p, dx, dy, abs(dot(receiver,sun)));
    if epLighting.lamps.grid.x > 0.0 {
        // A moving crop must not draw a hard line across a large ground
        // plane. Leave the automatic whole-scene fit unchanged.
        let edge = abs(p-vec3f(0.5));
        visibility = mix(visibility,1.0,smoothstep(0.425,0.5,max(edge.x,max(edge.y,edge.z))));
    }
    return visibility;
}
fn engine_display(linear: vec3f) -> vec3f {
    return epTone(linear, epLighting.view.settings.z);
}

fn epShade(world: vec3f, axis: vec3f, normal: vec3f, colour: vec3f, finish: vec4f,
           ao: f32, variance: f32, brush: vec4f) -> vec3f {
    let frame = epLighting.view;
    let eye = epUnit(frame.eye.xyz - world);
    if frame.screen.z > 0.0 { eye = -frame.forward.xyz; }
    let receiver = epUnit(axis);
    let n = epUnit(normal);
    if dot(receiver,eye) < 0.0 { receiver = -receiver; n = -n; }
    // A bump on the visible side can point behind the eye at grazing
    // angles. Keep its reflection continuous across the horizon.
    n = epUnit(n + eye * max(0.0,0.001 - dot(n,eye)));
    let spread = clamp(variance,0.0,0.43);
    let r = clamp(sqrt(finish.y*finish.y + spread),0.09,1.0);
    let albedo = pow(max(colour,vec3f(0.0)),vec3f(2.2));
    let key = frame.power.xyz * (engine_shadow(world,receiver) * frame.power.w);
    let env = epGlossy(n,eye,reflect(-eye,n),r,brush);
    return epSurface(world,receiver,n,eye,albedo,clamp(finish.z,0.0,1.0),r,
                     brush,key,frame.sun.w,clamp(ao,0.0,1.0),env,
                     vec3f(finish.x,clamp(finish.w,0.0,1.0),spread));
}
// Display-space base colour, perceptual roughness, metallic, clearcoat
// and occlusion in [0,1]. Return linear light so a game can add emission,
// modify the reflection, or apply its own atmosphere before display.
fn engine_mapped_radiance(world: vec3f, axis: vec3f, normal: vec3f, colour: vec3f, roughness: f32,
                          metallic: f32, coat: f32, ao: f32, variance: f32) -> vec3f {
    return epShade(world,axis,normal,colour,vec4f(0.0,roughness,metallic,coat),ao,variance,
                   vec4f(0.0,0.0,0.0,1.0));
}
fn engine_radiance(world: vec3f, normal: vec3f, colour: vec3f, roughness: f32,
                   metallic: f32, coat: f32, ao: f32) -> vec3f {
    return engine_mapped_radiance(world,normal,normal,colour,roughness,metallic,coat,ao,0.0);
}
// Same light, environment and shadow evaluation as a brushed mesh, with an
// explicit world-space grain for procedural fibres, fur and animated cloth.
fn engine_anisotropic_radiance(world: vec3f, normal: vec3f, colour: vec3f, roughness: f32,
                               metallic: f32, coat: f32, ao: f32, grain: vec3f, strength: f32) -> vec3f {
    let n=epUnit(normal);
    let tangent=grain-n*dot(n,grain);
    let brush=vec4f(0.0,0.0,0.0,1.0);
    if dot(tangent,tangent)>0.00000001 {
        brush=vec4f(normalize(tangent),sqrt(1.0-0.9*clamp(strength,0.0,1.0)));
    }
    return epShade(world,n,n,colour,vec4f(0.0,roughness,metallic,coat),ao,0.0,brush);
}
fn engine_lit(world: vec3f, normal: vec3f, colour: vec3f, roughness: f32, metallic: f32) -> vec3f {
    return engine_display(engine_radiance(world,normal,colour,roughness,metallic,0.0,1.0));
}

// For repeated fixtures (for example one lamp per window), evaluate one
// additional finite light in the material's own space. The caller can
// accumulate several contributions in linear space before engine_display.
fn engine_lamp_radiance(delta: vec3f, n: vec3f, eye: vec3f, albedo: vec3f,
                        roughness: f32, metallic: f32, power: vec3f, reach: f32, radius: f32) -> vec3f {
    let f0 = mix(vec3f(0.04),albedo,metallic);
    let plain = vec4f(0.0,0.0,0.0,1.0);
    return epBulb(vec3f(0.0),n,vec4f(delta,reach),vec4f(power,radius),plain,plain,
                  n,eye,f0,albedo*(1.0-metallic),clamp(roughness,0.09,1.0),plain);
}

// One surface interface for engine_mesh primitives and tagged vertex
// colours. The engine_vertex layout keeps both texture coordinates.
struct EngineDraw { variant: vec4i, transform: mat4f, paint: vec4f, finish: vec4f }
uniform epDraw: EngineDraw binding(8);
struct EngineVertex { position: vec4f, world: vec3f, normal: vec3f, colour: vec3f, uv: vec2f }
fn epVertex(point: vec3f, axis: vec3f, colour: vec3f, uv: vec2f) -> EngineVertex {
    let world = (epDraw.transform * vec4f(point,1.0)).xyz;
    let n = (epDraw.transform * vec4f(axis,0.0)).xyz;
    return EngineVertex(engine_project(world),world,n,colour * epDraw.paint.rgb,uv);
}
fn engine_mesh_vertex(point: vec3f, axis: vec3f, tint: vec4f, tag: f32) -> EngineVertex {
    return epVertex(point,axis,tint.rgb,vec2f(0.0));
}
fn engine_uv_vertex(point: vec3f, axis: vec3f, uv: vec2f) -> EngineVertex {
    return epVertex(point,axis,vec3f(1.0),uv);
}
fn engine_mesh_shadow(point: vec3f) -> EngineDepth {
    return engine_shadow_vertex((epDraw.transform * vec4f(point,1.0)).xyz);
}
// A custom fragment can use the complete stock material, including its
// per-object maps, and add an effect before the display transform.
fn engine_material_radiance(v: EngineVertex) -> vec3f {
    let m = epDraw.finish;
    let axis = epUnit(v.normal);
    let dx = dpdx(axis);
    let dy = dpdy(axis);
    let px = dpdx(v.world);
    let py = dpdy(v.world);
    let tx = dpdx(v.uv);
    let ty = dpdy(v.uv);
    let variance = min(0.18, 0.25 * (dot(dx,dx) + dot(dy,dy)));
    let flags = floor(m.y * 0.5 + 0.125);
    let wrap = floor(flags * 0.125);
    let uv = vec2f(epWrap(v.uv.x,mod(wrap,4.0)),epWrap(v.uv.y,floor(wrap*0.25)));
    let dye = v.colour;
    if epDraw.variant.y != 0 { dye *= sample_grad(epBaseMap,uv,tx,ty).rgb; }
    let n = axis;
    if mod(flags,2.0) > 0.5 {
        let map = sample_grad(epNormalMap,uv,tx,ty).rgb * 2.0 - vec3f(1.0);
        variance += clamp(1.0 - length(map),0.0,0.25);
        n = epPerturb(n,px,py,tx,ty,map);
    }
    let factors = vec3f(1.0);
    if mod(flags,4.0) >= 2.0 { factors = sample_grad(epOrmMap,uv,tx,ty).rgb; }
    let code = floor(m.w * 0.5 + 0.125);
    let brush = epGrain(n,px,py,tx,ty,code);
    let finish = vec4f(m.x,clamp(m.y-2.0*flags,0.0,1.0)*factors.y,m.z*factors.z,m.w-2.0*code);
    return epShade(v.world,axis,n,dye,finish,factors.x,variance,brush);
}
fn engine_mesh_fragment(v: EngineVertex) -> vec4f {
    return vec4f(engine_display(engine_material_radiance(v)),1.0);
}
