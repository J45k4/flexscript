// Append-only procedural fields. Children always precede their parents.
// Fields have no mutable evaluation state. All geometry is in Q16 metres.
import "mesh.flex";
import "grid.flex";

fn geo_invalid() {return 9223372036854775807;}
fn geo_graph_new(capacity) {
    if capacity<1 || capacity>65536 {return 0;}
    let g=gx_alloc(16+capacity*160);if g {store64(g,capacity);}return g;
}
fn geo_graph_count(g) {if !g {return 0;}return load64(g+8);}
fn geo_graph_free(g) {
    if !g {return 0;}
    let i=0;while i<load64(g+8) {
        let f=g+16+i*160;let kind=load64(f+8);
        if kind==7 {gx_mesh_drop(load64(f+64));}
        if kind==8 {geo_grid_free(load64(f+64));}
        if kind==9 {gx_drop(load64(f+64),load64(f+72)*48);}
        i=i+1;
    }
    return gx_drop(g,16+load64(g)*160);
}
fn gx_member(g,f) {
    return g && f>=g+16 && f<g+16+160*load64(g+8) && (f-g-16)%160==0;
}
// Header: owner, kind, children, depth, expanded work, slope bound, ID.
// Bytes 64..143 are parameters, 144 holds a rounding allowance for pruning.
fn gx_node(g,kind,a,b,id) {
    if !g || load64(g+8)>=load64(g) || (a && !gx_member(g,a)) || (b && !gx_member(g,b)) {return 0;}
    let depth=1;let work=1;let slope=1;let error=4;
    if a {
        depth=1+load64(a+32);work=work+load64(a+40);
        slope=load64(a+48);error=load64(a+144)+2;
    }
    if b {
        depth=gx_max(depth,1+load64(b+32));work=work+load64(b+40);
        slope=gx_max(slope,load64(b+48));error=gx_max(error,load64(b+144)+2);
    }
    if depth>128 || work>4096 {return 0;}
    let f=g+16+160*load64(g+8);store64(g+8,load64(g+8)+1);
    gx_xyz(f,g,kind,a);gx_xyz(f+24,b,depth,work);store64(f+48,slope);store64(f+56,id);
    store64(f+144,error);return f;
}
fn gx_leaf(g,kind,x,y,z,r,material) {
    if !gx_xyz_ok(x,y,z) || !gx_size(r) || material<=0 {return 0;}
    let f=gx_node(g,kind,0,0,material);
    if f {gx_xyz(f+64,x,y,z);store64(f+88,r);}return f;
}
fn geo_sphere(g,x,y,z,r,material) {return gx_leaf(g,1,x,y,z,r,material);}
fn geo_box(g,x,y,z,hx,hy,hz,material) {
    if !gx_size(hy) || !gx_size(hz) {return 0;}
    let f=gx_leaf(g,2,x,y,z,hx,material);
    if f {store64(f+96,hy);store64(f+104,hz);}return f;
}
fn geo_cylinder(g,x,y,z,r,halfHeight,material) {
    if !gx_size(halfHeight) {return 0;}
    let f=gx_leaf(g,3,x,y,z,r,material);if f {store64(f+96,halfHeight);}return f;
}
fn geo_capsule(g,ax,ay,az,bx,by,bz,r,material) {
    if !gx_xyz_ok(bx,by,bz) {return 0;}
    let f=gx_leaf(g,4,ax,ay,az,r,material);
    if f {gx_xyz(f+96,bx-ax,by-ay,bz-az);}return f;
}
fn geo_torus(g,x,y,z,major,minor,material) {
    if !gx_size(minor) || minor>=major {return 0;}
    let f=gx_leaf(g,5,x,y,z,major,material);if f {store64(f+96,minor);}return f;
}
fn geo_plane(g,x,y,z,nx,ny,nz,material) {
    if !gx_xyz_ok(nx,ny,nz) || (!nx && !ny && !nz) {return 0;}
    let f=gx_leaf(g,6,x,y,z,1,material);if f {gx_unit(f+88,nx,ny,nz,1073741824);}return f;
}
fn geo_mesh_field(g,triangles,count,solid) {
    if !g || load64(g+8)>=load64(g) {return 0;}
    let idx=gx_mesh_build(triangles,count,solid);if !idx {return 0;}
    let f=gx_node(g,7,0,0,0);store64(f+64,idx);store64(f+144,16);return f;
}
fn geo_grid_field(g,v,backgroundMaterial) {
    if !g || load64(g+8)>=load64(g) || !v || backgroundMaterial<1 {return 0;}
    let copy=geo_grid_clone(v);if !copy {return 0;}
    let f=gx_node(g,8,0,0,backgroundMaterial);store64(f+64,copy);
    // Outside this padded brick box even trilinear interpolation gives the
    // constant background. Keep its support for sparse field extraction.
    let b=load64(copy+40);let step=geo_grid_step(copy);let first=1;
    while b {
        let k=0;while k<24 {
            let origin=4*load64(b+k)*step;let p=f+72+k;
            if first || origin-step<load64(p) {store64(p,origin-step);}
            if first || origin+4*step>load64(p+24) {store64(p+24,origin+4*step);}
            k=k+8;
        }
        first=0;b=load64(b+32);
    }
    // Each axis can change by at most twice the band within one sample.
    store64(f+48,1+4*geo_grid_band(v)/geo_grid_step(v));store64(f+144,6);return f;
}

