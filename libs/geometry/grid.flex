// Global lattice at (i,j,k)*step. The background is (+band,0). A hashed
// 4^3 brick is either a constant pair or 64 pairs with X varying fastest.
// Floor division via arithmetic shifts keeps negative bricks contiguous.
import "core.flex";

fn geo_grid_new(step,band) {
    if !gx_size(step) || !gx_size(band) {return 0;}
    let pool=gx_pool();let v=gx_take(pool,64);let buckets=gx_take(pool,128*8);
    if !v || !buckets {return gx_release(pool);}
    gx_xyz(v,pool,step,band);store64(v+24,buckets);store64(v+32,127);return v;
}
fn geo_grid_free(v) {if v {gx_release(load64(v));}return 0;}
fn geo_grid_step(v) {if !v {return 0;}return load64(v+8);}
fn geo_grid_band(v) {if !v {return 0;}return load64(v+16);}
fn geo_grid_bricks(v) {if !v {return 0;}return load64(v+48);}
fn geo_grid_dense(v) {if !v {return 0;}return load64(v+56);}
fn gx_bucket(v,x,y,z) {return load64(v+24)+8*(gx_hash(x,y,z)&load64(v+32));}
fn gx_expand_buckets(v) {
    let n=2*(load64(v+32)+1);let buckets=gx_take(load64(v),8*n);
    if !buckets {return 0;}store64(v+24,buckets);store64(v+32,n-1);
    let b=load64(v+40);
    while b {
        let slot=gx_bucket(v,load64(b),load64(b+8),load64(b+16));
        store64(b+24,load64(slot));store64(slot,b);b=load64(b+32);
    }
    return 1;
}
fn gx_brick(v,x,y,z,create) {
    let slot=gx_bucket(v,x,y,z);let p=load64(slot);
    while p {
        if load64(p)==x && load64(p+8)==y && load64(p+16)==z {return p;}
        p=load64(p+24);
    }
    if !create {return 0;}
    if load64(v+48)>load64(v+32) {
        if !gx_expand_buckets(v) {return 0;}slot=gx_bucket(v,x,y,z);
    }
    p=gx_take(load64(v),64);if !p {return 0;}
    gx_xyz(p,x,y,z);gx_xyz(p+24,load64(slot),load64(v+40),load64(v+16));
    store64(slot,p);store64(v+40,p);store64(v+48,load64(v+48)+1);return p;
}
fn gx_dense(v,b) {
    let data=gx_take(load64(v),1024);if !data {return 0;}
    store64(b+56,data);store64(v+56,load64(v+56)+1);return data;
}
fn gx_brick_pair(b,k) {
    let data=load64(b+56);if !data {return b+40;}return data+k*16;
}
fn gx_local(i,j,k) {return (i&3)+4*(j&3)+16*(k&3);}
fn gx_voxel(v,i,j,k,mat) {
    let b=gx_brick(v,i>>2,j>>2,k>>2,0);
    if !b {if mat {store64(mat,0);}return load64(v+16);}
    let p=gx_brick_pair(b,gx_local(i,j,k));
    if mat {store64(mat,load64(p+8));}return load64(p);
}
fn gx_pair(p,d,m,band) {
    if d>=band {d=band;m=0;}
    if d< -band {d= -band;}
    store64(p,d);store64(p+8,m);return p;
}
fn gx_grid_index(v,i,j,k) {
    if !v {return 0;}let n=268435456/load64(v+8);
    return i>= -n && i<=n && j>= -n && j<=n && k>= -n && k<=n;
}
fn geo_grid_get(v,i,j,k,out) {
    if !out || !gx_grid_index(v,i,j,k) {return 0;}
    store64(out,gx_voxel(v,i,j,k,out+8));return 1;
}
fn geo_grid_set(v,i,j,k,d,material) {
    if !gx_grid_index(v,i,j,k) || material<0 || (!material && d<load64(v+16)) {return 0;}
    let band=load64(v+16);
    if d>=band {d=band;material=0;}
    if d< -band {d= -band;}
    let b=gx_brick(v,i>>2,j>>2,k>>2,d<band);
    if !b {return d==band;}
    if !load64(b+56) {
        if load64(b+40)==d && load64(b+48)==material {return 1;}
        let data=gx_dense(v,b);if !data {return 0;}
        let q=0;while q<1024 {gx_copy(data+q,b+40,16);q=q+16;}
    }
    gx_pair(gx_brick_pair(b,gx_local(i,j,k)),d,material,band);return 1;
}
// Bulk construction uses one scratch brick. Every location is written once,
// so empty bricks can disappear and constant interiors stay compressed.
fn gx_pack_brick(v,x,y,z,src) {
    let d=load64(src);let m=load64(src+8);let k=16;
    while k<1024 && load64(src+k)==d && load64(src+k+8)==m {k=k+16;}
    if k==1024 && d==load64(v+16) {return 1;}
    let b=gx_brick(v,x,y,z,1);if !b {return 0;}
    if k<1024 {
        let data=gx_dense(v,b);if !data {return 0;}
        gx_copy(data,src,1024);
    }else {gx_copy(b+40,src,16);}
    return 1;
}
fn gx_copy_brick(dst,b) {
    if load64(b+56) {
        return gx_pack_brick(dst,load64(b),load64(b+8),load64(b+16),load64(b+56));
    }
    if load64(b+40)==load64(dst+16) {return 1;}
    let p=gx_brick(dst,load64(b),load64(b+8),load64(b+16),1);
    if !p {return 0;}gx_copy(p+40,b+40,16);return 1;
}
fn geo_grid_clone(v) {
    if !v {return 0;}
    let out=geo_grid_new(load64(v+8),load64(v+16));if !out {return 0;}
    let b=load64(v+40);while b {
        if !gx_copy_brick(out,b) {return geo_grid_free(out);}b=load64(b+32);
    }
    return out;
}

