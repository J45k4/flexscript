// Device-independent static mesh storage. No renderer or foreign library needed.
// Native Linux ownership: each mesh owns its arrays. Immutable strings, node
// metadata and encoded images can be shared with derived meshes.
import "../../lib/gpu.flex";
import "../math/fixed3.flex";

fn ax_abs(x) {if x<0 {return -x;}return x;}
fn ax_min(a,b) {if a<b {return a;}return b;}
fn ax_max(a,b) {if a>b {return a;}return b;}
fn ax_clamp(x,lo,hi) {return ax_max(lo,ax_min(hi,x));}
fn ax_coord(x) {return x>=-137438953471 && x<=137438953471;}
fn ax_round(n,d) {
    // Positive denominator. Ties go away from zero.
    if n<0 {return (n-d/2)/d;}return (n+d/2)/d;
}
fn ax_copy(d,s,n) {
    let i=0;
    while i+8<=n {store64(d+i,load64(s+i));i=i+8;}
    while i<n {store8(d+i,load8(s+i));i=i+1;}
    return d;
}
fn ax_len(s) {let i=0;if s {while load8(s+i) {i=i+1;}}return i;}
fn ax_same(a,b) {
    if !a || !b {return a==b;}
    let i=0;while load8(a+i) && load8(a+i)==load8(b+i) {i=i+1;}
    return load8(a+i)==load8(b+i);
}
fn ax_drop(p,n) {if p>0 {syscall(11,p,n,0,0,0,0);}return 0;}

// Arena header: head, cursor, end, bytes reserved, first diagnostic, owners.
// Temporary parse state and permanent asset resources use separate arenas.
fn ax_pool() {
    let p=alloc(48);if p<=0 {return 0;}store64(p+40,1);return p;
}
fn ax_error(pool,why) {
    if pool && !load64(pool+32) {store64(pool+32,why);}return 0;
}
fn ax_release(pool) {
    if !pool {return 0;}
    let n=load64(pool+40)-1;store64(pool+40,n);if n {return 0;}
    let p=load64(pool);
    while p {let next=load64(p);ax_drop(p,load64(p+8));p=next;}
    return ax_drop(pool,48);
}
fn ax_take(pool,n) {
    if !pool || n<=0 || n>536870912 {return ax_error(pool,"Invalid asset allocation");}
    n=(n+7)&-8;
    let p=load64(pool+8);
    if n>load64(pool+16)-p {
        let size=ax_max(65536,(n+4111)&-4096);
        if size>536870912-load64(pool+24) {return ax_error(pool,"Asset memory limit");}
        p=alloc(size);if p<=0 {return ax_error(pool,"Cannot allocate asset storage");}
        store64(p,load64(pool));store64(p+8,size);store64(pool,p);
        store64(pool+16,p+size);store64(pool+24,load64(pool+24)+size);
        p=p+16;
    }
    store64(pool+8,p+n);return p;
}
fn ax_slice(pool,s,n) {
    let p=ax_take(pool,n+1);if !p {return 0;}
    ax_copy(p,s,n);store8(p+n,0);return p;
}
fn ax_string(pool,s) {return ax_slice(pool,s,ax_len(s));}