fn gx_sites_ok(sites,n) {
    if !sites || n<1 || n>1024 {return 0;}
    let i=0;while i<n {
        let p=sites+24*i;if !gx_point_ok(p) {return 0;}
        let j=0;while j<i {if gx_same(p,sites+j*24) {return 0;}j=j+1;}
        i=i+1;
    }
    return 1;
}
fn gx_bisector(p,a,b) {
    gx_unit(p,load64(b)-load64(a),load64(b+8)-load64(a+8),load64(b+16)-load64(a+16),1073741824);
    return gx_xyz(p+24,load64(a)+load64(b),load64(a+8)+load64(b+8),load64(a+16)+load64(b+16));
}
fn gx_cell_dot(p,x,y,z) {
    return gx_dot(p,2*x-load64(p+24),2*y-load64(p+32),2*z-load64(p+40));
}
fn gx_cell_planes(planes,sites,n,index) {
    let i=0;let q=planes;
    while i<n {
        if i!=index {gx_bisector(q,sites+24*index,sites+24*i);q=q+48;}
        i=i+1;
    }
    return planes;
}
// Intersect a source field with the half-spaces of one Voronoi site.
// Inset is per piece: two adjacent fragments have a gap of 2*inset.
fn geo_voronoi(g,source,sites,n,index,inset,material) {
    if !gx_member(g,source) || !gx_sites_ok(sites,n) || index<0 || index>=n ||
        inset<0 || !gx_coord(inset) || material<1 {return 0;}
    if n==1 {return source;}
    let planes=gx_alloc((n-1)*48);if !planes {return 0;}
    let f=gx_node(g,9,source,0,material);if !f {return gx_drop(planes,(n-1)*48);}
    gx_cell_planes(planes,sites,n,index);
    gx_xyz(f+64,planes,n-1,inset);return f;
}
fn gx_boolean(g,kind,a,b,blend,cut) {
    if !a || !b || !gx_coord(blend) || blend<0 || cut<0 {return 0;}
    let f=gx_node(g,kind,a,b,cut);if f {store64(f+64,blend);}return f;
}
fn geo_union(g,a,b) {return gx_boolean(g,10,a,b,0,0);}
fn geo_intersection(g,a,b) {return gx_boolean(g,11,a,b,0,0);}
fn geo_difference(g,a,b,cut) {return gx_boolean(g,12,a,b,0,cut);}
fn geo_smooth_union(g,a,b,blend) {return gx_boolean(g,10,a,b,blend,0);}
fn geo_smooth_intersection(g,a,b,blend) {return gx_boolean(g,11,a,b,blend,0);}
fn geo_smooth_difference(g,a,b,blend,cut) {return gx_boolean(g,12,a,b,blend,cut);}
fn geo_offset(g,a,amount) {
    if !a || !gx_coord(amount) {return 0;}
    let f=gx_node(g,13,a,0,0);if f {store64(f+64,amount);}return f;
}
fn geo_shell(g,a,halfThickness) {
    if !a || !gx_size(halfThickness) {return 0;}
    let f=gx_node(g,14,a,0,0);if f {store64(f+64,halfThickness);}return f;
}
fn geo_material(g,a,material) {
    if !a || material<1 {return 0;}return gx_node(g,15,a,0,material);
}
fn geo_translate(g,a,x,y,z) {
    if !a || !gx_xyz_ok(x,y,z) {return 0;}
    let f=gx_node(g,16,a,0,0);if f {gx_xyz(f+64,x,y,z);}return f;
}
fn geo_scale(g,a,scale) {
    if !a || scale<1 || scale>16777216 {return 0;}
    let f=gx_node(g,17,a,0,0);
    if f {
        store64(f+64,scale);
        let err=gx_min(1073741824,load64(f+144)+load64(f+48)*2);
        store64(f+144,gx_min(1073741824,2+err*scale/65536));
    }
    return f;
}
// Euler angles in millidegrees, applied to the object in X,Y,Z order.
fn geo_rotate(g,a,x,y,z) {
    if !a {return 0;}
    let f=gx_node(g,18,a,0,0);
    if f {
        x=x%360000;y=y%360000;z=z%360000;
        gx_xyz(f+64,fixed3_cos(x),fixed3_sin(x),fixed3_cos(y));
        gx_xyz(f+88,fixed3_sin(y),fixed3_cos(z),fixed3_sin(z));
        store64(f+48,gx_min(1073741824,1+load64(f+48)+load64(f+48)/10000));
        store64(f+144,gx_min(1073741824,load64(f+144)+8*load64(f+48)));
    }
    return f;
}
// Fold the positive side of an axis onto the negative side. Mask X=1,Y=2,Z=4.
fn geo_mirror(g,a,axes) {
    if !a || axes<1 || axes>7 {return 0;}
    let f=gx_node(g,19,a,0,0);if f {store64(f+64,axes);}return f;
}
fn geo_noise(g,a,period,amplitude,seed) {
    if !a || !gx_size(period) || !gx_size(amplitude) {return 0;}
    let f=gx_node(g,20,a,0,0);
    if f {
        gx_xyz(f+64,period,amplitude,seed);
        store64(f+48,gx_min(1073741824,load64(f+48)+1+6*amplitude/period));
        store64(f+144,load64(f+144)+8);
    }
    return f;
}

