import "frame.flex";

// Shared by the retained renderer and engine_pipeline materials. RGB is
// linear here. Both presenters supply epFrame, epEmitters, epLampVisibility,
// epProbe and epShadow from the scene. The packed layout matches en_uniform
// and en_emitter, including the two half-axes of each rectangular source.
struct EngineEmitters {
    p0: vec4f, c0: vec4f, p1: vec4f, c1: vec4f,
    p2: vec4f, c2: vec4f, p3: vec4f, c3: vec4f,
    u0: vec4f, v0: vec4f, u1: vec4f, v1: vec4f,
    u2: vec4f, v2: vec4f, u3: vec4f, v3: vec4f,
    grid: vec4f, gather: vec4f
}
struct EngineRig { view: EngineFrame, lamps: EngineEmitters }

// Work in shadow texels. The orthographic light volume has equal
// extents on all three axes. Extrapolate the receiving triangle to
// each texel centre before comparing, even on sloped receivers.
fn epGap(pos: vec3f, grad: vec2f, offset: vec2f) -> f32 {
    let centre = floor(pos.xy + offset) + vec2f(0.5)
    let st = centre / epFrame().settings.y
    if st.x < 0.0 or st.y < 0.0 or st.x > 1.0 or st.y > 1.0 { return 0.0 }
    let enc = sample_level(epShadow, st, 0.0).xy
    let depth = (enc.x + enc.y / 255.0) * epFrame().settings.y
    return pos.z + dot(grad, centre - pos.xy) - depth
}
fn epSpiral(d: vec2f) -> vec2f {
    return vec2f(-0.73736888 * d.x - 0.67549029 * d.y, 0.67549029 * d.x - 0.73736888 * d.y)
}
fn epVisibility(p: vec3f, dx: vec3f, dy: vec3f, slope: f32) -> f32 {
    if epFrame().settings.y < 1.0 or slope <= 0.0 or p.z < 0.0 or p.z > 1.0 or
        p.x <= 0.0 or p.x >= 1.0 or p.y <= 0.0 or p.y >= 1.0 { return 1.0 }
    let pos = p * epFrame().settings.y
    let det = dx.x * dy.y - dx.y * dy.x
    let grad = vec2f(0.0)
    let bias = 0.35
    if abs(det) > 0.000000000001 {
        grad = vec2f(dx.z * dy.y - dy.z * dx.y, dx.x * dy.z - dy.x * dx.z) / det
        grad = clamp(grad, vec2f(-10.0), vec2f(10.0))
    } else { bias = 1.0 / max(slope, 0.08) }
    // Bilinearly interpolate visibility instead of packed depth.
    let result = 0.0
    let frac = fract(pos.xy - vec2f(0.5))
    for y in 0..2 {
        for x in 0..2 {
            let cell = vec2f(f32(x), f32(y))
            let weight = vec2f(1.0) - abs(cell - frac)
            if epGap(pos,grad,cell - vec2f(0.5)) <= bias { result += weight.x * weight.y }
        }
    }
    if epFrame().lamp.x <= 0.0 { return result }
    // A disk light produces a penumbra proportional to the distance
    // from the blockers. Bias the search toward nearby fine detail.
    let search = min(36.0, epFrame().lamp.x * pos.z)
    let sum = 0.0
    let blockers = 0.0
    let d = vec2f(1.0,0.0)
    for j in 0..12 {
        let t = f32(j) / 11.0
        let delta = epGap(pos,grad,d * (search * t * t))
        if delta > bias { sum += delta blockers += 1.0 }
        d = epSpiral(d)
    }
    if blockers == 0.0 { return result }
    let radius = min(search, epFrame().lamp.x * sum / blockers)
    if radius <= 0.6 { return result }
    let soft = 0.0
    for k in 0..24 {
        let r = sqrt((f32(k) + 0.5) / 24.0)
        if epGap(pos,grad,d * (radius * r)) <= bias { soft += 1.0 }
        d = epSpiral(d)
    }
    return mix(result,soft / 24.0,clamp(radius - 0.6,0.0,1.0))
}

