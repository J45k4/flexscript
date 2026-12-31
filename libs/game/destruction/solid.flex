import "../replay.flex";

// A convex solid in local millimetres. Faces use contiguous vertex-index
// loops. No allocation during clipping. A face's material is zero for
// the original skin and positive for a cut, shared by both halves.
global DS_LIMIT=384;
fn ds_distance(a,b){
    let x=game_x(a)-game_x(b);let y=game_y(a)-game_y(b);let z=game_z(a)-game_z(b);
    return fixed3_root(x*x+y*y+z*z);
}
fn destruction_solid_reset(p){if !p {return 0;}gr_zero(p,256);return p;}
fn destruction_solid(){return destruction_solid_reset(alloc(destruction_solid_bytes()));}
fn destruction_center(p){return p+72;}
fn destruction_volume6(p){return load64(p+96);}
fn destruction_radius(p){return load64(p+104);}
fn destruction_triangles(p){return load64(p+16)-2*load64(p+8);}
fn destruction_vertices(p){return load64(p);}
fn destruction_faces(p){return load64(p+8);}
fn destruction_corners(f){return load64(f+32);}
fn destruction_material(f){return load64(f+40);}
fn ds_error(p,code){store64(p+192,code);return 0;}
fn ds_solid_error(p){return load64(p+192);}
// Header: vertex/face/index counts, bounding box, centre of mass, volume
// times six, radius, inertia per kg, inverse principal frame. Faces store
// outward normal, first index, vertex count and material (zero is skin).
fn destruction_solid_bytes(){return 256+DS_LIMIT*(24+48+32);}
fn destruction_point(p,i){return p+256+i*24;}
fn destruction_face(p,i){return destruction_point(p,DS_LIMIT)+i*48;}
fn destruction_index(p,i){return destruction_face(p,DS_LIMIT)+i*8;}
fn destruction_face_point(p,f,i){return destruction_point(p,load64(destruction_index(p,load64(f+24)+i)));}
fn ds_local(x){return x>= -200000 && x<=200000;}
fn destruction_vertex(p,x,y,z){
    if !p {return -1;}
    let n=load64(p);
    if n>=DS_LIMIT || !ds_local(x) || !ds_local(y) || !ds_local(z) {
        ds_error(p,1);return -1;
    }
    store64(p+96,0);
    game_vector(destruction_point(p,n),x,y,z);
    store64(p,n+1);
    return n;
}
fn ds_weld(p,x,y,z){
    let i=0;
    while i<load64(p) {
        let v=destruction_point(p,i);
        if game_x(v)==x && game_y(v)==y && game_z(v)==z {return i;}
        i=i+1;
    }
    return destruction_vertex(p,x,y,z);
}
fn destruction_begin_face(p,material){
    if !p {return 0;}
    let i=load64(p+8);
    if i>=DS_LIMIT {return ds_error(p,2);}
    store64(p+96,0);
    let f=destruction_face(p,i);
    store64(f+24,load64(p+16));store64(f+32,0);store64(f+40,material);
    return f;
}
fn destruction_corner(p,f,id){
    if !p {return 0;}
    if !f || f!=destruction_face(p,load64(p+8)) || id<0 || id>=load64(p) {return ds_error(p,3);}
    let k=load64(p+16);let n=load64(f+32);
    if k>=DS_LIMIT*4 {return ds_error(p,3);}
    if n && load64(destruction_index(p,k-1))==id {return 0;}
    store64(destruction_index(p,k),id);store64(p+16,k+1);store64(f+32,n+1);return 1;
}
fn destruction_end_face(p,f){
    if !p || !f || f!=destruction_face(p,load64(p+8)) {return 0;}
    let n=load64(f+32);let first=load64(f+24);
    if n>1 && load64(destruction_index(p,first))==load64(destruction_index(p,first+n-1)) {
        n=n-1;store64(p+16,first+n);store64(f+32,n);
    }
    if n<3 {store64(p+16,first);return 0;}
    store64(p+8,load64(p+8)+1);
    return 1;
}
fn ds_bounds(p){
    let i=0;
    while i<3 {
        let k=i*8;let u=load64(destruction_point(p,0)+k);let v=u;let j=1;
        while j<load64(p) {
            let t=load64(destruction_point(p,j)+k);
            u=game_min(u,t);v=game_max(v,t);j=j+1;
        }
        store64(p+24+k,u);store64(p+48+k,v);i=i+1;
    }
}
fn ds_dot(v,x,y,z){return game_x(v)*x+game_y(v)*y+game_z(v)*z;}
fn ds_width(p,k){return load64(p+48+k)-load64(p+24+k);}
// Split the solid into tetrahedra about an interior point. The first
// moments give the true volume centroid. Integrate the inertia tensor
// about that centroid in a second pass, using cm to keep sums in 64 bits.
fn ds_tetra_volume(o,a,b,c){
    let x=game_x(a)-game_x(o);let y=game_y(a)-game_y(o);let z=game_z(a)-game_z(o);
    let u=game_x(b)-game_x(o);let v=game_y(b)-game_y(o);let w=game_z(b)-game_z(o);
    let r=game_x(c)-game_x(o);let s=game_y(c)-game_y(o);let t=game_z(c)-game_z(o);
    return game_abs(x*(v*t-w*s)+y*(w*r-u*t)+z*(u*s-v*r));
}
// The intact hull needs only a reference volume. Fan the convex skin
// about its first vertex, then integrate inertia on the cuts only.
fn ds_volume6(p){
    let keel=destruction_point(p,0);let total=0;let i=0;
    while i<load64(p+8) {
        let f=destruction_face(p,i);let a=destruction_face_point(p,f,0);let j=2;
        while j<load64(f+32) {
            total=total+ds_tetra_volume(keel,a,destruction_face_point(p,f,j-1),destruction_face_point(p,f,j));
            j=j+1;
        }
        i=i+1;
    }
    return total;
}
fn ds_tetra_moment(o,a,b,c){
    let x=(load64(a)-load64(o))/10;let y=(load64(b)-load64(o))/10;let z=(load64(c)-load64(o))/10;
    return x*x+y*y+z*z+x*y+x*z+y*z;
}
fn ds_tetra_product(o,a,b,c,i,j){
    let x=(load64(a+i)-load64(o+i))/10;let y=(load64(b+i)-load64(o+i))/10;let z=(load64(c+i)-load64(o+i))/10;
    let u=(load64(a+j)-load64(o+j))/10;let v=(load64(b+j)-load64(o+j))/10;let w=(load64(c+j)-load64(o+j))/10;
    return (x+y+z)*(u+v+w)+x*u+y*v+z*w;
}
fn ds_measure(p){
    if ds_solid_error(p) {return 0;}
    let o=p+72;let i=0;let x=0;let y=0;let z=0;
    while i<load64(p) {
        let v=destruction_point(p,i);x=x+game_x(v);y=y+game_y(v);z=z+game_z(v);i=i+1;
    }
    let n=load64(p);if n<4 {return ds_error(p,4);}
    game_vector(o,x/n,y/n,z/n);x=0;y=0;z=0;
    // At building scale even a valid solid can exceed a signed word
    // when multiplied by its offset from the model origin. Scale only
    // the moment weights. Keep the full mm^3 volume for mass allocation.
    let bound=6*ds_width(p,0)*ds_width(p,8)*ds_width(p,16);
    let unit=1;
    if bound>14000000000000 {
        let extent=1;i=0;
        while i<48 {extent=game_max(extent,game_abs(load64(p+24+i)));i=i+8;}
        unit=1+bound/(8500000000000000000/(3*extent));
    }
    let vol=0;let sum=0;i=0;
    while i<load64(p+8) {
        let f=destruction_face(p,i);let a=destruction_face_point(p,f,0);
        let nx=0;let ny=0;let nz=0;let k=2;
        while k<load64(f+32) {
            let b=destruction_face_point(p,f,k-1);let c=destruction_face_point(p,f,k);
            let u=game_x(b)-game_x(a);let v=game_y(b)-game_y(a);let w=game_z(b)-game_z(a);
            let r=game_x(c)-game_x(a);let s=game_y(c)-game_y(a);let t=game_z(c)-game_z(a);
            nx=nx+v*t-w*s;ny=ny+w*r-u*t;nz=nz+u*s-v*r;
            let d=ds_tetra_volume(o,a,b,c);vol=vol+d;
            d=d/unit;sum=sum+d;
            x=x+d*(game_x(a)+game_x(b)+game_x(c));
            y=y+d*(game_y(a)+game_y(b)+game_y(c));
            z=z+d*(game_z(a)+game_z(b)+game_z(c));
            k=k+1;
        }
        if ds_dot(o,nx,ny,nz)>ds_dot(a,nx,ny,nz) {nx= -nx;ny= -ny;nz= -nz;}
        game_vector(f,nx,ny,nz);
        if !fixed3_normalize(f) {return ds_error(p,5);}
        i=i+1;
    }
    if !sum {return ds_error(p,6);}
    game_vector(o,(x/sum+game_x(o))/4,(y/sum+game_y(o))/4,(z/sum+game_z(o))/4);
    store64(p+96,vol);
    let radius=0;
    i=0;while i<n {radius=game_max(radius,ds_distance(o,destruction_point(p,i)));i=i+1;}
    store64(p+104,radius);
    // Each second moment is bounded by twelve squared radii per
    // weight, including both terms on a diagonal and the cross terms.
    let r=1+radius/10;
    unit=1+(vol/1000)/(8500000000000000000/(12*r*r));
    i=0;x=0;y=0;z=0;let yz=0;let zx=0;let xy=0;
    while i<load64(p+8) {
        let f=destruction_face(p,i);let a=destruction_face_point(p,f,0);let k=2;
        while k<load64(f+32) {
            let b=destruction_face_point(p,f,k-1);let c=destruction_face_point(p,f,k);
            let weight=ds_tetra_volume(o,a,b,c)/(1000*unit);
            x=x+weight*ds_tetra_moment(o,a,b,c);
            y=y+weight*ds_tetra_moment(o+8,a+8,b+8,c+8);
            z=z+weight*ds_tetra_moment(o+16,a+16,b+16,c+16);
            yz=yz-weight*ds_tetra_product(o,a,b,c,8,16);
            zx=zx-weight*ds_tetra_product(o,a,b,c,16,0);
            xy=xy-weight*ds_tetra_product(o,a,b,c,0,8);
            k=k+1;
        }
        i=i+1;
    }
    let denom=game_max(1,vol/(100*unit));
    game_vector(p+112,(y+z)/denom,(x+z)/denom,(x+y)/denom);
    game_vector(p+136,yz/(denom*2),zx/(denom*2),xy/(denom*2));
    return vol;
}