fn gx_fade(t) {
    let v=gx_round(t*t,1073741824);
    return gx_round(v*(3221225472-2*t),1073741824);
}
fn gx_noise_row(i,j,k,t,seed) {
    let a=(gx_hash(i+seed,j,k)&0x7fffffff)-1073741824;
    let b=(gx_hash(i+1+seed,j,k)&0x7fffffff)-1073741824;
    return gx_lerp(a,b,t);
}
fn gx_noise_eval(p,x,y,z) {
    let span=load64(p);let seed=load64(p+16);
    let i=gx_floor(x,span);let j=gx_floor(y,span);let k=gx_floor(z,span);
    let t=gx_fade(gx_fraction(x-i*span,span));let u=gx_fade(gx_fraction(y-j*span,span));
    let v=gx_fade(gx_fraction(z-k*span,span));
    let a=gx_lerp(gx_noise_row(i,j,k,t,seed),gx_noise_row(i,j+1,k,t,seed),u);
    let b=gx_lerp(gx_noise_row(i,j,k+1,t,seed),gx_noise_row(i,j+1,k+1,t,seed),u);
    return gx_round(gx_lerp(a,b,v)*load64(p+8),1073741824);
}
fn gx_box_distance(x,y,z) {
    return gx_len(gx_max(0,x),gx_max(0,y),gx_max(0,z))+gx_min(0,gx_max(x,gx_max(y,z)));
}
fn gx_primitive(kind,p,x,y,z) {
    x=x-load64(p);y=y-load64(p+8);z=z-load64(p+16);let r=load64(p+24);
    if kind==1 {return gx_len(x,y,z)-r;}
    if kind==2 {return gx_box_distance(gx_abs(x)-r,gx_abs(y)-load64(p+32),gx_abs(z)-load64(p+40));}
    if kind==3 {return gx_box_distance(gx_len(x,0,z)-r,gx_abs(y)-load64(p+32),-1073741824);}
    if kind==4 {return gx_sqrt(gx_segment2(x,y,z,load64(p+32),load64(p+40),load64(p+48)))-r;}
    if kind==5 {return gx_len(gx_len(x,0,z)-r,y,0)-load64(p+32);}
    return gx_round(gx_dot(p+24,x,y,z),1073741824);
}
fn gx_combine(kind,a,b,blend) {
    let h=gx_max(0,blend-gx_abs(a-b));let correction=0;
    if h {correction=gx_round(h*h,4*blend);}
    if kind==10 {return gx_min(a,b)-correction;}return gx_max(a,b)+correction;
}
fn gx_eval(f,x,y,z,mat) {
    if gx_largest(x,y,z)>536870912 {return geo_invalid();}
    let kind=load64(f+8);let p=f+64;let a=load64(f+16);let id=load64(f+56);
    if kind<=6 {
        if mat {store64(mat,id);}return gx_primitive(kind,p,x,y,z);
    }
    if kind==7 {return gx_mesh_eval(load64(p),x,y,z,mat);}
    if kind==8 {
        let d=gx_grid_eval(load64(p),x,y,z,mat);if mat && !load64(mat) {store64(mat,id);}return d;
    }
    if kind==16 {return gx_eval(a,x-load64(p),y-load64(p+8),z-load64(p+16),mat);}
    if kind==17 {
        let scale=load64(p);
        let d=gx_eval(a,gx_round(x*65536,scale),gx_round(y*65536,scale),gx_round(z*65536,scale),mat);
        if d==geo_invalid() {return d;}
        return gx_clamp(gx_round(d*scale,65536),-1073741824,1073741824);
    }
    if kind==18 {
        let u=gx_round(x*load64(p+32)+y*load64(p+40),1000000);
        let v=gx_round(y*load64(p+32)-x*load64(p+40),1000000);
        let w=gx_round(z*load64(p+16)+u*load64(p+24),1000000);
        x=gx_round(u*load64(p+16)-z*load64(p+24),1000000);
        y=gx_round(v*load64(p)+w*load64(p+8),1000000);
        z=gx_round(w*load64(p)-v*load64(p+8),1000000);
        return gx_eval(a,x,y,z,mat);
    }
    if kind==19 {
        let axes=load64(p);
        if axes&1 {x=gx_abs(x);}if axes&2 {y=gx_abs(y);}if axes&4 {z=gx_abs(z);}
        return gx_eval(a,x,y,z,mat);
    }
    let d=gx_eval(a,x,y,z,mat);if d==geo_invalid() {return d;}
    if kind==9 {
        let q=load64(p);let end=q+load64(p+8)*48;
        while q<end {
            let plane=gx_round(gx_cell_dot(q,x,y,z),2147483648)+load64(p+16);
            if plane>d {d=plane;if mat {store64(mat,id);}}
            q=q+48;
        }
        return d;
    }
    if kind<=12 {
        let previous=0;if mat {previous=load64(mat);}
        let b=gx_eval(load64(f+24),x,y,z,mat);if b==geo_invalid() {return b;}
        if kind==12 {b= -b;if mat && id {store64(mat,id);}}
        if mat && ((kind==10 && d<=b) || (kind!=10 && d>=b)) {store64(mat,previous);}
        return gx_combine(kind,d,b,load64(p));
    }
    if kind==13 {return d-load64(p);}
    if kind==14 {return gx_abs(d)-load64(p);}
    if kind==15 {if mat {store64(mat,id);}return d;}
    return d-gx_noise_eval(p,x,y,z);
}
fn geo_distance(f,x,y,z) {
    if !f || !gx_xyz_ok(x,y,z) {return geo_invalid();}
    return gx_eval(f,x,y,z,0);
}
fn geo_sample(f,x,y,z,out) {
    if !f || !out || !gx_xyz_ok(x,y,z) {return 0;}
    let d=gx_eval(f,x,y,z,out+8);if d==geo_invalid() {return 0;}
    store64(out,d);return 1;
}
fn geo_normal(f,x,y,z,step,out) {
    if !f || !out || !gx_size(step) || !gx_xyz_ok(x,y,z) {return 0;}
    let a=gx_eval(f,x+step,y,z,0);let b=gx_eval(f,x-step,y,z,0);
    let c=gx_eval(f,x,y+step,z,0);let d=gx_eval(f,x,y-step,z,0);
    let e=gx_eval(f,x,y,z+step,0);let h=gx_eval(f,x,y,z-step,0);
    if a==geo_invalid() || b==geo_invalid() || c==geo_invalid() ||
        d==geo_invalid() || e==geo_invalid() || h==geo_invalid() {return 0;}
    return gx_unit(out,a-b,c-d,e-h,65536)!=0;
}
// Conservative change over a region of radius r. Saturate very large
// estimates rather than risking an incorrect skip for a steep field.
fn gx_reach(f,r) {
    if load64(f+48)>=1073741824 || load64(f+144)>=1073741824 {return 1<<60;}
    return load64(f+48)*r+load64(f+144);
}
// A clamped grid has a flat exterior, so a centre-distance test alone
// cannot rule out large empty regions. Intersection, cut and Voronoi nodes
// cannot extend their left child's support.
fn gx_outside_grid(f,x,y,z,r,margin) {
    let kind=load64(f+8);
    while kind==9 || kind==11 || kind==12 || kind==15 {
        f=load64(f+16);kind=load64(f+8);
    }
    if kind!=8 || margin>geo_grid_band(load64(f+64)) {return 0;}
    return !geo_grid_bricks(load64(f+64)) || x+r<load64(f+72) || y+r<load64(f+80) ||
        z+r<load64(f+88) || x-r>load64(f+96) || y-r>load64(f+104) || z-r>load64(f+112);
}
