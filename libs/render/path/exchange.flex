import "host.flex";
import "../../assets/export.flex";
import "../../assets/generate.flex";

// Bake an evaluated world for DCC interchange. The source remains live.
// Output is a triangle asset in metres with PBR factors and emission.
// Camera, lights, procedural shaders and volumes are separate resources.
fn path_copy_materials(a,w) {
    let i=1;
    while i<=asset_material_count(a) {
        let p=load64(w+568)+i*96;let dst=asset_material(a,i);
        let rgb=load64(p);let emit=load64(p+24);let k=0;
        while k<3 {
            let value=(rgb>>(16*k))&65535;
            store64(dst+k*8,ax_min(4096,value));
            store64(dst+56+k*8,ax_min(1073741824,(value*emit)>>12));
            k=k+1;
        }
        sc_words(dst+24,p+8,24);
        asset_set_glass(a,i,load64(p+32),load64(p+40));
        i=i+1;
    }
    return 1;
}
fn path_bake_corner(corner,o) {
    let x=load64(corner)*load64(o+136)>>16;
    let y=load64(corner+8)*load64(o+144)>>16;
    let z=load64(corner+16)*load64(o+152)>>16;
    let k=0;
    while k<24 {
        store64(corner+k,load64(o+40+k)+sc_axis(o+64+k,x,y,z));k=k+8;
    }
    // Analytic boxes and cylinders have axis-aligned face or radial
    // normals. Triangle instances and spheres use uniform scale.
    let normal=corner+40;
    sc_apply(normal,o+64,load64(normal),load64(normal+8),load64(normal+16));
    return ax_normalize(normal);
}
fn path_bake_object(a,o,primitive) {
    let n=asset_count(primitive);let mesh=load64(o+240);let attributes=0;
    let mark=h_mark();let corners=h_take(192);let ok=1;
    if mesh {
        n=load64(mesh+80);attributes=h_take(128*n);
        film_check(hsa_download(attributes,load64(mesh+16),128*n));
    }
    let i=0;
    while i<n && ok {
        let id=load64(o+8);
        if !id {id=(load64(attributes+i*128+120)&65535)+load64(o+248);}
        let j=0;
        while j<3 {
            let c=corners+64*j;
            if mesh {
                let t=attributes+i*128;
                sc_words(c,load64(mesh+88)+i*80+j*24,24);
                sc_words(c+24,t+72+j*16,16);sc_words(c+40,t+24*j,24);
            }else {ax_get(c,primitive,i,j);}
            if !path_bake_corner(c,o) {ok=0;}
            j=j+1;
        }
        if ok {ok=asset_append(a,corners,id,3);}
        i=i+1;
    }
    h_reset(mark);return ok;
}
// Stable material grouping keeps hundreds of thousands of instances from
// producing a separate glTF primitive for every neighbouring change of paint.
fn path_group_faces(a) {
    let n=asset_count(a);let m=asset_material_count(a);
    let mark=h_mark();let start=h_zero(h_take(8*m),8*m);let i=0;
    while i<n {
        let p=start+8*(load64(asset_triangle(a,i)+72)-1);store64(p,load64(p)+1);i=i+1;
    }
    let next=0;i=0;
    while i<m {let v=load64(start+8*i);store64(start+8*i,next);next=next+v;i=i+1;}
    let dst=asset_create(n,m);
    if !dst {h_reset(mark);return 0;}
    sc_words(asset_material(dst,1),asset_material(a,1),m*184);store64(dst+16,n);i=0;
    while i<n {
        let p=start+8*(load64(asset_triangle(a,i)+72)-1);let j=load64(p);store64(p,j+1);
        sc_words(asset_triangle(dst,j),asset_triangle(a,i),80);
        sc_words(asset_uv(dst,j,0),asset_uv(a,i,0),48);
        sc_words(asset_normal(dst,j,0),asset_normal(a,i,0),72);
        sc_words(load64(dst+56)+j*16,load64(a+56)+i*16,16);i=i+1;
    }
    h_reset(mark);return dst;
}
fn path_snapshot(w,begin,end) {
    if !w || begin<0 || end>load64(w+512) || end<=begin {return 0;}
    let mark=h_mark();let shape=h_zero(h_take(40),40);
    store64(shape+8,asset_sphere(65536,24,12));store64(shape+16,asset_box(131072,131072,131072));
    store64(shape+32,asset_cylinder(65536,131072,24));
    let i=begin;let n=0;
    while i<end {
        let o=load64(w+560)+i*256;
        if load64(o)==3 {n=n+load64(load64(o+240)+80);}
        else {n=n+asset_count(load64(shape+load64(o)*8));}
        i=i+1;
    }
    let a=asset_create(n,load64(w+520));let result=0;
    if a {
        path_copy_materials(a,w);i=begin;let ok=1;
        while i<end && ok {
            let o=load64(w+560)+i*256;
            ok=path_bake_object(a,o,load64(shape+load64(o)*8));i=i+1;
        }
        if ok {result=path_group_faces(a);}
        asset_free(a);
    }
    asset_free(load64(shape+8));asset_free(load64(shape+16));asset_free(load64(shape+32));
    h_reset(mark);return result;
}