fn epUnit(v: vec3f) -> vec3f {
    return v * inversesqrt(max(0.0000000001, dot(v,v)))
}

fn epAtlas(uv0: vec2f, level: f32) -> vec3f {
    let w = 512.0
    if level == 1.0 { w = 256.0 }
    if level == 2.0 { w = 128.0 }
    if level >= 3.0 { w = 64.0 }
    let origin = vec2f(max(0.0,level - 3.0) * 64.0, 512.0 - w)
    let coords = origin + vec2f(0.5) + uv0 * vec2f(w - 1.0, w * 0.5 - 1.0)
    let v = sample_level(epProbe, coords / 512.0, 0.0).xyz
    return v * v * 32.0
}

fn epLatlong(direction: vec3f) -> vec2f {
    return vec2f(fract(0.5 + atan2(direction.z, direction.x + 0.0000001) * 0.15915494 + epFrame().lamp.y),
                 acos(clamp(direction.y, -1.0, 1.0)) * 0.31830989)
}
fn epIrradiance(direction: vec3f) -> vec3f {
    if mod(epFrame().settings.w, 2.0) < 0.5 {
        return mix(vec3f(0.045, 0.033, 0.022), vec3f(0.43, 0.56, 0.76), direction.y * 0.5 + 0.5)
    }
    let st = (vec2f(256.5) + epLatlong(direction) * vec2f(63.0,31.0)) / 512.0
    let light = sample_level(epProbe, st, 0.0).xyz
    return light * light * 32.0
}
fn epEnvironment(direction: vec3f, roughness: f32) -> vec3f {
    if mod(epFrame().settings.w, 2.0) < 0.5 { return epIrradiance(direction) }
    let uv0 = epLatlong(direction)
    let lod = clamp(roughness * 7.0, 0.0, 7.0)
    return mix(epAtlas(uv0, floor(lod)), epAtlas(uv0, min(floor(lod) + 1.0, 7.0)), fract(lod))
}
// Approximate an elliptical footprint by three overlapping reflection
// lobes along the wide axis. The weights sum to one on a flat probe.
fn epGlossy(n: vec3f, eye: vec3f, r: vec3f, rough: f32, brush: vec4f) -> vec3f {
    if brush.w >= 1.0 { return epEnvironment(r,rough) }
    let width = rough * rough * (1.0 / brush.w - brush.w)
    let narrow = rough * sqrt(brush.w)
    let delta = brush.xyz * min(0.85, width)
    let a = reflect(-eye, normalize(n + delta))
    let b = reflect(-eye, normalize(n - delta))
    return epEnvironment(r,narrow) * 0.5 + (epEnvironment(a,narrow) + epEnvironment(b,narrow)) * 0.25
}

fn epSchlick(f0: vec3f, v: f32) -> vec3f {
    let x = 1.0 - clamp(v, 0.0, 1.0)
    return f0 + (vec3f(1.0) - f0) * (x * x * x * x * x)
}

// GGX normal distribution and height-correlated Smith masking.
// The light intensities include the same pi factor as Lambert diffuse.
fn epDirect(n: vec3f, eye: vec3f, l: vec3f, f0: vec3f, diffuse: vec3f, rough: f32, brush: vec4f) -> vec3f {
    let nl = clamp(dot(n, l), 0.0, 1.0)
    let nv = clamp(dot(n, eye), 0.001, 1.0)
    let h = epUnit(eye + l)
    let nh = clamp(dot(n, h), 0.0, 1.0)
    let a2 = rough * rough * rough * rough
    let d = nh * nh * (a2 - 1.0) + 1.0
    let v = nl * sqrt(nv * nv * (1.0 - a2) + a2)
    let g = nv * sqrt(nl * nl * (1.0 - a2) + a2)
    let distribution = a2 / max(0.000000001, d * d)
    if brush.w < 1.0 {
        let t = brush.xyz
        let b = cross(n,t)
        let ax = rough * rough / brush.w
        let ay = rough * rough * brush.w
        let h0 = vec3f(dot(h,t) / ax, dot(h,b) / ay, nh)
        let len = dot(h0,h0)
        distribution = 1.0 / max(0.000000001, ax * ay * len * len)
        v = nl * length(vec3f(ax * dot(eye,t), ay * dot(eye,b), nv))
        g = nv * length(vec3f(ax * dot(l,t), ay * dot(l,b), nl))
    }
    let brdf = distribution * (0.5 / max(0.00001, v + g))
    let f = epSchlick(f0, dot(eye,h))
    return (diffuse * (vec3f(1.0) - f) + f * brdf) * nl
}

