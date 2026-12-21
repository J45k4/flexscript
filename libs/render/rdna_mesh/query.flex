fn mesh_hi(v) {return v>>32;}
// Exact high limb of a three-term dot. Low limbs times signed Q16
// coordinates fit together in a signed word under the scene bounds.
fn mesh_dot_hi(a,b,c,x,y,z) {
    let low=(a&4294967295)*x+(b&4294967295)*y+(c&4294967295)*z;
    return mesh_hi(a)*x+mesh_hi(b)*y+mesh_hi(c)*z+mesh_hi(low);
}
fn mesh_edge(ax,ay,az,bx,by,bz,x,y,z) {
    let a=ay*bz-az*by;let b=az*bx-ax*bz;let c=ax*by-ay*bx;
    let h=mesh_dot_hi(a,b,c,x,y,z);
    if h<0 {return -1;}
    if h>0 {return 1;}
    return ((a*x+b*y+c*z)&4294967295)!=0;
}
// Plane intersection with a 96-bit numerator and denominator. Start
// with divisor scaled by 2^15, doubling the remainder for each next bit.
fn mesh_distance(a,b,c,ax,ay,az,x,y,z) {
    let dh=mesh_dot_hi(a,b,c,x,y,z);
    let dl=(a*x+b*y+c*z)&4294967295;
    if dh==0 && dl==0 {return 0;}
    let nh=mesh_dot_hi(a,b,c,ax,ay,az);
    let nl=(a*ax+b*ay+c*az)&4294967295;
    if (dh<0)!=(nh<0) {return 0;}
    if dh<0 {
        dh=0-dh-(dl!=0);dl=(0-dl)&4294967295;
        nh=0-nh-(nl!=0);nl=(0-nl)&4294967295;
    }
    dh=(dh<<15)+(dl>>17);dl=(dl<<15)&4294967295;
    let t=0;let i=0;
    while i<32 {
        t=t*2;
        if nh>dh || (nh==dh && nl>=dl) {
            nh=nh-dh-(nl<dl);nl=(nl-dl)&4294967295;t=t+1;
        }
        nh=nh*2+(nl>>31);nl=(nl*2)&4294967295;
        i=i+1;
    }
    return t;
}
fn mesh_triangle(p,ox,oy,oz,x,y,z) {
    let ax=load64(p+8)-ox;let ay=load64(p+16)-oy;let az=load64(p+24)-oz;
    let bx=load64(p+32)-ox;let by=load64(p+40)-oy;let bz=load64(p+48)-oz;
    let cx=load64(p+56)-ox;let cy=load64(p+64)-oy;let cz=load64(p+72)-oz;
    let u=mesh_edge(ax,ay,az,bx,by,bz,x,y,z);
    let v=mesh_edge(bx,by,bz,cx,cy,cz,x,y,z);
    if u*v<0 {return 0;}
    let w=mesh_edge(cx,cy,cz,ax,ay,az,x,y,z);
    if (u+v)*w<0 {return 0;}
    bx=bx-ax;by=by-ay;bz=bz-az;
    cx=cx-ax;cy=cy-ay;cz=cz-az;
    return mesh_distance(by*cz-bz*cy,bz*cx-bx*cz,bx*cy-by*cx,ax,ay,az,x,y,z);
}
fn mesh_abs(x) {if x<0 {return 0-x;}return x;}
// Separating axes for the finite ray segment and box. Use doubled
// centres and extents to avoid rounding and division by small directions.
fn mesh_box(p,ox,oy,oz,x,y,z,t) {
    let a=load64(p+8)-ox;let b=load64(p+16)-oy;let c=load64(p+24)-oz;
    let i=load64(p+32)-ox-a;let j=load64(p+40)-oy-b;let k=load64(p+48)-oz-c;
    a=a*2+i;b=b*2+j;c=c*2+k;
    let u=mesh_abs(x);let v=mesh_abs(y);let w=mesh_abs(z);
    if mesh_abs(a*65536-x*t)>i*65536+u*t {return 0;}
    if mesh_abs(b*65536-y*t)>j*65536+v*t {return 0;}
    if mesh_abs(c*65536-z*t)>k*65536+w*t {return 0;}
    if mesh_abs(a*y-b*x)>i*v+j*u {return 0;}
    if mesh_abs(b*z-c*y)>j*w+k*v {return 0;}
    return mesh_abs(c*x-a*z)<=k*u+i*w;
}
fn mesh_hit(tree,ox,oy,oz,dx,dy,dz) {
    let end=tree+load64(tree);let p=tree+8;
    let best=4294967295;let hit=0;
    while p<end {
        let tag=load64(p);let step=80;
        if tag {
            let t=mesh_triangle(p,ox,oy,oz,dx,dy,dz);
            if t>0 && (t<best || (t==best && ((tag>>48)&65535)<((hit>>48)&65535))) {
                best=t;hit=tag|t;
            }
        } else {
            if !mesh_box(p,ox,oy,oz,dx,dy,dz,best+1) {step=load64(p+56);}
        }
        p=p+step;
    }
    return hit;
}
