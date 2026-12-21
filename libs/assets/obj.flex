// Two passes over the normalized OBJ. The first sizes storage and resolves
// materials. The second resolves relative indices against vertices defined so
// far, triangulates and optionally accumulates per-position smoothing groups.
import "obj-material.flex";
import "polygon.flex";

// OBJ reader: pool, path, v/vt/vn counts, triangles, v/vt/vn data, output,
// material count, buckets, materials, current id, default id, corner scratch,
// clipping scratch, smoothing buckets, deferred normals, budget, largest face,
// active smoothing group, smoothing bucket count.
fn ao_size(c,key,args) {
    let count=0;
    if ax_same(key,"v") {count=c+16;}else if ax_same(key,"vt") {count=c+24;}
    else if ax_same(key,"vn") {count=c+32;}
    if count {
        if load64(count)>=6291456 {return 0;}store64(count,load64(count)+1);return 1;
    }
    if ax_same(key,"mtllib") {
        let copy=ax_string(load64(c),args);return copy && ao_libraries(c,copy);
    }
    if ax_same(key,"usemtl") {
        if !load8(args) {return 0;}
        let entry=ao_lookup(c,args,1);if !entry {return 0;}store64(c+104,load64(entry+8));
    }
    if ax_same(key,"f") {
        let n=ao_words(args);if n<3 || n>1024 || load64(c+40)+n-2>2097152 {return 0;}
        store64(c+40,load64(c+40)+n-2);store64(c+160,ax_max(n,load64(c+160)));
        if !load64(c+104) {
            let def=ao_lookup(c,"",1);if !def {return 0;}store64(c+112,load64(def+8));store64(c+104,load64(def+8));
        }
    }
    return 1;
}
fn ao_vertex(c,slot,p) {
    let n=ao_words(p);if !n || n>7 {return 0;}
    if slot==24 && n>3 {return 0;}if slot==32 && n!=3 {return 0;}
    if slot==16 && n!=3 && n!=4 && n!=6 && n!=7 {return 0;}
    let dst=load64(c+slot+32)+load64(c+slot)*24;
    let k=0;let w=0x3ff0000000000000;
    while k<n {
        let v=ao_number(p);if !f64_is_finite(v) {return 0;}
        if k<3 {store64(dst+k*8,v);}else if k==3 && (n==4 || n==7) {w=v;}
        p=ao_skip(ao_end(p));k=k+1;
    }
    if !f64_magnitude(w) {return 0;}
    k=0;while k<24 {
        let value=ax_q16(f64_div(load64(dst+k),w));if !ax_coord(value) {return 0;}
        store64(dst+k,value);k=k+8;
    }
    if slot==32 && !ax_normalize(dst) {return 0;}
    store64(c+slot,load64(c+slot)+1);return 1;
}
fn ao_index(p,end,count) {
    let n=ao_integer(p,end);if n<0 {n=count+n+1;}
    if n<=0 || n>count {return -1;}return n-1;
}
fn ao_ref(c,out,p,end) {
    let q=p;while q<end && load8(q)!=47 {q=q+1;}
    let position=ao_index(p,q,load64(c+16));if position<0 {return -1;}
    ax_copy(out,load64(c+48)+24*position,24);store64(out+64,position);
    store64(out+24,0);store64(out+32,0);ax_xyz(out+40,0,0,0);
    if q==end {return 0;}
    p=q+1;q=p;while q<end && load8(q)!=47 {q=q+1;}
    let flags=0;
    if p<q {
        let uv=ao_index(p,q,load64(c+24));if uv<0 {return -1;}
        ax_copy(out+24,load64(c+56)+24*uv,16);flags=1;
    }
    if q==end {if !flags {return -1;}return flags;}
    let normal=ao_index(q+1,end,load64(c+32));if normal<0 {return -1;}
    ax_copy(out+40,load64(c+64)+24*normal,24);return flags|2;
}
fn ao_smoothing(c,args) {
    let group=0;
    if ax_same(args,"on") {group=1;}else if !ax_same(args,"off") && !ax_same(args,"0") {
        group=ao_integer(args,args+ax_len(args));if group<=0 {return 0;}
    }
    store64(c+168,group);
    if group && !load64(c+136) {
        let size=64;while size<load64(c+40) {size=size*2;}
        let buckets=ax_take(load64(c),size*8);let refs=ax_take(load64(c),load64(c+40)*24);
        if !buckets || !refs {return 0;}store64(c+136,buckets);store64(c+144,refs);store64(c+176,size);
    }
    return 1;
}
fn ao_accumulate(c,index,normal) {
    let group=load64(c+168);let hash=(index*73856093)^(group*19349663);
    let slot=load64(c+136)+8*(hash&(load64(c+176)-1));let item=load64(slot);
    while item && (load64(item)!=index || load64(item+8)!=group) {item=load64(item+16);}
    if !item {
        item=ax_take(load64(c),48);if !item {return 0;}
        ax_xyz(item,index,group,load64(slot));store64(slot,item);
    }
    let k=0;while k<24 {store64(item+24+k,load64(item+24+k)+load64(normal+k));k=k+8;}
    return item+24;
}
fn ao_smooth_finish(c) {
    if !load64(c+144) {return 1;}
    let a=load64(c+72);let i=0;
    while i<asset_count(a)*3 {
        let p=load64(load64(c+144)+8*i);
        if p && ax_size3(load64(p),load64(p+8),load64(p+16)) {
            let dst=asset_normals(a)+24*i;ax_unit(dst,load64(p),load64(p+8),load64(p+16));
            let tag=load64(a+56)+16*(i/3)+8;store64(tag,load64(tag)|2);
        }
        i=i+1;
    }
    return 1;
}
fn ao_face(c,p) {
    let corners=load64(c+120);let work=load64(c+128);let n=0;let mask=-1;
    while load8(p) {
        if n>=load64(c+160) {return 0;}
        let end=ao_end(p);let flags=ao_ref(c,corners+72*n,p,end);
        if flags<0 || (n && flags!=mask) {return 0;}
        mask=flags;n=n+1;p=ao_skip(end);
    }
    if n>3 && ax_equal3(corners,corners+(n-1)*72) {n=n-1;}
    let tris=ax_polygon(corners,72,n,work,c+152);if !tris {return 0;}
    let a=load64(c+72);let i=0;
    while i<tris {
        let order=work+24*i;let t=asset_count(a);
        if !ax_emit(a,corners+72*load64(order),corners+72*load64(order+8),
            corners+72*load64(order+16),load64(c+104),-1,mask) {return 0;}
        if load64(c+168) && !(mask&2) {
            let k=0;while k<3 {
                let v=corners+72*load64(order+8*k);
                let normal=ao_accumulate(c,load64(v+64),asset_normal(a,t,0));if !normal {return 0;}
                store64(load64(c+144)+t*24+k*8,normal);k=k+1;
            }
        }
        i=i+1;
    }
    return 1;
}
fn ao_line(c,key,args) {
    if ax_same(key,"v") {return ao_vertex(c,16,args);}
    if ax_same(key,"vt") {return ao_vertex(c,24,args);}
    if ax_same(key,"vn") {return ao_vertex(c,32,args);}
    if ax_same(key,"s") {return ao_smoothing(c,args);}
    if ax_same(key,"usemtl") {
        let entry=ao_lookup(c,args,0);if !entry {return 0;}store64(c+104,load64(entry+8));
    }
    if ax_same(key,"f") {return ao_face(c,args);}
    return 1;
}
fn ao_pass(c,file,build) {
    let p=load64(file);let end=p+load64(file+8);
    while p<end {
        let next=p+ax_len(p)+1;let q=next-1;
        while q>p && ao_space(load8(q-1)) {q=q-1;store8(q,0);}
        let key=ao_skip(p);
        if load8(key) {
            let split=ao_end(key);let args=ao_skip(split);let saved=load8(split);store8(split,0);
            let ok=0;
            if build {ok=ao_line(c,key,args);}else {ok=ao_size(c,key,args);}
            if !ok {return 0;}store8(split,saved);
        }
        p=next;
    }
    return 1;
}
fn ao_import(pool,path,file) {
    if !ao_prepare(file) {return ax_error(pool,"Invalid OBJ text");}
    let c=ax_take(pool,184);let names=ax_take(pool,8192*8);if !c || !names {return 0;}
    store64(c,pool);store64(c+8,path);store64(c+88,names);store64(c+152,134217728);
    if !ao_pass(c,file,0) || !load64(c+40) || !load64(c+16) {return ax_error(pool,"Bad OBJ, MTL or empty mesh");}
    let slot=16;while slot<=32 {
        if load64(c+slot) {
            let data=ax_take(pool,24*load64(c+slot));if !data {return 0;}
            store64(c+slot+32,data);store64(c+slot,0);
        }
        slot=slot+8;
    }
    let n=load64(c+160);let corners=ax_take(pool,n*72);let work=ax_take(pool,n*48);
    if !corners || !work {return 0;}store64(c+120,corners);store64(c+128,work);
    let a=asset_create(load64(c+40),load64(c+80));if !a {return ax_error(pool,"Cannot allocate OBJ");}
    store64(c+72,a);store64(c+104,load64(c+112));
    if !ao_materials(c,a) || !ao_pass(c,file,1) || !ao_smooth_finish(c) {
        asset_free(a);return ax_error(pool,"Invalid OBJ vertex, polygon or material");
    }
    return a;
}
