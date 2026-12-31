struct GroomLift {
    offset: vec3f,
    n: vec3f,
    along: vec3f
}

// Typed shader helpers for a surface bound to a five-point CAD groom.
// The pinned root has zero displacement. Arguments p1..p4 are the four
// remaining displacements, in the same space and units as the rest mesh.
fn groom_sample5(p1: vec3f, p2: vec3f, p3: vec3f, p4: vec3f, t: f32) -> vec3f {
    let f=clamp(t,0.0,1.0)*4.0;
    let a=-p1;
    let b=vec3f(0.0);
    let c=p1;
    let d=p2;
    if f>=3.0 {a=p2;b=p3;c=p4;d=2.0*p4-p3;f-=3.0;}
    else if f>=2.0 {a=p1;b=p2;c=p3;d=p4;f-=2.0;}
    else if f>=1.0 {a=vec3f(0.0);b=p1;c=p2;d=p3;f-=1.0;}
    return mix(b,c,f)+0.5*f*(1.0-f)*mix(2.0*b-a-c,2.0*c-b-d,f);
}

// Rotate a cross-section through the shortest arc between unit tangents.
fn groom_turn(v: vec3f, fromAxis: vec3f, toAxis: vec3f) -> vec3f {
    let a=cross(fromAxis,toAxis);
    let w=1.0+dot(fromAxis,toAxis);
    if w<0.00001 {
        let ref=select(vec3f(0.0,1.0,0.0),vec3f(1.0,0.0,0.0),abs(fromAxis.y)>0.9);
        let axis=normalize(cross(fromAxis,ref));
        return 2.0*axis*dot(axis,v)-v;
    }
    return v+cross(a,v)+cross(a,cross(a,v))/w;
}

// Lift the fibres away from their backing. A point on the root surface
// has zero height, so changing the volume cannot open a gap there. The
// tangent follows the same normal stretch as the geometry.
fn groom_lift(n: vec3f, axis: vec3f, outward: vec3f, height: f32, scale: f32) -> GroomLift {
    let lift=max(scale,0.01)-1.0;
    let along=normalize(axis+outward*(lift*dot(axis,outward)));
    return GroomLift(outward*(height*lift),groom_turn(n,axis,along),along);
}

// Local coordinates of a finer fibre around a tapered ribbon. A stable
// per-lock seed and copy number give neighbouring fibres related curves.
// X is a fraction of the parent half-width, YZ are distances in the
// tangent plane and along the crest normal in units of the supplied spread.
fn groom_follower(seed: f32, copy: f32, t: f32, spread: f32) -> vec3f {
    let a=fract(seed*0.387721+copy*0.618034);
    let b=fract(seed*0.66813+copy*0.414214);
    let phase=6.2831853*fract(seed*0.73892+copy*0.292893);
    let arch=sin(3.14159265*t);
    let freeEnd=smoothstep(0.0,0.36,t)*(0.66*arch+0.58*t);
    let side=sin(phase+t*7.31+a*2.7)+0.48*sin(t*13.9-phase);
    let curl=cos(phase+t*6.37+b*4.8)+0.32*cos(t*16.8+phase);
    return vec3f(a*2.0-1.0,freeEnd*spread*(0.62*side+2.0*a-1.0),
        freeEnd*spread*(0.35+0.82*b+0.77*curl));
}

// Longitudinal highlights on a cylindrical fibre. Shift separates the
// highlights scattered at the surface and inside a lock. All vectors are unit.
fn groom_sheen(axis: vec3f, n: vec3f, halfVector: vec3f, shift: f32, power: f32) -> f32 {
    let s=dot(normalize(axis+n*shift),halfVector);
    return pow(max(1.0-s*s,0.0),power);
}

// Orient both edges of a fine strand across the sightline. Inputs share
// a coordinate frame. The camera ray points from the viewer to the fibre.
// The extra 0.82 pixels support a smooth filter, even at a tapered tip.
fn groom_edge(center: vec3f, axis: vec3f, ray: vec3f, edge: f32, radius: f32, pixelSize: f32) -> vec4f {
    let across=cross(axis,ray);
    across*=inversesqrt(max(0.000000000001,dot(across,across)));
    let size=max(0.00000001,pixelSize);
    let halfWidth=max(0.0,radius);
    let offset=(2.0*edge-1.0)*(halfWidth+0.82*size);
    return vec4f(center+across*offset,halfWidth/size);
}

// Integrate a smooth kernel between the two true edges. A subpixel
// strand fades continuously instead of vanishing between pixel centres.
fn groom_coverage(edge: f32, radiusPixels: f32) -> f32 {
    let x=(2.0*edge-1.0)*(radiusPixels+0.82);
    return smoothstep(-0.82,0.82,x+radiusPixels)-smoothstep(-0.82,0.82,x-radiusPixels);
}

// The average visible side of a bundle of cylindrical fibres faces the
// viewer along the plane perpendicular to the strand. Keep some of the
// original cross-section so highlights follow the curl as it moves.
fn groom_facing(n: vec3f, axis: vec3f, view: vec3f, bias: f32) -> vec3f {
    let facing=select(-n,n,dot(n,view)>=0.0);
    let side=view-axis*(dot(view,axis)/max(0.00000001,dot(axis,axis)));
    return normalize(facing+side*clamp(bias,0.0,0.99));
}
