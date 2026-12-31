// Retained WebGPU renderer. All lengths are metres. The camera, lighting,
// material and history formats match rays.comp. A film has a separate
// scene tree, full meshes, a tiled sensor and no preview history.
struct Frame {
    eye: vec4f, right: vec4f, up: vec4f, forward: vec4f,
    lastEye: vec4f, lastRight: vec4f, lastUp: vec4f, lastForward: vec4f,
    sun: vec4f, power: vec4f, environment: vec4f, clear: vec4f, fog: vec4f,
    frame: vec4u,   // width, height, sequence, sample count
    options: vec4u, // atlas, history mode (0..2) or film depth (3,5), lamps, packed ray grid
    lens: vec4f,    // sample jitter, film aperture and focus
    lamps: array<vec4f,8>, panels: array<vec4f,8>,
    tile: vec4u, crop: vec4u,
}
struct Node { lo: vec3f, leaf: u32, hi: vec3f, escape: u32 }
struct Instance {
    x: vec4f, y: vec4f, z: vec4f,
    root: u32, mask: u32, invScale2: f32, pad: u32,
    surface: vec4u, maps: vec4u, finish: vec4f, mirror: vec4f,
}
@group(0) @binding(0) var<uniform> u: Frame;
@group(0) @binding(1) var<storage,read> words: array<u32>;
@group(0) @binding(2) var<storage,read> bottom: array<Node>;
@group(0) @binding(3) var<storage,read> top: array<Node>;
@group(0) @binding(4) var<storage,read> objects: array<Instance>;
@group(0) @binding(5) var<storage,read_write> cells: array<vec4u>;
@group(0) @binding(6) var outputImage: texture_storage_2d<rgba8unorm,write>;
override stepSize: u32 = 1u;
override blendLayers: bool = true;
const TAU = 6.28318530718;
fn unit(v: vec3f) -> vec3f { return v * inverseSqrt(max(dot(v,v),1e-24)); }
fn direction(pixel: vec2f) -> vec3f {
    let d = (pixel-.5*vec2f(u.frame.xy))*vec2f(2,-2)/(f32(u.frame.y)*u.eye.w);
    return u.forward.xyz + u.right.xyz*d.x + u.up.xyz*d.y;
}
fn octFold(v: vec2f) -> vec2f {
    return (1.-abs(v.yx))*select(vec2f(-1),vec2f(1),v>=vec2f(0));
}
fn guideNormal(n: vec3f) -> u32 {
    let p=n.xy/max(1e-8,dot(abs(n),vec3f(1)));
    return pack4x8snorm(vec4f(select(p,octFold(p),n.z<0.),0,0));
}
fn unpackNormal(packed: u32) -> vec3f {
    let p=unpack4x8snorm(packed).xy;
    let z=1.-dot(abs(p),vec2f(1));
    return unit(vec3f(select(p,octFold(p),z<0.),z));
}
fn factor(packed: u32) -> vec3f {
    let a=unpack4x8unorm(packed).rgb;
    return a*a;
}
// Six half-float lighting channels and 30 bits of square-root encoded
// sun visibility, including the tint used for adaptive reconstruction.
fn encodeLight(key: vec3f, visible: vec3f, fill: vec3f) -> vec4u {
    let v=vec3u(sqrt(saturate(visible))*1023.+.5);
    return vec4u(pack2x16float(key.rg),pack2x16float(vec2f(key.b,fill.b)),
                 pack2x16float(fill.rg),v.x|(v.y<<10)|(v.z<<20));
}
fn readVisibility(v: vec4u) -> vec3f {
    let w=vec3f(vec3u(v.w,v.w>>10,v.w>>20)&vec3u(1023u))*(1./1023.);
    return w*w;
}
fn readFill(v: vec4u) -> vec3f {
    return vec3f(unpack2x16float(v.z),unpack2x16float(v.y).y);
}
fn readKey(v: vec4u) -> vec3f { return vec3f(unpack2x16float(v.x),unpack2x16float(v.y).x); }
fn hash(seed: u32) -> u32 {
    var x=seed;
    x^=x>>16; x*=0x7feb352du; x^=x>>15; x*=0x846ca68bu; return x^(x>>16);
}
// Independent low-discrepancy dimensions for lens, sun and scattering.
fn sample2(pixel: u32, stream: u32) -> vec2f {
    let n=u.frame.z+1u;
    let bits=vec2u(hash(pixel+stream*7919u),hash(pixel+stream*12721u));
    if u.options.y<3u {
        return vec2f(bits+vec2u(reverseBits(n),n*0x9e3779b9u))*(1./4294967296.);
    }
    var delta=vec2f(.754877666,.569840296);
    if stream==19u { delta=vec2f(.414213562,.732050808); }
    else if stream==3u { delta=vec2f(.236067978,.645751311); }
    else if stream==4u { delta=vec2f(.316624790,.605551275); }
    else if stream>=5u { delta=fract(vec2f(.330127019,.618033989)*f32(stream)+vec2f(.14159265,.71828183)); }
    return fract(vec2f(bits)*(1./4294967296.)+f32(n)*delta);
}
fn tangent(n: vec3f) -> vec3f {
    return unit(cross(select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.96),n));
}
fn disk(r: vec2f) -> vec2f { return sqrt(r.x)*vec2f(cos(TAU*r.y),sin(TAU*r.y)); }
fn cone(n: vec3f, radius: f32, r: vec2f) -> vec3f {
    let t=tangent(n); let xy=radius*disk(r);
    return unit(n+t*xy.x+cross(n,t)*xy.y);
}
fn triple(p: u32) -> vec3f { return bitcast<vec3f>(vec3u(words[p],words[p+1],words[p+2])); }
fn uv(p: u32) -> vec2f { return bitcast<vec2f>(vec2u(words[p+6],words[p+7])); }
fn uvAt(p: u32, w: vec3f) -> vec2f { return uv(p)*w.x+uv(p+8)*w.y+uv(p+16)*w.z; }
fn wrap(t: f32, mode: u32) -> f32 {
    if mode==1u { return fract(t); }
    if mode==2u { return 1.-abs(2.*fract(t*.5)-1.); }
    return clamp(t,0.,1.);
}
// Four bilinear taps, including opposite sides of a repeat seam. The
// WebGPU array contains maps of arbitrary sizes and a prefiltered sky.
fn texel(t: u32, coord: vec2f, mode: u32) -> vec4f {
    let size=vec2i(i32(words[t]),i32(words[t+1]));
    let st=vec2f(wrap(coord.x,mode&3u),wrap(coord.y,mode>>2))*vec2f(size)-.5;
    var a=clamp(vec2i(floor(st)),vec2i(-1),size-1);
    var b=a+1;
    let repeatUV=vec2u(mode&3u,mode>>2)==vec2u(1);
    a=select(a,select(vec2i(0),size-1,repeatUV),a<vec2i(0));
    b=select(b,select(size-1,vec2i(0),repeatUV),b>=size);
    let above=t+2u+u32(a.y*size.x); let below=t+2u+u32(b.y*size.x);
    let f=fract(st);
    return mix(mix(unpack4x8unorm(words[above+u32(a.x)]),unpack4x8unorm(words[above+u32(b.x)]),f.x),
               mix(unpack4x8unorm(words[below+u32(a.x)]),unpack4x8unorm(words[below+u32(b.x)]),f.x),f.y);
}
fn sky(d: vec3f, level: f32, diffuse: bool) -> vec3f {
    if u.options.x==0u { return vec3f(1); }
    let st=vec2f(fract(.5+atan2(d.z,d.x+1e-8)/TAU+u.environment.x),acos(clamp(d.y,-1.,1.))*2./TAU);
    var w=max(64.,512.*exp2(-level));
    var base=vec2f(max(0.,level-3.)*64.,512.-w);
    if diffuse { w=64.; base=vec2f(256); }
    let c=texel(u.options.x,(base+.5+st*vec2f(w-1.,w*.5-1.))/512.,0u).rgb;
    return c*c*32.;
}
fn background(d: vec3f) -> vec3f {
    if u.environment.z>0. { return sky(d,round(u.environment.y),false)*u.environment.z; }
    return u.clear.rgb;
}
// Skip a shared triangle edge without moving the ray origin or changing
// the far clip. Hit distances are positive, so bit order is numeric order.
fn past(t: f32) -> f32 { return bitcast<f32>(bitcast<u32>(t)+4u); }
const maxLayers=64u;
const minThrough=1./65536.;
struct Intersection { t: f32, id: u32, vertex: u32, bary: vec3f, alpha: f32 }
fn reciprocal(d: vec3f) -> vec3f {
    return select(vec3f(-1),vec3f(1),d>=vec3f(0))/max(abs(d),vec3f(1e-25));
}
fn overlaps(box: Node, o: vec3f, inv: vec3f, lo: f32, hi: f32) -> bool {
    let a=(box.lo-o)*inv; let b=(box.hi-o)*inv;
    let entry=min(a,b); let exit=max(a,b);
    return max(max(entry.x,entry.y),max(entry.z,lo))<=min(min(exit.x,exit.y),min(exit.z,hi));
}
// Threaded BVHs. Transform each ray once per intersected instance. Keep
// its parameter in world metres by leaving the local direction unnormalised.
// The three visibility bits select camera, secondary and shadow geometry.
fn intersect(o: vec3f, d: vec3f, lo: f32, hi: f32, mask: u32, solidOnly: bool) -> Intersection {
    var hit=Intersection(hi,0u,0u,vec3f(0),0.);
    let inv=reciprocal(d);
    let end=top[0].escape;
    var i=0u;
    while i<end {
        let node=top[i];
        if !overlaps(node,o,inv,lo,hit.t) { i=node.escape; continue; }
        i++;
        let id=node.leaf;
        if id==0u || (objects[id].mask&mask)==0u { continue; }
        let x=objects[id].x; let y=objects[id].y; let z=objects[id].z;
        let local=mat3x3f(x.xyz,y.xyz,z.xyz)*objects[id].invScale2;
        let ro=local*(o-vec3f(x.w,y.w,z.w)); let rd=local*d;
        let inverse=reciprocal(rd);
        var j=objects[id].root;
        let stop=bottom[j].escape;
        while j<stop {
            let b=bottom[j];
            if !overlaps(b,ro,inverse,lo,hit.t) { j=b.escape; continue; }
            j++;
            let first=b.leaf>>3;
            let last=first+(b.leaf&7u);
            for (var k=first;k<last;k++) {
                let v=words[k]; let a=triple(v);
                let ab=triple(v+8)-a; let ac=triple(v+16)-a;
                let p=cross(rd,ac); let det=dot(ab,p);
                if abs(det)<1e-22 { continue; }
                let s=ro-a; let bx=dot(s,p)/det;
                if bx<0. || bx>1. { continue; }
                let q=cross(s,ab); let by=dot(rd,q)/det;
                if by<0. || bx+by>1. { continue; }
                let t=dot(ac,q)/det;
                if t<lo || t>=hit.t { continue; }
                let w=vec3f(1.-bx-by,bx,by);
                let material=objects[id].surface;
                var alpha=select(1.,f32(material.y>>24)/255.,blendLayers);
                if material.w!=0u {
                    let a=texel(objects[id].maps.x,uvAt(v,w),material.z).a;
                    if blendLayers && material.w==0xffffffffu { alpha*=a; }
                    else if a*255.+.001<f32(material.w) { continue; }
                }
                if alpha<=0. || (solidOnly && alpha<1.) { continue; }
                hit=Intersection(t,id,v,w,alpha);
                if mask==4u && alpha>=1. { return hit; }
            }
        }
    }
    return hit;
}
struct Hit {
    p: vec3f, ng: vec3f, n: vec3f, base: vec3f, grain: vec3f,
    rough: f32, metal: f32, coat: f32, emission: f32, thin: f32, ao: f32, aspect: f32, mirror: f32, inside: bool,
}
fn surface(o: vec3f, d: vec3f, ray: Intersection) -> Hit {
    let obj=objects[ray.id]; let p=ray.vertex; let w=ray.bary;
    let transform=transpose(mat3x3f(obj.x.xyz,obj.y.xyz,obj.z.xyz));
    var h: Hit;
    h.p=o+ray.t*d;
    let x=transform*(triple(p+8)-triple(p)); let y=transform*(triple(p+16)-triple(p));
    h.ng=unit(cross(x,y));
    h.inside=dot(h.ng,d)>0.;
    if h.inside { h.ng=-h.ng; }
    var n=unit(transform*(triple(p+3)*w.x+triple(p+11)*w.y+triple(p+19)*w.z));
    if dot(n,n)<.5 { n=h.ng; }
    if dot(n,d)>0. { n=-n; }
    let coord=uvAt(p,w); let mode=obj.surface.z;
    var tint=unpack4x8unorm(obj.surface.y).bgr;
    if obj.maps.x!=0u { tint*=texel(obj.maps.x,coord,mode).rgb; }
    h.base=pow(tint,vec3f(2.2));
    var orm=vec3f(1);
    if obj.maps.z!=0u { orm=texel(obj.maps.z,coord,mode).rgb; }
    h.ao=orm.r; h.rough=clamp(obj.finish.y*orm.g,.09,1.);
    h.metal=obj.finish.z*orm.b; h.coat=obj.finish.w;
    h.emission=max(0.,obj.finish.x); h.thin=max(0.,-obj.finish.x);
    h.mirror=select(0.,obj.mirror.y,abs(h.p.y-obj.mirror.x)<.0015 && n.y>.999);
    h.aspect=1.; h.grain=tangent(n);
    if obj.maps.y!=0u || obj.maps.w!=0u {
        let tx=uv(p+8)-uv(p); let ty=uv(p+16)-uv(p);
        let det=tx.x*ty.y-ty.x*tx.y;
        if abs(det)>1e-12 {
            var t=(x*ty.y-y*tx.y)*sign(det);
            let b=(y*tx.x-x*ty.x)*sign(det);
            t=unit(t-n*dot(n,t));
            var side=cross(n,t); if dot(side,b)<0. { side=-side; }
            if obj.maps.y!=0u {
                let bump=texel(obj.maps.y,coord,mode).xyz*2.-1.;
                n=unit(t*bump.x+side*bump.y+n*max(.001,bump.z));
            }
            if obj.maps.w!=0u {
                var brush=f32(obj.maps.w);
                if brush>1000. { t=side; brush-=1000.; }
                h.grain=unit(t-n*dot(n,t)); h.aspect=sqrt(1.-.0009*brush);
            }
        }
    }
    h.n=n;
    return h;
}