fn ax_xyz(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn ax_equal3(a,b) {
    return load64(a)==load64(b) && load64(a+8)==load64(b+8) && load64(a+16)==load64(b+16);
}
fn ax_size3(x,y,z) {return ax_max(ax_max(ax_abs(x),ax_abs(y)),ax_abs(z));}
fn ax_unit(p,x,y,z) {
    let scale=ax_size3(x,y,z);
    if !scale {ax_xyz(p,0,0,0);return 0;}
    // Scale up short vectors too, so normalizing (1,1,0) works correctly.
    while scale>1000000000 {x=x/2;y=y/2;z=z/2;scale=scale/2;}
    while scale<100000000 {x=x*2;y=y*2;z=z*2;scale=scale*2;}
    let len=fixed3_root(x*x+y*y+z*z);
    ax_xyz(p,ax_round(x*65536,len),ax_round(y*65536,len),ax_round(z*65536,len));return 1;
}
fn ax_normalize(p) {return ax_unit(p,load64(p),load64(p+8),load64(p+16));}
fn ax_face(p,a,b,c) {
    let x=load64(b)-load64(a);let y=load64(b+8)-load64(a+8);let z=load64(b+16)-load64(a+16);
    let u=load64(c)-load64(a);let v=load64(c+8)-load64(a+8);let w=load64(c+16)-load64(a+16);
    while ax_size3(x,y,z)>2000000000 {x=x/2;y=y/2;z=z/2;}
    while ax_size3(u,v,w)>2000000000 {u=u/2;v=v/2;w=w/2;}
    return ax_unit(p,y*w-z*v,z*u-x*w,x*v-y*u);
}

// Header: bytes, capacity, count, material count, triangle/UV/normal/tag
// pointers, immutable resource pool, node count, node table, material table,
// optional independent TEXCOORD_1 buffer. Single-UV assets pay no array cost.
// Tags are (source node, attribute mask), one pair of words per triangle.
fn asset_count(a) {if !a {return 0;}return load64(a+16);}
fn asset_capacity(a) {if !a {return 0;}return load64(a+8);}
fn asset_triangles(a) {if !a {return 0;}return load64(a+32);}
fn asset_uvs(a) {if !a {return 0;}return load64(a+40);}
fn asset_normals(a) {if !a {return 0;}return load64(a+48);}
fn asset_triangle(a,i) {
    if i<0 || i>=asset_count(a) {return 0;}return asset_triangles(a)+80*i;
}
fn asset_uv(a,i,corner) {
    if i<0 || i>=asset_count(a) || corner<0 || corner>2 {return 0;}
    return asset_uvs(a)+48*i+16*corner;
}
fn asset_uvs_set(a,set) {
    if set==0 {return asset_uvs(a);}
    if !a || set!=1 {return 0;}return load64(a+96);
}
fn asset_uv_set(a,i,corner,set) {
    let data=asset_uvs_set(a,set);
    if !data || corner<0 || corner>2 || !(asset_attributes(a,i)&(1<<(2*set))) {return 0;}
    return data+48*i+16*corner;
}
fn ax_second_uv(a) {
    if load64(a+96) {return load64(a+96);}
    let bytes=asset_capacity(a)*48;if !bytes {return 0;}
    let data=alloc(bytes);if data<=0 {return 0;}store64(a+96,data);return data;
}
fn asset_set_uv1(a,i,uvs) {
    if !uvs || !(asset_attributes(a,i)&1) {return 0;}
    let k=0;while k<48 {if !ax_coord(load64(uvs+k)) {return 0;}k=k+8;}
    let data=ax_second_uv(a);if !data {return 0;}
    ax_copy(data+i*48,uvs,48);store64(load64(a+56)+i*16+8,asset_attributes(a,i)|4);return 1;
}
fn ax_copy_uv1(out,a,first) {
    if !load64(a+96) || !asset_count(a) {return 1;}
    let data=ax_second_uv(out);if !data {return 0;}
    ax_copy(data+first*48,load64(a+96),asset_count(a)*48);return 1;
}
fn asset_normal(a,i,corner) {
    if i<0 || i>=asset_count(a) || corner<0 || corner>2 {return 0;}
    return asset_normals(a)+72*i+24*corner;
}
fn asset_source_node(a,i) {
    if i<0 || i>=asset_count(a) {return -1;}return load64(load64(a+56)+16*i);
}
fn asset_attributes(a,i) {
    if i<0 || i>=asset_count(a) {return 0;}return load64(load64(a+56)+16*i+8);
}
fn asset_material_count(a) {if !a {return 0;}return load64(a+24);}
fn asset_material(a,id) {
    if id<=0 || id>asset_material_count(a) {return 0;}
    return load64(a+88)+(id-1)*160;
}
fn asset_material_name(a,id) {
    let m=asset_material(a,id);if !m {return 0;}return load64(m+104);
}
// Store optical properties in a parallel array. This keeps the original
// 160-byte material layout, including the original five texture slots.
fn ax_optics(a,id) {
    if !asset_material(a,id) {return 0;}
    return load64(a+88)+asset_material_count(a)*160+(id-1)*24;
}
fn asset_set_glass(a,id,transmission,ior) {
    let p=ax_optics(a,id);
    if !p || transmission<0 || transmission>4096 || ior<4096 || ior>16384 {return 0;}
    store64(p,transmission);store64(p+8,ior);return 1;
}
fn asset_transmission(a,id) {let p=ax_optics(a,id);if !p {return 0;}return load64(p);}
fn asset_ior(a,id) {let p=ax_optics(a,id);if !p {return 0;}return load64(p+8);}
fn ax_texture_slot(a,id,slot) {
    let m=asset_material(a,id);if !m || slot<0 || slot>5 {return 0;}
    if slot==5 {return ax_optics(a,id)+16;}
    return m+112+slot*8;
}
fn asset_material_texture(a,id,slot) {
    let p=ax_texture_slot(a,id,slot);if !p {return 0;}return load64(p);
}
fn asset_texture_bytes(t) {if !t {return 0;}return load64(load64(t));}
fn asset_texture_size(t) {if !t {return 0;}return load64(load64(t)+8);}
fn asset_texture_mime(t) {if !t {return 0;}return load64(load64(t)+16);}
fn asset_texture_uri(t) {if !t {return 0;}return load64(load64(t)+24);}
fn asset_texture_set(t) {if !t {return -1;}return load64(t+88);}
fn asset_node_count(a) {if !a {return 0;}return load64(a+72);}
fn ax_node(a,id) {
    if id<0 || id>=asset_node_count(a) {return 0;}return load64(a+80)+id*160;
}
fn asset_node_parent(a,id) {let n=ax_node(a,id);if !n {return -1;}return load64(n);}
fn asset_node_mesh(a,id) {let n=ax_node(a,id);if !n {return -1;}return load64(n+8);}
fn asset_node_name(a,id) {let n=ax_node(a,id);if !n {return 0;}return load64(n+16);}
fn asset_node_world(a,id) {let n=ax_node(a,id);if !n || !load64(n+24) {return 0;}return n+32;}

fn ax_storage(cap,materials,pool) {
    if !pool || cap<0 || cap>2097152 || materials<1 || materials>65536 {return 0;}
    let bytes=104+materials*184+cap*216;
    let a=alloc(bytes);if a<=0 {return 0;}
    store64(a,bytes);store64(a+8,cap);store64(a+24,materials);
    let tri=a+104+materials*184;store64(a+32,tri);
    store64(a+40,tri+cap*80);store64(a+48,tri+cap*128);store64(a+56,tri+cap*200);
    store64(a+64,pool);store64(a+88,a+104);
    let i=1;while i<=materials {store64(ax_optics(a,i)+8,6144);i=i+1;}
    return a;
}
fn ax_default(m,metal) {
    ax_xyz(m,4096,4096,4096);store64(m+24,metal);store64(m+32,4096);
    store64(m+48,4096);store64(m+88,2048);store64(m+104,"");return m;
}
fn asset_create(capacity,materials) {
    let pool=ax_pool();let a=ax_storage(capacity,materials,pool);if !a {return ax_release(pool);}
    let i=1;while i<=materials {ax_default(asset_material(a,i),0);i=i+1;}return a;
}
fn asset_free(a) {
    if a {ax_drop(load64(a+96),48*asset_capacity(a));ax_release(load64(a+64));ax_drop(a,load64(a));}
    return 0;
}
fn ax_derive(a,capacity) {
    if !a {return 0;}
    let pool=load64(a+64);let b=ax_storage(capacity,asset_material_count(a),pool);
    if !b {return 0;}store64(pool+40,load64(pool+40)+1);
    ax_copy(b+72,a+72,16);ax_copy(load64(b+88),load64(a+88),asset_material_count(a)*184);
    return b;
}
fn asset_clone(a) {
    let n=asset_count(a);let b=ax_derive(a,n);if !b {return 0;}
    store64(b+16,n);ax_copy(asset_triangles(b),asset_triangles(a),n*80);
    ax_copy(asset_uvs(b),asset_uvs(a),n*48);ax_copy(asset_normals(b),asset_normals(a),n*72);
    ax_copy(load64(b+56),load64(a+56),n*16);if !ax_copy_uv1(b,a,0) {return asset_free(b);}return b;
}

// A construction corner is eight words, XYZ / UV / normal, all Q16.
fn ax_corner(p,x,y,z,u,v,nx,ny,nz) {
    ax_xyz(p,x,y,z);store64(p+24,u);store64(p+32,v);ax_xyz(p+40,nx,ny,nz);return p;
}
fn ax_get(p,a,t,c) {
    ax_copy(p,asset_triangles(a)+80*t+24*c,24);
    ax_copy(p+24,asset_uvs(a)+48*t+16*c,16);
    ax_copy(p+40,asset_normals(a)+72*t+24*c,24);return p;
}
// Internal working corners also have two UV1 words. Public construction
// corners retain the original eight-word layout.
fn ax_get_layers(p,a,t,c) {
    ax_get(p,a,t,c);let second=asset_uv_set(a,t,c,1);
    if second {ax_copy(p+64,second,16);}else {store64(p+64,0);store64(p+72,0);}
    return p;
}
fn ax_put(a,t,c,p) {
    ax_copy(asset_triangles(a)+80*t+24*c,p,24);
    ax_copy(asset_uvs(a)+48*t+16*c,p+24,16);
    ax_copy(asset_normals(a)+72*t+24*c,p+40,24);return 1;
}
fn ax_emit(a,p,q,r,id,node,flags) {
    let i=asset_count(a);if i>=asset_capacity(a) || !asset_material(a,id) {return 0;}
    if flags&4 {
        let dst=ax_second_uv(a);if !dst {return 0;}dst=dst+48*i;
        ax_copy(dst,p+64,16);ax_copy(dst+16,q+64,16);ax_copy(dst+32,r+64,16);
    }
    ax_put(a,i,0,p);ax_put(a,i,1,q);ax_put(a,i,2,r);
    store64(asset_triangles(a)+80*i+72,id);
    let tag=load64(a+56)+16*i;store64(tag,node);store64(tag+8,flags);
    if !(flags&2) {
        let n=asset_normals(a)+72*i;
        ax_face(n,p,q,r);ax_copy(n+24,n,24);ax_copy(n+48,n,24);
    }
    store64(a+16,i+1);return 1;
}
fn asset_append(a,corners,id,attributes) {
    if !corners || attributes<0 || attributes>3 {return 0;}
    let i=0;while i<3 {
        let p=corners+i*64;let k=0;
        while k<40 {if !ax_coord(load64(p+k)) {return 0;}k=k+8;}
        if attributes&2 {
            while k<64 {let v=load64(p+k);if v< -65536 || v>65536 {return 0;}k=k+8;}
            if !ax_size3(load64(p+40),load64(p+48),load64(p+56)) {return 0;}
        }
        i=i+1;
    }
    return ax_emit(a,corners,corners+64,corners+128,id,-1,attributes);
}
fn asset_bounds(a,out) {
    if !out || !asset_count(a) {return 0;}
    let t=asset_triangles(a);ax_copy(out,t,24);ax_copy(out+24,t,24);
    let i=0;while i<asset_count(a) {
        let j=0;while j<72 {
            let v=load64(t+j);let p=out+j%24;
            store64(p,ax_min(load64(p),v));store64(p+24,ax_max(load64(p+24),v));j=j+8;
        }
        t=t+80;i=i+1;
    }
    return 1;
}