fn gx_grid_row(v,i,j,k,t) {
    let a=gx_voxel(v,i,j,k,0);if !t {return a;}
    return gx_lerp(a,gx_voxel(v,i+1,j,k,0),t);
}
fn gx_grid_slice(v,i,j,k,t,u) {
    let a=gx_grid_row(v,i,j,k,t);if !u {return a;}
    return gx_lerp(a,gx_grid_row(v,i,j+1,k,t),u);
}
fn gx_grid_eval(v,x,y,z,material) {
    let step=load64(v+8);let i=gx_floor(x,step);let j=gx_floor(y,step);let k=gx_floor(z,step);
    let a=x-i*step;let b=y-j*step;let c=z-k*step;
    let t=gx_fraction(a,step);let u=gx_fraction(b,step);
    let d=gx_grid_slice(v,i,j,k,t,u);
    if c {d=gx_lerp(d,gx_grid_slice(v,i,j,k+1,t,u),gx_fraction(c,step));}
    if material {
        // IDs are categorical. Use the closest contributing labelled corner.
        let best=9223372036854775807;let m=0;let q=0;
        while q<8 {
            let r=q&1;let s=(q>>1)&1;let h=q>>2;
            let dx=a-step*r;let dy=b-step*s;let dz=c-step*h;
            let dist=dx*dx+dy*dy+dz*dz;
            if dist<best && (!r || a) && (!s || b) && (!h || c) {
                gx_voxel(v,i+r,j+s,k+h,material);
                if load64(material) {m=load64(material);best=dist;}
            }
            q=q+1;
        }
        store64(material,m);
    }
    return d;
}
fn geo_grid_sample(v,x,y,z,out) {
    if !v || !out || !gx_xyz_ok(x,y,z) {return 0;}
    store64(out,gx_grid_eval(v,x,y,z,out+8));return 1;
}

// A caller-owned two-word cursor iterates the labelled narrow band and
// interior without scanning the empty space between disconnected objects.
fn geo_grid_begin(v,cursor) {
    if !v || !cursor {return 0;}
    store64(cursor,load64(v+40));store64(cursor+8,0);return 1;
}
fn geo_grid_next(cursor,out) {
    if !cursor || !out {return 0;}
    let b=load64(cursor);let t=load64(cursor+8);
    while b {
        while t<64 {
            let pair=gx_brick_pair(b,t);
            if load64(pair+8) {
                gx_xyz(out,load64(b)*4+(t&3),load64(b+8)*4+((t>>2)&3),load64(b+16)*4+(t>>4));
                gx_copy(out+24,pair,16);store64(cursor,b);store64(cursor+8,t+1);return 1;
            }
            t=t+1;
        }
        b=load64(b+32);t=0;
    }
    store64(cursor,0);return 0;
}
// Four words per fog sample for asset_vdb_write: lattice XYZ and Q16
// density. Pass out=0 for a count before allocating the output buffer.
fn geo_grid_fog(v,width,out,capacity) {
    if !v || width<0 || width>geo_grid_band(v) || capacity<0 {return -1;}
    let cursor=gx_alloc(56);if !cursor {return -1;}
    let sample=cursor+16;let n=0;geo_grid_begin(v,cursor);
    while geo_grid_next(cursor,sample) {
        let d=load64(sample+24);let density=0;
        if d<width {
            density=65536;
            if width && d> -width {density=gx_round((width-d)*65536,2*width);}
        }
        if density {
            if out {
                if n>=capacity {gx_drop(cursor,56);return -1;}
                gx_copy(out+n*32,sample,24);store64(out+n*32+24,density);
            }
            n=n+1;
        }
    }
    gx_drop(cursor,56);return n;
}