fn peak(v: vec3f) -> f32 { return max(max(v.x,v.y),v.z); }
// Linear tint is transmission per 100 mm. Solids scale actual distances
// by the ratio of optical thickness to physical thickness.
fn absorption(id: u32, depth: f32) -> vec3f {
    let tint=unpack4x8unorm(objects[id].surface.y).bgr;
    return pow(max(tint,vec3f(.001)),vec3f(22.*max(0.,depth)));
}
fn indexOf(id: u32) -> f32 {
    if id==0u { return 1.; }
    return objects[id].mirror.z;
}
fn segment(id: u32, distance: f32) -> vec3f { return absorption(id,distance*objects[id].mirror.x); }
// Innermost medium first. Retain the enclosing IOR across reflections.
fn crossMedium(m: vec4u, id: u32, inside: bool) -> vec4u {
    if !inside { return vec4u(id,m.xyz); }
    if m.x==id { return vec4u(m.yzw,0u); }
    if m.y==id { return vec4u(m.xzw,0u); }
    if m.z==id { return vec4u(m.xyw,0u); }
    return vec4u(m.xyz,0u);
}
// Exact unpolarized Fresnel and Snell's transmitted cosine. The negative
// discriminant case is total internal reflection.
fn dielectric(ci: f32, eta: f32) -> vec2f {
    if eta==1. { return vec2f(0.,ci); }
    let k=1.-eta*eta*(1.-ci*ci);
    if k<=0. { return vec2f(1.,0.); }
    let ct=sqrt(k);
    let s=(eta*ci-ct)/(eta*ci+ct); let p=(ci-eta*ct)/(ci+eta*ct);
    return vec2f(.5*(s*s+p*p),ct);
}
// Sum the incoherent internal reflections of a parallel-sided pane.
fn slab(atten: vec3f, f: f32) -> vec3f {
    return atten*(1.-f)*(1.-f)/max(vec3f(1e-7),1.-atten*atten*f*f);
}
// Direct light connects a fixed pair of points. Keep the segment straight
// and integrate interface losses and absorption without focusing caustics.
fn visibility(o: vec3f, d: vec3f, far: f32) -> vec3f {
    var through=vec3f(1); var lo=.00008; var previous=0.;
    var media=vec4u(0);
    for (var i=0u;i<=maxLayers && lo<far;i++) {
        let hit=intersect(o,d,lo,far,4u,blendLayers && i==maxLayers);
        if hit.alpha>=1. { return vec3f(0); }
        if !blendLayers || i==maxLayers { break; }
        let id=hit.id;
        let glass=id!=0u && indexOf(id)>0.;
        let solid=glass && objects[id].mirror.x>0.;
        var cosine=0.;
        if glass {
            let obj=objects[id]; let v=hit.vertex;
            let ab=triple(v+8)-triple(v); let ac=triple(v+16)-triple(v);
            let n=transpose(mat3x3f(obj.x.xyz,obj.y.xyz,obj.z.xyz))*cross(ab,ac);
            cosine=clamp(dot(unit(n),d),-1.,1.);
            if solid && cosine>0. && media.x==0u { media.x=id; }
        }
        if media.x!=0u { through*=segment(media.x,hit.t-previous); }
        if id==0u { break; }
        if glass {
            let beyond=select(media,crossMedium(media,id,cosine>0.),solid);
            let a=indexOf(media.x); let b=indexOf(select(id,beyond.x,solid));
            let f=dielectric(abs(cosine),min(a,b)/max(a,b));
            if solid { through*=1.-f.x; media=beyond; }
            else { through*=slab(absorption(id,objects[id].mirror.w/max(.0001,f.y)),f.x); }
        } else { through*=1.-hit.alpha; }
        if peak(through)<minThrough { return vec3f(0); }
        previous=hit.t; lo=past(hit.t);
    }
    return through;
}
fn origin(h: Hit, l: vec3f) -> vec3f {
    let bias=max(.00016,max(max(abs(h.p.x),abs(h.p.y)),abs(h.p.z))*1e-6);
    return h.p+select(bias,-bias,dot(h.ng,l)<0.)*h.ng;
}
fn fresnel(f: vec3f, c: f32) -> vec3f { return f+(1.-f)*pow(1.-clamp(c,0.,1.),5.); }
fn brdf(h: Hit, v: vec3f, l: vec3f, radius: f32) -> vec3f {
    let nl=dot(h.n,l);
    if nl<=0. { return -nl*h.thin*h.base; }
    let nv=max(.001,dot(h.n,v));
    let m=unit(l+v); let nh=clamp(dot(h.n,m),0.,1.);
    let a=clamp(h.rough*h.rough+.44*radius,.01,1.);
    let a2=a*a;
    var d=nh*nh*(a2-1.)+1.;
    if h.aspect<1. {
        let t=vec2f(dot(m,h.grain)*h.aspect,dot(m,cross(h.n,h.grain))/h.aspect);
        d=dot(t,t)+nh*nh*a2;
    }
    let g=nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2);
    let f=fresnel(mix(vec3f(.04),h.base,h.metal),dot(m,v));
    var value=h.base*(1.-h.metal)*(1.-f)+f*min(96.,.5*a2/max(1e-8,d*d*g));
    if h.coat>0. {
        let c=.018+.44*radius; let q=1.+nh*nh*(c*c-1.);
        let coat=h.coat*fresnel(vec3f(.04),dot(m,v)).x;
        value=value*(1.-coat)+coat*min(64.,.5*c*c/max(1e-8,q*q*g));
    }
    return value*nl*(1.-h.thin);
}
fn localLights(h: Hit, v: vec3f, pixel: u32, preview: bool) -> vec3f {
    var sum=vec3f(0);
    // In preview sample one local shadow ray in proportion to the
    // unoccluded light. The inverse selection probability retains each
    // emitter's energy. Test every lamp individually on film.
    var selected=vec3f(0); var path=vec4f(0); var total=0.;
    for (var i=0u;i<4;i++) {
        if (u.options.z&(1u<<i))==0u { continue; }
        let pos=u.lamps[i*2]; let energy=u.lamps[i*2+1];
        let a=u.panels[i*2]; let b=u.panels[i*2+1];
        var delta=pos.xyz-h.p;
        let r=sample2(pixel,7u+i);
        let panel=energy.w<0.;
        if panel { delta+=a.xyz*(a.w*(2.*r.x-1.))+b.xyz*(b.w*(2.*r.y-1.)); }
        let dist=length(delta);
        if dist>=pos.w || dist<.0005 { continue; }
        var l=delta/dist;
        let facing=select(1.,max(0.,dot(cross(a.xyz,b.xyz),l)),panel);
        let radius=min(.95,abs(energy.w)/dist);
        if !panel && radius>0. { l=cone(l,radius,r); }
        if facing<=0. || (dot(h.n,l)<=0. && h.thin==0.) { continue; }
        var d=dist/pos.w; d*=d;
        let weight=facing*(1.-d)*(1.-d)/(.06+d);
        let end=max(.0001,dist-max(0.,energy.w)-.0003);
        let value=energy.rgb*weight*brdf(h,v,l,radius);
        if preview {
            let importance=brightness(value);
            total+=importance;
            let draw=f32(hash(pixel+hash(u.frame.z*4u+i)))*(1./4294967296.);
            if importance>0. && draw*total<=importance {
                selected=value/importance;
                path=vec4f(l,end);
            }
        } else { sum+=value*visibility(origin(h,l),l,end); }
    }
    if path.w>0. { sum=selected*total*visibility(origin(h,path.xyz),path.xyz,path.w); }
    return sum;
}
struct Scatter { d: vec3f, weight: vec3f }
fn scatter(h: Hit, v: vec3f, pixel: u32) -> Scatter {
    let nv=max(0.,dot(h.n,v));
    var f=fresnel(mix(vec3f(.04),h.base,h.metal),nv);
    f=mix(f,vec3f(1),h.mirror);
    f+=h.coat*(1.-f)*fresnel(vec3f(.04),nv);
    let diffuse=h.base*(1.-h.metal)*(1.-f);
    let r=sample2(pixel,3u);
    var spec=clamp(max(max(f.r,f.g),f.b),.12,.92);
    if h.metal>.99 || h.mirror>.99 { spec=1.; }
    var weight: vec3f; var d: vec3f;
    if spec==1. || sample2(pixel,4u).x<spec {
        let a=mix(h.rough*h.rough,.002,h.mirror);
        let slope=disk(r)*a*inverseSqrt(max(.001,1.-r.x));
        let m=unit(h.n+h.grain*(slope.x/h.aspect)+cross(h.n,h.grain)*(slope.y*h.aspect));
        d=reflect(-v,m);
        if dot(h.ng,d)<=0. { return Scatter(d,vec3f(0)); }
        weight=f/spec;
    } else {
        let xy=disk(r);
        let t=tangent(h.n);
        d=h.n*sqrt(max(0.,1.-r.x))+xy.x*t+xy.y*cross(h.n,t);
        weight=diffuse/(1.-spec);
        if sample2(pixel,5u).y<h.thin { d=-d; }
    }
    return Scatter(d,weight*h.ao);
}
fn air(d: vec3f, t: f32, l: vec3f, pixel: u32) -> vec3f {
    let s=sample2(pixel,12u).x;
    let lit=visibility(u.eye.xyz+d*(s*t),l,1e6);
    let g=u.fog.y;
    let v=max(.001,1.+g*g-2.*g*dot(d,l));
    let phase=(1.-g*g)/max(.001,4.*v*sqrt(v));
    return u.power.rgb*(lit*phase*u.fog.x*t*exp(-s*u.fog.x*t));
}
fn brightness(rgb: vec3f) -> f32 { return dot(rgb,vec3f(.2126,.7152,.0722)); }
fn integrate(i: u32, n: u32, light: vec3f, guide: vec4u) {
    // Accumulate full precision radiance, second moment and albedo over
    // the same lens footprint. The first, centred ray sets the plane guide.
    let y=brightness(light);
    var sum=vec4f(light,y*y);
    var albedo=factor(guide.z);
    if u.frame.z==0u { cells[2*n+i]=guide; }
    else {
        sum+=bitcast<vec4f>(cells[i]);
        albedo+=bitcast<vec3f>(cells[n+i].xyz);
    }
    if u.frame.z+1u==u.frame.w {
        cells[2*n+i].z=pack4x8unorm(vec4f(sqrt(albedo/f32(u.frame.w)),1.));
    } else { cells[n+i]=vec4u(bitcast<vec3u>(albedo),0u); }
    cells[i]=bitcast<vec4u>(sum);
}