// The projected solid angle of a polygon is half the signed sum of
// its oriented edge arcs on the unit sphere. atan2 stays accurate
// when the emitter subtends only a small angle at a distant point.
fn epArc(n: vec3f, a: vec3f, b: vec3f) -> f32 {
    let axis = cross(a, b)
    let s = max(length(axis), 0.0000001)
    return dot(n, axis) * (atan2(s, dot(a, b)) / s)
}
fn epProjected(n: vec3f, a: vec3f, b: vec3f, c: vec3f, d: vec3f) -> f32 {
    let sum = epArc(n,a,b) + epArc(n,b,c) + epArc(n,c,d) + epArc(n,d,a)
    return clamp(0.5 * sum, 0.0, 3.141593)
}
// GGX in half-vector space becomes a cosine density on stretching
// the tangent axes by the inverse slope widths. Approximate the
// projected panel by its four warped corners. This preserves long
// strip reflections, even at grazing angles and with brushed metals.
fn epStretch(h: vec3f, n: vec3f, alpha: f32, brush: vec4f) -> vec3f {
    let z = n * dot(h,n)
    let xy = h - z
    if brush.w < 1.0 {
        let x = brush.xyz * dot(xy,brush.xyz)
        xy = x * brush.w + (xy - x) / brush.w
    }
    return epUnit(xy + z * alpha)
}
fn epPanel(l: vec3f, d2: f32, u: vec4f, v: vec4f, n: vec3f, eye: vec3f, f0: vec3f, diffuse: vec3f, rough: f32, brush: vec4f) -> vec3f {
    if dot(cross(u.xyz,v.xyz), l) <= 0.0 { return vec3f(0.0) }
    let x = u.xyz * u.w
    let y = v.xyz * v.w
    let a = epUnit(l - x - y)
    let b = epUnit(l + x - y)
    let c = epUnit(l + x + y)
    let d = epUnit(l - x + y)
    let light = epUnit(l)
    let h = epUnit(eye + light)
    let nv = clamp(dot(n,eye),0.001,1.0)
    let nl = clamp(dot(n,light),0.0,1.0)
    let nh = clamp(dot(n,h),0.001,1.0)
    let vh = clamp(dot(eye,h),0.0,1.0)
    let alpha = rough * rough
    let a2 = alpha * alpha
    let g = nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2)
    let fresnel = epSchlick(f0,vh)
    let matte = epProjected(n,a,b,c,d)
    let gloss = epProjected(n, epStretch(eye+a,n,alpha,brush), epStretch(eye+b,n,alpha,brush),
                            epStretch(eye+c,n,alpha,brush), epStretch(eye+d,n,alpha,brush))
    let gain = 2.0 * nl * vh / max(nh * g, 0.00001)
    // The input represents total power. At long range this tends to
    // the response of the corresponding point source times foreshortening.
    return (diffuse * (vec3f(1.0) - fresnel) * matte + fresnel * (gloss * gain)) *
           (d2 / max(0.000001, 4.0 * u.w * v.w))
}

