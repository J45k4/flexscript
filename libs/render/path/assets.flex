import "../materials/upload.flex";
// The bindings own textures, triangle BLASes and material parameters. The
// importer's CPU asset can be released immediately after path_asset returns.
fn path_asset_drop(a) {
    if !a {return 0;}
    let count=load64(a);let n=load64(a+8);let j=0;
    mt_release(a);
    while j<n {path_mesh_drop(load64(a+32+count*96+j*8));j=j+1;}
    syscall(11,a,32+count*96+n*8,0,0,0,0);return 0;
}
fn path_asset(asset) {
    let count=asset_material_count(asset);let total=asset_count(asset);
    if !total || count<1 || count>65535 {return 0;}
    let n=(total+65534)/65535;
    let a=alloc(32+count*96+n*8);if a<=0 {return 0;}
    store64(a,count);store64(a+8,n);
    let i=0;
    while i<count {
        let m=a+32+i*96;let src=asset_material(asset,i+1);
        store64(m,sc_rgb(load64(src),load64(src+8),load64(src+16)));
        store64(m+8,load64(src+24));store64(m+16,load64(src+32));store64(m+24,load64(src+40));
        store64(m+32,asset_transmission(asset,i+1));store64(m+40,asset_ior(asset,i+1));store64(m+56,65536);
        i=i+1;
    }
    if !mt_bind_materials(a,asset) {return path_asset_drop(a);}
    i=0;
    while i<n {
        let begin=i*65535;let length=total-begin;if length>65535 {length=65535;}
        let attrs=alloc(length*128);if attrs<=0 {return path_asset_drop(a);}
        let j=0;
        while j<length {
            let at=attrs+j*128;
            sc_words(at,asset_normal(asset,begin+j,0),72);
            sc_words(at+72,asset_uv(asset,begin+j,0),48);j=j+1;
        }
        let extra=mt_extra(asset,begin,length);let m=0;
        if extra>=0 {m=path_mesh_with_maps(asset_triangles(asset)+80*begin,length,attrs,extra);}
        if extra>0 {syscall(11,extra,length*144,0,0,0,0);}
        syscall(11,attrs,length*128,0,0,0,0);
        if !m {return path_asset_drop(a);}
        store64(a+32+count*96+i*8,m);i=i+1;
    }
    return a;
}
fn path_asset_bind(w,a) {
    if !a || load64(w+520)+load64(a)>load64(w+536) {return 0;}
    let first=load64(w+520)+1;
    sc_words(load64(w+568)+first*96,a+32,load64(a)*96);
    store64(w+520,first-1+load64(a));return first;
}
fn path_asset_instance(w,a,first,x,y,z,rx,ry,rz,scale) {
    if !a || first<1 || first-1+load64(a)>load64(w+520) || load64(w+512)+load64(a+8)>load64(w+528) {return 0;}
    let k=0;let start=0;
    while k<load64(a+8) {
        let mesh=load64(a+32+load64(a)*96+k*8);
        let o=scene_instance(w,mesh,0,x,y,z,scale);if !o {return 0;}
        scene_rotate(o,rx,ry,rz);store64(o+248,first-1);
        if !k {start=o;}else {store64(o+16,load64(start+16));}
        k=k+1;
    }
    return start;
}