// A dielectric spends a layer when transmitting or totally reflecting.
// Other reflections enter the same reservoir as diffuse and glossy bounces.
// This keeps a single bounded path while retaining deterministic refraction.
fn choose(total: f32, mass: f32, seed: u32, j: u32) -> bool {
    return mass>0. && (total==mass || f32(hash((seed^0x7f4a7c15u)+hash(u.frame.z*maxLayers+j)))*(1./4294967296.)*total<mass);
}
struct Lighting { guide: vec4u, key: vec3f, visible: vec3f, fill: vec3f }
fn pathLight(start: vec3f, dir: vec3f, len: f32, pixel: u32, film: bool, limit: u32) -> Lighting {
    var result=Lighting(vec4u(0u,0u,0xffffffffu,0u),vec3f(0),vec3f(1),vec3f(0));
    var o=start; var d=dir;
    var secondary=vec3f(0); var weight=vec3f(1); var media=vec4u(0);
    var frost=0.;
    for (var k=0u;k<limit;k++) {
        let first=k==0u; var camera=first;
        let seed=select(hash(pixel+hash(k+u.frame.z*13u)),pixel,first);
        let l=cone(u.sun.xyz,u.sun.w,sample2(seed,1u));
        var lo=select(.00008,u.right.w*len,first);
        var hi=select(1e6,u.up.w*len,first);
        var through=vec3f(1); var total=0.; var previous=0.;
        var next: Scatter; var nextOrigin: vec3f; var nextMedia=vec4u(0);
        // Beyond the budget, find solid geometry through any remaining
        // alpha layers. Never leak sky through a trapped internal ray.
        for (var j=0u;j<=maxLayers;j++) {
            if j==maxLayers && media.x!=0u { break; }
            let ray=intersect(o,d,lo,hi,select(2u,1u,camera),blendLayers && j==maxLayers);
            if ray.id==0u {
                if first { result.key+=through*background(d); }
                else { secondary+=weight*through*sky(d,0.,false)*u.power.w; }
                break;
            }
            let h=surface(o,d,ray);
            if first {
                if j==0u {
                    result.guide.x=bitcast<u32>(ray.t/len);
                    result.guide.y=guideNormal(h.n)|(ray.id<<16);
                    result.guide.w=guideNormal(h.ng);
                }
                if frost==0. && (j!=0u || ray.alpha<1.) {
                    // Beyond a frosted interface the sampled object itself varies.
                    let tag=hash((result.guide.w>>16)*7919u+(ray.id<<8)+u32(ray.alpha*255.+.5));
                    result.guide.w=(result.guide.w&65535u)|(max(1u,tag>>16)<<16);
                }
            }
            let optics=objects[ray.id].mirror;
            let glass=blendLayers && optics.z>0.;
            let solid=glass && optics.x>0.;
            if solid && h.inside && media.x==0u { media.x=ray.id; }
            if media.x!=0u { through*=segment(media.x,ray.t-previous); }
            if glass {
                if camera && u.fog.x>0. {
                    result.fill+=through*air(d,ray.t,l,seed);
                    through*=exp(-ray.t*u.fog.x);
                }
                let beyond=select(media,crossMedium(media,ray.id,h.inside),solid);
                let eta=indexOf(media.x)/indexOf(select(ray.id,beyond.x,solid));
                let r=objects[ray.id].finish.y; let rough=r*r;
                if first && frost==0. && peak(result.key)==0. {
                    // Only filter transmitted detail once the angular
                    // spread spans several pixels on the sensor.
                    let pixels=.5*f32(u.frame.y)*u.eye.w*(1.-min(eta,1./eta))*rough;
                    frost=smoothstep(2.,6.,pixels);
                    if j==0u || frost>0. { result.guide.z=pack4x8unorm(vec4f(1,1,1,r)); }
                }
                // No change of direction or extra bias at matched indices.
                if eta==1. && !(camera && u.fog.x>0.) {
                    if !solid { through*=absorption(ray.id,optics.w/max(.0001,-dot(h.ng,d))); }
                    media=beyond; previous=ray.t; lo=past(ray.t);
                    continue;
                }
                var n=h.n;
                if rough>0. { n=cone(n,rough,sample2(seed,23u+j*2u)); }
                // Clamp normals that would send a ray below the wrong face.
                if dot(n,d)>=0. || dot(reflect(d,n),h.ng)<=0. { n=h.ng; }
                var ci=clamp(-dot(d,n),0.,1.);
                var f=dielectric(ci,eta);
                var bent=eta*d+(eta*ci-f.y)*n;
                if f.x<1. && dot(bent,h.ng)>=0. {
                    n=h.ng; ci=clamp(-dot(d,n),0.,1.);
                    f=dielectric(ci,eta); bent=eta*d+(eta*ci-f.y)*n;
                }
                let reflected=reflect(d,n);
                if f.x>=1. {
                    // Total internal reflection leaves the medium unchanged.
                    d=unit(reflected); o=h.p;
                } else {
                    var reflection=vec3f(f.x); var transmission=vec3f(1.-f.x);
                    var shift=vec3f(0);
                    if !solid {
                        let depth=optics.w/max(.0001,f.y);
                        let atten=absorption(ray.id,depth);
                        transmission=slab(atten,f.x);
                        reflection*=1.+transmission*atten;
                        // Reproject the parallel exit ray onto the front
                        // plane, so adjacent panes are never skipped.
                        if eta!=1. {
                            let delta=depth*bent;
                            shift=delta+d*(dot(h.ng,delta)/max(.0001,-dot(h.ng,d)));
                        }
                        bent=d;
                        if rough>0. && eta!=1. {
                            let blur=cone(d,abs(1.-eta)*rough,sample2(seed,24u+j*2u));
                            if dot(blur,h.ng)<0. { bent=blur; }
                        }
                    }
                    let energy=through*reflection;
                    let mass=peak(energy);
                    if k+1u==limit {
                        secondary+=weight*energy*sky(reflected,0.,false)*u.power.w;
                    } else {
                        total+=mass;
                        if choose(total,mass,seed,j) {
                            next=Scatter(reflected,energy/mass);
                            nextOrigin=h.p; nextMedia=media;
                        }
                    }
                    through*=transmission;
                    if peak(through)<minThrough { break; }
                    media=beyond;
                    d=unit(bent); o=h.p+shift;
                }
                // Use tMin to avoid shortening the path inside thin solids.
                lo=max(2e-6,max(ray.t,peak(abs(o)))*5e-7)/max(.02,abs(dot(h.ng,d)));
                camera=false; previous=0.; hi=1e6;
                continue;
            }
            var a=through*ray.alpha;
            let layer=max(0.,1.-h.emission);
            let direct=layer*(1.-h.mirror);
            var sun=vec3f(0); var lit=vec3f(0); var local=vec3f(0);
            if direct>0. {
                sun=u.power.rgb*brdf(h,-d,l,u.sun.w)*direct;
                if any(sun>vec3f(0)) { lit=visibility(origin(h,l),l,1e6); }
                if u.options.z!=0u { local=direct*localLights(h,-d,seed,!film); }
            }
            if first {
                if camera && u.fog.x>0. {
                    result.fill+=a*air(d,ray.t,l,seed);
                    a*=exp(-ray.t*u.fog.x);
                }
                if j==0u && ray.alpha==1. {
                    let spread=select(mix(h.rough,0.,h.mirror),h.rough,film);
                    result.guide.z=pack4x8unorm(vec4f(sqrt(max(h.base,vec3f(.025))),spread));
                    result.key=a*sun;
                    result.visible=lit;
                    result.fill+=a*(local+h.base*h.emission);
                } else {
                    result.key+=a*(sun*lit+h.base*h.emission);
                    result.fill+=a*local;
                    // At first widen the indirect filter for a diffuse
                    // receiver behind glass. Leave unlit targets sharp.
                    if !film && frost==0. {
                        let spread=h.rough*(1.-h.mirror)*layer*(1.-smoothstep(2.,16.,f32(u.frame.w)));
                        result.guide.z=max(result.guide.z,pack4x8unorm(vec4f(1,1,1,spread)));
                    }
                }
            } else {
                if !film && k==1u && u.fog.z>0. {
                    let nearField=max(0.,1.-ray.t/u.fog.z);
                    a*=max(.05,1.-nearField*nearField*max(0.,u.environment.w-1.));
                    a*=1.+nearField*u.fog.w;
                }
                secondary+=weight*a*(h.base*h.emission+sun*lit+local);
            }
            if k+1u==limit {
                secondary+=weight*a*layer*sky(h.n,0.,true)*u.power.w*h.base*h.ao*(1.-h.metal);
            } else if layer>0. {
                // A dark receiver behind clear glass should rarely
                // displace a reflection in the continuation reservoir.
                let candidate=scatter(h,-d,seed);
                let energy=a*layer*candidate.weight;
                let mass=peak(energy);
                total+=mass;
                if choose(total,mass,seed,j) {
                    next=Scatter(candidate.d,energy/mass);
                    nextOrigin=origin(h,next.d); nextMedia=media;
                }
            }
            through*=1.-ray.alpha;
            if !blendLayers || peak(through)<minThrough { break; }
            previous=ray.t; lo=past(ray.t);
        }
        weight*=total*next.weight;
        if peak(weight)<.00025 { break; }
        o=nextOrigin; d=next.d; media=nextMedia;
    }
    if !film {
        result.fill+=result.key*frost;
        result.key*=1.-frost;
    }
    result.fill+=select(min(secondary,vec3f(8)),secondary,film);
    return result;
}
@compute @workgroup_size(8,8)
fn trace(@builtin(global_invocation_id) gid: vec3u) {
    if any(gid.xy>=u.tile.zw) { return; }
    let xy=gid.xy+u.tile.xy;
    let pixel=xy.y*u.frame.x+xy.x;
    let film=u.options.y>=3u;
    let i=gid.y*u.tile.z+gid.x; let n=select(u.frame.x*u.frame.y,u.tile.z*u.tile.w,film);
    var o=u.eye.xyz;
    let pitch=select(vec2f(u.frame.xy)/vec2f(u.tile.zw),vec2f(1),film);
    var view=direction((vec2f(xy)+.5+u.lens.xy)*pitch);
    if film && u.lens.z>0. && u.frame.z!=0u {
        let pupil=u.lens.z*disk(sample2(pixel,19u));
        let shift=u.right.xyz*pupil.x+u.up.xyz*pupil.y;
        o+=shift; view-=shift/u.lens.w;
    }
    let len=length(view);
    let light=pathLight(o,view/len,len,pixel,film,select(5u,u.options.y,film));
    if film {
        integrate(i,n,min(light.key*light.visible+light.fill,vec3f(64)),light.guide);
    } else {
        let dst=(u.frame.z&1u)*n;
        let fill=light.fill/factor(light.guide.z);
        cells[2*n+i]=light.guide;
        cells[dst+i]=encodeLight(min(light.key,vec3f(64)),light.visible,min(fill,vec3f(512)));
    }
}