// A finite emitter broadens the GGX lobe by its apparent radius.
// The squared range window and its derivative vanish at the cutoff.
fn epBulb(world: vec3f, receiver: vec3f, p: vec4f, c: vec4f, u: vec4f, v: vec4f, n: vec3f, eye: vec3f, f0: vec3f, diffuse: vec3f, rough: f32, brush: vec4f) -> vec3f {
    if p.w <= 0.0 { return vec3f(0.0) }
    let l = p.xyz - world
    let d2 = dot(l,l)
    if d2 >= p.w * p.w { return vec3f(0.0) }
    let t = d2 / (p.w * p.w)
    let attenuation = (1.0 - t) * (1.0 - t) / (0.06 + t)
    if c.w < 0.0 and dot(cross(u.xyz,v.xyz), l) <= 0.0 { return vec3f(0.0) }
    attenuation *= epLampVisibility(world,receiver,l,abs(c.w))
    if c.w < 0.0 {
        if d2 <= 4096.0 * u.w * v.w {
            return epPanel(l,d2,u,v,n,eye,f0,diffuse,rough,brush) * c.xyz * attenuation
        }
        attenuation *= max(0.0,dot(cross(u.xyz,v.xyz),epUnit(l)))
    }
    let r = min(1.0, abs(c.w) * inversesqrt(max(d2, 0.0000001)))
    let spread = min(1.0, rough * rough + 0.44 * r)
    return epDirect(n,eye,epUnit(l),f0,diffuse,sqrt(spread),brush) * c.xyz * attenuation
}
fn epLocalLight(world: vec3f, receiver: vec3f, n: vec3f, eye: vec3f, f0: vec3f, diffuse: vec3f, rough: f32, brush: vec4f) -> vec3f {
    // Keep one copy of the solid-angle integral in the loop body.
    // These choices depend only on the light index, never on a pixel.
    let lights = epEmitters()
    let local = vec3f(0.0)
    for i in 0..4 {
        let p = lights.p0
        let c = lights.c0
        let u = lights.u0
        let v = lights.v0
        if i == 1 { p = lights.p1 c = lights.c1 u = lights.u1 v = lights.v1 }
        if i == 2 { p = lights.p2 c = lights.c2 u = lights.u2 v = lights.v2 }
        if i == 3 { p = lights.p3 c = lights.c3 u = lights.u3 v = lights.v3 }
        local += epBulb(world,receiver,p,c,u,v,n,eye,f0,diffuse,rough,brush)
    }
    return local
}

