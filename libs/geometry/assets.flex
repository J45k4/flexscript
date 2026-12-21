// Optional adapter. Geometry itself does not depend on asset storage.
import "geometry.flex";
import "../assets/core.flex";

fn geo_asset_field(g,asset,solid) {
    return geo_mesh_field(g,asset_triangles(asset),asset_count(asset),solid);
}
// Stable counting sort makes a single contiguous run per material for
// exporters that create separate draw calls for every run of faces.
fn gx_order_faces(mesh,materials,order) {
    let n=geo_count(mesh);let bins=order+8*n;let i=0;
    while i<n {
        let id=load64(geo_triangle(mesh,i)+72);
        if id<1 || id>materials {return 0;}
        let p=bins+8*(id-1);store64(p,load64(p)+1);i=i+1;
    }
    let start=0;i=0;
    while i<materials {
        let p=bins+8*i;let size=load64(p);store64(p,start);start=start+size;i=i+1;
    }
    i=0;while i<n {
        let t=geo_triangle(mesh,i);let p=bins+8*(load64(t+72)-1);
        store64(order+8*load64(p),t);store64(p,load64(p)+1);i=i+1;
    }
    return 1;
}
fn gx_asset(mesh,materials,group) {
    if !mesh {return 0;}
    let n=geo_count(mesh);let a=asset_create(n,materials);if !a {return 0;}
    let bytes=192+group*8*(n+materials);
    let corners=gx_alloc(bytes);if !corners {return asset_free(a);}
    if group && !gx_order_faces(mesh,materials,corners+192) {
        gx_drop(corners,bytes);return asset_free(a);
    }
    let i=0;while i<n {
        let t=geo_triangle(mesh,i);if group {t=load64(corners+192+8*i);}
        gx_copy(corners,t,24);gx_copy(corners+64,t+24,24);gx_copy(corners+128,t+48,24);
        if !asset_append(a,corners,load64(t+72),0) {gx_drop(corners,bytes);return asset_free(a);}
        i=i+1;
    }
    gx_drop(corners,bytes);return a;
}
// New default materials, flat face normals, no UVs. Material indices survive
// remeshing, but texture coordinates and original corner attributes do not.
fn geo_asset(mesh,materials) {return gx_asset(mesh,materials,0);}
fn geo_asset_grouped(mesh,materials) {return gx_asset(mesh,materials,1);}
