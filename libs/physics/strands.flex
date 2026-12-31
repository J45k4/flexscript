// Fixed 60 Hz position-based dynamics for short, rooted guide curves.
// Caller-owned, contiguous state. A step, reset or sample allocates nothing.
// Coordinates in the moving root frame are micrometres. Accelerations are
// mm/s^2 in that same frame (include local gravity and subtract head motion).
import "../math/fixed3.flex";

fn strand_bytes(count,samples) {
    if count<1 || count>1024 || samples<3 || samples>32 {return 0;}
    return 72+count*samples*96;
}
// Header: counts, bound flag, shape recovery, velocity retention, sphere XYZR.
// Particle: rest XYZ, current XYZ, previous XYZ, link length, contact radius,
// authored flag. The first point on each curve is kinematic.
fn strand_init(dst,bytes,count,samples) {
    let n=strand_bytes(count,samples);
    if !dst || !n || bytes<n {return 0;}
    let i=0;
    while i<n {store64(dst+i,0);i=i+8;}
    store64(dst,count);store64(dst+8,samples);store64(dst+24,180);store64(dst+32,760);
    return dst;
}
fn strand_particle(s,i,k) {
    if !s || i<0 || i>=load64(s) || k<0 || k>=load64(s+8) {return 0;}
    return s+72+96*(i*load64(s+8)+k);
}
fn strand__range(x) {return x>= -5000000 && x<=5000000;}
fn strand_rest(s,i,k,x,y,z) {
    let p=strand_particle(s,i,k);
    if !p || load64(s+16) || !strand__range(x) || !strand__range(y) || !strand__range(z) {return 0;}
    store64(p,x);store64(p+8,y);store64(p+16,z);store64(p+88,1);return 1;
}
fn strand_material(s,shape,drag) {
    if !s || shape<1 || shape>1000 || drag<1 || drag>1000 {return 0;}
    store64(s+24,shape);store64(s+32,1000-drag);return 1;
}
fn strand__length(x,y,z) {return fixed3_root(x*x+y*y+z*z);}
fn strand__distance(p,q) {
    return strand__length(load64(p)-load64(q),load64(p+8)-load64(q+8),load64(p+16)-load64(q+16));
}
fn strand_sphere(s,x,y,z,radius) {
    if !s || !strand__range(x) || !strand__range(y) || !strand__range(z) || radius<0 || radius>5000000 {return 0;}
    store64(s+40,x);store64(s+48,y);store64(s+56,z);store64(s+64,radius);
    // A round proxy may overlap an authored hairline. Preserve embedded
    // roots and the groomer's original clearance at those points.
    if load64(s+16) {
        let p=s+72;let end=p+96*load64(s)*load64(s+8);
        while p<end {
            let r=radius;
            if r {let d=strand__distance(p,s+40);if d<r {r=d;}}
            store64(p+80,r);p=p+96;
        }
    }
    return 1;
}
fn strand_reset(s) {
    if !s || !load64(s+16) {return 0;}
    let p=s+72;let end=p+96*load64(s)*load64(s+8);
    while p<end {
        let a=0;
        while a<24 {store64(p+24+a,load64(p+a));store64(p+48+a,load64(p+a));a=a+8;}
        p=p+96;
    }
    return 1;
}
fn strand_bind(s) {
    if !s || load64(s+16) {return 0;}
    let k=0;let p=s+72;let end=p+96*load64(s)*load64(s+8);
    while p<end {
        if !load64(p+88) {return 0;}
        if k {
            let d=strand__distance(p,p-96);
            if d<10 {return 0;}
            store64(p+72,d);
        }
        k=(k+1)%load64(s+8);p=p+96;
    }
    store64(s+16,1);
    strand_sphere(s,load64(s+40),load64(s+48),load64(s+56),load64(s+64));
    return strand_reset(s);
}
fn strand__advance(p,accel,retention,shape) {
    let x=load64(p+24);
    let v=x-load64(p+48);
    store64(p+48,x);
    // One micrometre per tick squared = 3.6 mm/s^2.
    store64(p+24,x+(retention*v+shape*(load64(p)-x))/1000+accel*5/18);
    return 0;
}
// The last sweep has fixed the parent. Intersect the child's link sphere
// with the scalp to keep length on contact. Select the point on their
// intersection circle closest to the predicted position. For a singular or
// infeasible intersection let the caller do a simple outward projection.
fn strand__slide(p,c,r) {
    let b=p+24;let a=b-96;
    let d=strand__distance(a,c);let l=load64(p+72);
    if !d {return 0;}
    let h=(r*r-d*d-l*l)/(2*d);
    if h>l || h< -l {return 0;}
    let u=(load64(a)-load64(c))*1000000/d;
    let v=(load64(a+8)-load64(c+8))*1000000/d;
    let w=(load64(a+16)-load64(c+16))*1000000/d;
    let x=load64(b)-load64(a);let y=load64(b+8)-load64(a+8);let z=load64(b+16)-load64(a+16);
    let along=(u*x+v*y+w*z)/1000000;
    x=x-u*along/1000000;y=y-v*along/1000000;z=z-w*along/1000000;
    let t=strand__length(x,y,z);if t<10 {return 0;}
    let width=fixed3_root(l*l-h*h);
    store64(b,load64(a)+u*h/1000000+x*width/t);
    store64(b+8,load64(a+8)+v*h/1000000+y*width/t);
    store64(b+16,load64(a+16)+w*h/1000000+z*width/t);
    return 1;
}
fn strand__contact(p,c,final) {
    let r=load64(p+80);if !r {return 0;}
    let q=p+24;
    let x=load64(q)-load64(c);let y=load64(q+8)-load64(c+8);let z=load64(q+16)-load64(c+16);
    let d2=x*x+y*y+z*z;if d2>=r*r {return 0;}
    if final && strand__slide(p,c,r) {return 1;}
    let d=fixed3_root(d2);
    if !d {
        x=load64(p)-load64(c);y=load64(p+8)-load64(c+8);z=load64(p+16)-load64(c+16);
        d=strand__length(x,y,z);
    }
    store64(q,load64(c)+x*r/d);store64(q+8,load64(c+8)+y*r/d);store64(q+16,load64(c+16)+z*r/d);
    return 1;
}
fn strand__link(p,share) {
    let a=p-96;let d=strand__distance(a+24,p+24);let length=load64(p+72);
    if d==length {return 0;}
    let k=0;
    while k<24 {
        let prev=load64(a+24+k);let x=load64(p+24+k);let error=0;
        if d {error=(x-prev)*(d-length)/d;}
        else {error=load64(a+k)-load64(p+k);}
        let half=0;if share {half=error/2;store64(a+24+k,prev+half);}
        store64(p+24+k,x-error+half);k=k+8;
    }
    return 1;
}
fn strand_step(s,ax,ay,az) {
    if !s || !load64(s+16) || !strand__range(ax) || !strand__range(ay) || !strand__range(az) {return 0;}
    let shape=load64(s+24);let retention=load64(s+32);
    let root=s+72;let stride=load64(s+8)*96;let last=root+load64(s)*stride;
    while root<last {
        let end=root+stride;let p=root+96;
        while p<end {
            strand__advance(p,ax,retention,shape);
            strand__advance(p+8,ay,retention,shape);
            strand__advance(p+16,az,retention,shape);
            p=p+96;
        }
        // Split the corrections between free neighbours, then sweep out
        // from the root to remove residual stretch. Contact wins at the scalp.
        let pass=0;
        while pass<3 {
            p=root+96;
            while p<end {
                strand__link(p,pass<2 && p>root+96);
                if load64(s+64) {strand__contact(p,s+40,pass==2);}
                p=p+96;
            }
            pass=pass+1;
        }
        root=end;
    }
    return 1;
}
// Interpolate the displacement with a Catmull-Rom spline. Extrapolate at
// the ends so straight portions stay straight. Followers keep their offsets
// from the guide, including taper and clumping around each root.
fn strand_sample(out,s,guide,t) {
    if !out || !s || !load64(s+16) || guide<0 || guide>=load64(s) || t<0 || t>1000000 {return 0;}
    let n=load64(s+8)-1;let i=n*t/1000000;if i==n {i=n-1;}
    let f=n*t-i*1000000;let p=strand_particle(s,guide,i);let k=0;
    while k<24 {
        let b=load64(p+k+24)-load64(p+k);let c=load64(p+k+120)-load64(p+k+96);
        let left=0;let right=0;
        if i {left=2*b-c-(load64(p+k-72)-load64(p+k-96));}
        if i+1<n {right=2*c-b-(load64(p+k+216)-load64(p+k+192));}
        let curve=left+(right-left)*f/1000000;
        let correction=(curve*f/1000000)*(1000000-f)/2000000;
        store64(out+k,b+(c-b)*f/1000000+correction);k=k+8;
    }
    return out;
}