// Check user-supplied topology before the clipper assumes a watertight
// convex shell. Each undirected edge must have exactly one other owner.
// This check runs at authoring time only, never on a solver step.
fn ds_closed(p){
    if load64(p+16)!=2*(destruction_vertices(p)+destruction_faces(p)-2) {return 0;}
    let i=0;
    while i<destruction_faces(p){
        let f=destruction_face(p,i);let n=destruction_corners(f);let j=0;
        let a=destruction_face_point(p,f,n-1);
        while j<n {
            let b=destruction_face_point(p,f,j);let owners=0;let k=0;
            while k<destruction_faces(p){
                if k!=i {
                    let g=destruction_face(p,k);let m=destruction_corners(g);let l=0;
                    let c=destruction_face_point(p,g,m-1);
                    while l<m {
                        let d=destruction_face_point(p,g,l);
                        if (a==c && b==d) || (a==d && b==c) {owners=owners+1;}
                        c=d;l=l+1;
                    }
                }
                k=k+1;
            }
            if owners!=1 {return 0;}
            a=b;j=j+1;
        }
        i=i+1;
    }
    return 1;
}
fn ds_convex(p){
    // Allow a few mm of rounding on manually rotated faces.
    let i=0;
    while i<destruction_faces(p){
        let f=destruction_face(p,i);let o=destruction_face_point(p,f,0);
        let plane=ds_dot(f,game_x(o),game_y(o),game_z(o));let k=0;
        while k<destruction_vertices(p) {
            let v=destruction_point(p,k);
            if ds_dot(f,game_x(v),game_y(v),game_z(v))>plane+3000000 {return 0;}
            k=k+1;
        }
        k=1;
        while k<destruction_corners(f) {
            let v=destruction_face_point(p,f,k);
            if ds_dot(f,game_x(v),game_y(v),game_z(v))<plane-3000000 {return 0;}
            k=k+1;
        }
        i=i+1;
    }
    return 1;
}
// Finalize a manually built convex collider. Vertices are indexed from
// zero. Supply one ordered loop per face, with either winding.
fn destruction_finish(p){
    if !p || load64(p)<4 || load64(p+8)<4 || ds_solid_error(p) {return 0;}
    store64(p+96,0);
    if !ds_closed(p) {return ds_error(p,7);}
    ds_bounds(p);
    let volume=ds_measure(p);if !volume {return 0;}
    if !ds_convex(p) {store64(p+96,0);return ds_error(p,8);}
    return volume;
}
fn ds_quad(p,a,b,c,d){
    let f=destruction_begin_face(p,0);
    destruction_corner(p,f,a);destruction_corner(p,f,b);
    destruction_corner(p,f,c);destruction_corner(p,f,d);
    return destruction_end_face(p,f);
}
// Centre and half extents. X is the low bit, then Y and Z.
fn ds_box(p,cx,cy,cz,hx,hy,hz){
    if hx<1 || hy<1 || hz<1 || hx>200000 || hy>200000 || hz>200000 {return 0;}
    if !destruction_solid_reset(p) {return 0;}
    let i=0;
    while i<8 {
        let x=hx;let y=hy;let z=hz;
        if !(i&1) {x= -x;}if !(i&2) {y= -y;}if !(i&4) {z= -z;}
        if destruction_vertex(p,cx+x,cy+y,cz+z)<0 {return 0;}
        i=i+1;
    }
    ds_quad(p,0,4,6,2);ds_quad(p,1,3,7,5);ds_quad(p,0,1,5,4);
    ds_quad(p,2,6,7,3);ds_quad(p,0,2,3,1);ds_quad(p,4,5,7,6);
    ds_bounds(p);return 1;
}
fn destruction_box(p,cx,cy,cz,hx,hy,hz){
    if !ds_box(p,cx,cy,cz,hx,hy,hz) {return 0;}
    return ds_measure(p);
}