// finish = emission (negative for thin transmission), clearcoat and
// filtered normal variance. The split-sum fit uses perceptual roughness.
fn epSurface(world: vec3f, receiver: vec3f, n: vec3f, eye: vec3f,
             albedo: vec3f, metal: f32, rough: f32, brush: vec4f,
             key: vec3f, ambient: f32, ao: f32, env: vec3f, finish: vec3f) -> vec3f {
    let frame = epFrame()
    let nv = clamp(dot(n, eye), 0.0, 1.0)
    let keyRough = sqrt(min(1.0, rough * rough + 0.44 * frame.lamp.x))
    let thin = max(0.0, -finish.x)
    let solar = dot(n, frame.sun.xyz)
    let plain = vec4f(0.0,0.0,0.0,1.0)
    let r = reflect(-eye,n)
    let f0 = mix(vec3f(0.04), albedo, metal)
    let diffuse = albedo * (1.0 - metal)
    let f = epSchlick(f0, nv)
    // Split-sum fit for the integrated GGX specular factor.
    let t = vec4f(-1.0, -0.0275, -0.572, 0.022) * rough + vec4f(1.0, 0.0425, 1.04, -0.04)
    let a = min(t.x * t.x, exp(-6.43 * nv)) * t.x + t.y
    let dfg = vec2f(-1.04, 1.04) * a + t.zw
    let specular = f0 * dfg.x + vec3f(dfg.y)
    let surface = epDirect(n,eye,frame.sun.xyz,f0,diffuse,keyRough,brush) * key
    let sky = epIrradiance(n)
    // Return the lost single-scatter energy of a rough conductor to
    // the wider indirect lobe. Favg is the cosine-weighted Fresnel mean.
    let lost = clamp(1.0 - dfg.x - dfg.y, 0.0, 0.999)
    let avg = f0 + (vec3f(1.0) - f0) * 0.047619
    let multi = specular * (avg * lost) / (vec3f(1.0) - avg * lost)
    surface += (diffuse * (vec3f(1.0) - f) + multi) * sky * ambient * ao
    surface += env * specular * (ambient * 1.95 * ao)
    surface += epLocalLight(world,receiver,n,eye,f0,diffuse,rough,brush)
    if thin > 0.0 {
        let back = key * max(0.0,-solar) + epIrradiance(-n) * (ambient * ao)
        surface = mix(surface, diffuse * back, thin)
    } else {
        surface = surface * max(0.0, 1.0 - finish.x) + albedo * finish.x
    }
    let coat = finish.y
    if coat > 0.0 {
        let fc = epSchlick(vec3f(0.04),nv).x
        let varnish = epEnvironment(r,sqrt(0.018 + finish.z)) * fc * ambient * 1.6
        let coatRough = sqrt(0.0169 + 0.44 * frame.lamp.x)
        varnish += epDirect(n,eye,frame.sun.xyz,vec3f(0.04),vec3f(0.0),coatRough,plain) * key
        varnish += epLocalLight(world,receiver,n,eye,vec3f(0.04),vec3f(0.0),sqrt(0.0169 + finish.z),plain)
        surface = surface * (1.0 - coat * fc) + varnish * coat
    }
    return surface
}

fn epTone(linear: vec3f, exposure: f32) -> vec3f {
    let x = max(vec3f(0.0), linear * exposure)
    let top = x * (2.51 * x + vec3f(0.03))
    let bottom = x * (2.43 * x + vec3f(0.59)) + vec3f(0.14)
    return pow(clamp(top / bottom, vec3f(0.0), vec3f(1.0)), vec3f(0.45454545))
}

fn epWrap(u: f32, mode: f32) -> f32 {
    if mode > 1.5 { return 1.0 - abs(fract(u * 0.5) * 2.0 - 1.0) }
    if mode > 0.5 { return fract(u) }
    return clamp(u, 0.0, 1.0)
}

// Derive the tangent frame from position and UV gradients. The signed
// determinant handles mirrored islands and either framebuffer origin.
fn epPerturb(n: vec3f, px: vec3f, py: vec3f, tx: vec2f, ty: vec2f, map: vec3f) -> vec3f {
    let det = tx.x * ty.y - tx.y * ty.x
    if abs(det) < 0.000000000001 { return n }
    let t = (px * ty.y - py * tx.y) / det
    let b = (py * tx.x - px * ty.x) / det
    t = epUnit(t - n * dot(t, n))
    let side = cross(n, t)
    if dot(side, b) < 0.0 { side = -side }
    return epUnit(t * map.x + side * map.y + n * max(0.001, map.z))
}
// Major roughness direction and the aspect of the GGX ellipse.
// Degenerate UVs retain the isotropic response.
fn epGrain(n: vec3f, px: vec3f, py: vec3f, tx: vec2f, ty: vec2f, code: f32) -> vec4f {
    let plain = vec4f(0.0,0.0,0.0,1.0)
    if code <= 0.0 or abs(tx.x * ty.y - tx.y * ty.x) < 0.000000000001 { return plain }
    let tangent = px * ty.y - py * tx.y
    let strength = code
    if code > 1000.0 {
        tangent = py * tx.x - px * ty.x
        strength = code - 1000.0
    }
    tangent = tangent - n * dot(tangent,n)
    if dot(tangent,tangent) < 0.000000000000000001 { return plain }
    return vec4f(normalize(tangent), sqrt(1.0 - 0.0009 * strength))
}