// Camera-only edits can reuse recent history when the previous world
// position, normal, depth and stable object ID all agree. Clamp the past
// colour to the new estimate to suppress view-dependent reflection lag.
fn history(ray: vec3f, i: u32, prior: u32, g: vec4u, rgb: vec3f) -> vec4f {
    if u.options.y==0u { return vec4f(rgb,1); }
    if u.options.y==1u {
        if g.x==0u { return vec4f(rgb,1); }
        let p=u.eye.xyz+ray*bitcast<f32>(g.x)-u.lastEye.xyz;
        let z=dot(p,u.lastForward.xyz);
        if z<=0. { return vec4f(rgb,1); }
        let size=vec2f(u.frame.xy);
        var screen=.5*size+vec2f(dot(p,u.lastRight.xyz),-dot(p,u.lastUp.xyz))*(.5*size.y*u.lastEye.w/z);
        screen-=.5;
        if any(screen<vec2f(-1)) || any(screen>=size) { return vec4f(rgb,1); }
        let normal=unpackNormal(g.y);
        let footprint=z*2./(size.y*u.lastEye.w);
        let limit=.0006+2.*footprint/max(.08,abs(dot(normal,unit(p))));
        let st=fract(screen);
        var sum=vec4f(0); var total=0.;
        for (var y=0;y<2;y++) {
            for (var x=0;x<2;x++) {
                let q=vec2i(floor(screen))+vec2i(x,y);
                if any(q<vec2i(0)) || any(q>=vec2i(size)) { continue; }
                let old=cells[prior+u32(q.y)*u.frame.x+u32(q.x)];
                if (old.y>>16)!=(g.y>>16) || abs(z-bitcast<f32>(old.x))>limit ||
                    dot(unpackNormal(old.y),normal)<.94 { continue; }
                let tap=1.-abs(st-vec2f(f32(x),f32(y)));
                let w=tap.x*tap.y;
                sum+=vec4f(unpack2x16float(old.z),unpack2x16float(old.w))*w; total+=w;
            }
        }
        if total<.05 { return vec4f(rgb,1); }
        let prev=sum/total;
        let count=1.+min(7.,prev.w)*clamp(total*1.5,0.,1.);
        // Only glossy surfaces need a tight response to view changes.
        let rough=unpack4x8unorm(g.z).w;
        let span=mix(.025+rgb*.65,.10+rgb,smoothstep(.2,.6,rough));
        return vec4f(mix(clamp(prev.rgb,rgb-span,rgb+span),rgb,1./count),count);
    }
    let prev=cells[prior+i];
    // A reprojected pixel can already contain several good samples.
    // Keep at most three when refinement starts, then use the regular
    // running average. A fresh view still starts with exactly one sample.
    let ba=unpack2x16float(prev.w);
    let count=max(f32(u.frame.w),min(4.,ba.y+1.));
    let value=vec3f(unpack2x16float(prev.z),ba.x);
    return vec4f(mix(value,rgb,1./count),count);
}
// The first three filters run on the ray grid. Reconstruct the last
// scale directly into display pixels so subpixel samples from past views
// accumulate in the same space, including across a change in ray density.
fn reconstruct(xy: vec2u, dst: u32, n: u32) {
    let size=u.tile.zw;
    let pitch=vec2f(u.frame.xy)/vec2f(size);
    let uv=(vec2f(xy)+.5)/pitch-.5-u.lens.xy;
    let ray=direction(vec2f(xy)+.5);
    let len=length(ray); let d=ray/len;
    // Resolve geometry and the material at the display pixel. Only
    // lighting is shared, so the receiver keeps its texture and normal.
    let r=intersect(u.eye.xyz,d,u.right.w*len,u.up.w*len,1u,false);
    let i=xy.y*u.frame.x+xy.x;
    if r.id==0u {
        let c=background(d);
        cells[dst+i]=vec4u(0,0,pack2x16float(c.rg),pack2x16float(vec2f(c.b,1)));
        return;
    }
    // Keep direct light and coverage at display resolution and reuse
    // indirect paths only from grid samples with the same stack.
    var stack: Lighting; var tag=0u;
    if r.alpha<1. {
        stack=pathLight(u.eye.xyz,d,len,i,false,1u);
        tag=stack.guide.w>>16;
    }
    let h=surface(u.eye.xyz,d,r);
    let depth=r.t/len;
    let g=vec4u(bitcast<u32>(depth),guideNormal(h.n)|(r.id<<16),pack4x8unorm(vec4f(0,0,0,mix(h.rough,0.,h.mirror))),0);
    let pixel=2.*depth/(u.eye.w*f32(size.y));
    let incidence=dot(h.ng,ray);
    let slope=2.*pitch/(f32(u.frame.y)*u.eye.w)*vec2f(dot(h.ng,u.right.xyz),-dot(h.ng,u.up.xyz));
    var total=0.; var light=vec3f(0); var shadow=vec3f(0);
    let near=vec2i(floor(uv+.5));
    // Estimate silhouette coverage from the four surrounding samples.
    // The wider illumination kernel rejects other objects and planes.
    var rgb=vec3f(0); var totalWeight=0.;
    var colour=vec3f(0); var cavity=0.;
    for (var y=-1;y<=1;y++) {
        for (var x=-1;x<=1;x++) {
            let q=near+vec2i(x,y);
            if any(q<vec2i(0)) || any(q>=vec2i(size)) { continue; }
            let j=u32(q.y)*size.x+u32(q.x);
            let other=cells[2*n+j];
            let raw=cells[3*n+j];
            let radiance=readFill(raw); let vis=readVisibility(raw);
            let delta=vec2f(q)-uv;
            let tent=max(vec2f(0),1.-abs(delta));
            let amount=tent.x*tent.y;
            let albedo=factor(other.z);
            rgb+=amount*(readKey(raw)*vis+radiance*albedo);
            colour+=albedo*amount;
            totalWeight+=amount;
            // A recessed surface can fit between all four primary rays.
            // Estimate occlusion from the height above its tangent plane
            // within four lighting pixels. Distant silhouettes contribute zero.
            let dz=bitcast<f32>(other.x);
            let rise=(dz-depth)*incidence+dz*dot(slope,delta);
            let dist2=dot(delta,delta)*pixel*pixel+(dz-depth)*(dz-depth);
            let falloff=max(0.,1.-dist2/(16.*pixel*pixel));
            cavity+=amount*falloff*clamp(rise*inverseSqrt(dist2+.04*pixel*pixel),0.,1.);
            if (other.y>>16)!=r.id || (other.w>>16)!=tag { continue; }
            let gap=abs(rise);
            let similarity=clamp(1.-gap/(pixel+.00025),0.,1.)*clamp((dot(h.n,unpackNormal(other.y))-.7)*3.333,0.,1.);
            let weight=similarity*similarity*exp(-2.*dot(delta,delta));
            light+=radiance*weight; shadow+=vis*weight;
            total+=weight;
        }
    }
    if tag!=0u {
        var fill=stack.fill;
        if total>.001 { fill=light/total; }
        let c=stack.key+fill;
        cells[dst+i]=vec4u(0,0,pack2x16float(c.rg),pack2x16float(vec2f(c.b,1)));
        return;
    }
    let l=cone(u.sun.xyz,u.sun.w,sample2(i,1u));
    let trans=exp(-r.t*u.fog.x);
    let layer=trans*max(0.,1.-h.emission)*(1.-h.mirror);
    let direct=min(u.power.rgb*brdf(h,-d,l,u.sun.w)*layer,vec3f(64));
    // Where support is sparse, restore the receiver colour. Bound the
    // gain at dark edges. A reliable same-surface estimate replaces this.
    let inv=1./max(.001,totalWeight);
    let ratio=clamp(max(h.base,vec3f(.025))/max(colour*inv,vec3f(.025)),vec3f(.125),vec3f(8.));
    rgb*=inv*mix(vec3f(1.),ratio,.7)*(1.-.7*cavity*inv);
    if total>.001 {
        let shading=(direct*shadow+light*max(h.base,vec3f(.025)))/total;
        rgb=mix(rgb,shading,smoothstep(.04,.48,total));
    }
    // Small emissive details can fall between lighting samples.
    rgb=max(rgb,h.base*h.emission*trans);
    let value=history(ray,i,n-dst,g,rgb);
    cells[dst+i]=vec4u(g.xy,pack2x16float(value.rg),pack2x16float(value.ba));
}
fn filmPixel(i: u32) -> vec4f {
    var color=bitcast<vec4f>(cells[i]);
    if stepSize==1u {
        color/=f32(u.frame.w);
        let mean=brightness(color.rgb);
        color.w=max(0.,color.w-mean*mean)/max(1.,f32(u.frame.w-1));
    }
    return color;
}
// Separate dispatches provide device-wide barriers between wavelet scales.
// Compare local tangent planes even on a grazing floor. Scale the radius
// down as stationary samples resolve the fine structure of shadows.
@compute @workgroup_size(8,8)
fn denoise(@builtin(global_invocation_id) gid: vec3u) {
    let size=u.tile.zw;
    let film=u.options.y>=3u;
    let i=gid.y*size.x+gid.x; let n=select(u.frame.x*u.frame.y,size.x*size.y,film);
    let dst=(u.frame.z&1u)*n;
    if stepSize==8u && !film && any(size!=u.frame.xy) {
        if all(gid.xy<u.frame.xy) { reconstruct(gid.xy,dst,n); }
        return;
    }
    if any(gid.xy>=size) { return; }
    let odd=stepSize==1u || stepSize==4u;
    let a=select(dst,0u,film); let b=select(3*n,n,film);
    let src=select(b,a,odd); let outBase=select(a,b,odd);
    let raw=cells[src+i]; let g=cells[2*n+i];
    let albedo=factor(g.z);
    var fill=readFill(raw); var variance=0.; var vis=readVisibility(raw);
    if film {
        let color=filmPixel(src+i);
        if g.x==0u { cells[outBase+i]=bitcast<vec4u>(color); return; }
        fill=color.rgb/albedo;
        variance=color.w;
    }
    if g.x!=0u {
        let depth=bitcast<f32>(g.x); let normal=unpackNormal(g.y); let plane=unpackNormal(g.w);
        let jitter=select(u.lens.xy,vec2f(0),film);
        let pitch=select(vec2f(u.frame.xy)/vec2f(size),vec2f(1),film);
        let incidence=dot(plane,direction((vec2f(gid.xy+u.tile.xy)+.5+jitter)*pitch));
        let step=2.*f32(stepSize)/(f32(u.frame.y)*u.eye.w);
        let scale=step*pitch.y;
        let slope=step*pitch*vec2f(dot(plane,u.right.xyz),-dot(plane,u.up.xyz));
        let limit=select(depth*scale*.72+.00025,depth*scale+.0001,film);
        let energy=brightness(fill.rgb*albedo); let mean=brightness(fill.rgb);
        var sum=fill*4.; var shadow=vis*4.; var total=4.; var noise=variance*16.;
        for (var y=-1;y<=1;y++) {
            for (var x=-1;x<=1;x++) {
                if x==0 && y==0 { continue; }
                let p=vec2i(gid.xy)+i32(stepSize)*vec2i(x,y);
                if any(p<vec2i(0)) || any(p>=vec2i(size)) { continue; }
                let j=u32(p.y)*size.x+u32(p.x);
                let other=cells[2*n+j];
                if (other.y>>16)!=(g.y>>16) || (other.w>>16)!=(g.w>>16) { continue; }
                let z=bitcast<f32>(other.x);
                let gap=abs((z-depth)*incidence+z*dot(slope,vec2f(f32(x),f32(y))));
                let angle=dot(normal,unpackNormal(other.y));
                let similarity=clamp(1.-gap/limit,0.,1.)*clamp(1.-(1.-angle)*select(4.,5.,film),0.,1.);
                var w=similarity*similarity*select(1.,2.,x*y==0);
                if film {
                    let tap=filmPixel(src+j);
                    let value=tap.rgb/factor(other.z);
                    let sigma=2.8*sqrt(variance+tap.w)+.002+.025*energy;
                    let delta=abs(brightness(value)-mean)*max(.025,brightness(albedo));
                    w*=exp(-delta*delta/(sigma*sigma));
                    sum+=w*value; noise+=w*w*tap.w;
                } else {
                    sum+=readFill(cells[src+j])*w;
                    if stepSize<=2u { shadow+=readVisibility(cells[src+j])*w; }
                }
                total+=w;
            }
        }
        if film {
            cells[outBase+i]=bitcast<vec4u>(vec4f(albedo*sum.rgb/total,noise/(total*total)));
            return;
        }
        let radius=unpack4x8unorm(g.z).w;
        var amount=select(mix(.25,1.,smoothstep(.03,.46,radius)),1.,stepSize<3);
        if stepSize==8u { amount*=1.-smoothstep(2.,24.,f32(u.frame.w)); }
        if stepSize==4u { amount*=1.-.7*smoothstep(12.,60.,f32(u.frame.w)); }
        fill=mix(fill,sum/total,amount);
        if stepSize==1u { vis=mix(vis,shadow/total,.68); }
        if stepSize==2u && u.sun.w>0. { vis=mix(vis,shadow/total,.8*(1.-smoothstep(1.,12.,f32(u.frame.w)))); }
    }
    if stepSize<8u {
        cells[outBase+i]=encodeLight(readKey(raw),vis,fill.rgb);
    } else {
        let rgb=readKey(raw)*vis+fill.rgb*albedo;
        // A composite has several depths. Never reproject it as one
        // surface, but keep the stationary running average.
        let record=select(g,vec4u(0),(g.w>>16)!=0u);
        let value=history(direction(vec2f(gid.xy)+.5),i,n-dst,record,rgb);
        cells[dst+i]=vec4u(record.xy,pack2x16float(value.rg),pack2x16float(value.ba));
    }
}
fn tone(linear: vec3f) -> vec3f {
    let a=max(vec3f(0),linear*u.forward.w);
    return pow(clamp(a*(2.51*a+.03)/(a*(2.43*a+.59)+.14),vec3f(0),vec3f(1)),vec3f(1./2.2));
}
fn linearPixel(i: u32) -> vec3f {
    let c=cells[i].zw;
    return vec3f(unpack2x16float(c.x),unpack2x16float(c.y).x);
}
fn antialias(xy: vec2u, i: u32) -> vec3f {
    let mid=linearPixel(i); let center=tone(mid);
    if u.frame.w>=16u || any(xy==vec2u(0)) || any(xy+1u>=u.frame.xy) { return center; }
    let a=linearPixel(i-1); let b=linearPixel(i+1);
    let c=linearPixel(i-u.frame.x); let d=linearPixel(i+u.frame.x);
    let l=vec4f(brightness(tone(a)),brightness(tone(b)),brightness(tone(c)),brightness(tone(d)));
    let m=brightness(center);
    let high=max(m,max(max(l.x,l.y),max(l.z,l.w)));
    let low=min(m,min(min(l.x,l.y),min(l.z,l.w)));
    let contrast=high-low;
    if contrast<max(.04,high*.1) { return center; }
    // Measure contrast in display space but mix coverage in linear light
    // like the stationary average. Limit spill from very bright emitters.
    let curvature=abs(m-dot(l,vec4f(.25)))/contrast;
    let coverage=smoothstep(.12,.75,curvature)*smoothstep(.035,.18,contrast);
    let t=.9*coverage*(1.-smoothstep(1.,16.,f32(u.frame.w)));
    return tone(mix(mid,min((a+b+c+d)*.25,mid+1.6/u.forward.w),t));
}
@compute @workgroup_size(8,8)
fn resolve(@builtin(global_invocation_id) gid: vec3u) {
    let size=select(u.frame.xy,u.tile.zw,u.options.y>=3u);
    if any(gid.xy>=size) { return; }
    let xy=gid.xy+u.tile.xy;
    if any(xy<u.crop.xy) || any(xy>=u.crop.xy+u.crop.zw) { return; }
    let i=gid.y*size.x+gid.x; let n=size.x*size.y;
    var rgb: vec3f;
    if u.options.y<3u {
        rgb=antialias(xy,(u.frame.z&1u)*n+i);
    } else {
        // The film tile overlap covers all three denoising scales and
        // the entire glow kernel. Publish only the disjoint centre crop.
        var bloom=vec3f(0);
        for (var r=1;r<=8;r*=2) {
            for (var y=-1;y<=1;y++) {
                for (var x=-1;x<=1;x++) {
                    if x==0 && y==0 { continue; }
                    let p=clamp(vec2i(gid.xy)+vec2i(x,y)*r,vec2i(0),vec2i(size)-1);
                    let tap=bitcast<vec3f>(cells[n+u32(p.y)*size.x+u32(p.x)].rgb);
                    bloom+=max(vec3f(0),min(tap,vec3f(8))-.9);
                }
            }
        }
        rgb=tone(bitcast<vec3f>(cells[n+i].rgb)+bloom*(.065/32.));
    }
    textureStore(outputImage,xy,vec4f(rgb,1));
}
