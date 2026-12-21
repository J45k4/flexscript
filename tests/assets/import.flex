import "../../libs/assets/import.flex";
import "check.flex";

fn read_ok(path) {
    let err=h_take(8);let a=asset_read_ex(path,-1,err);
    if !a {h_die(h_cat3(path," failed with ",load64(err)));}
    check(!load64(err),"read clears diagnostic");return a;
}
fn verify_panel(a) {
    check(asset_count(a)==4 && asset_material_count(a)==1,"selected scene and instanced mesh");
    check(asset_node_count(a)==4 && asset_node_parent(a,1)==0 && asset_node_mesh(a,1)==0,"node hierarchy");
    check(h_equal(asset_node_name(a,2),"Mirrored") && !asset_node_world(a,3),"node names and scene membership");
    check(xyz_is(asset_node_world(a,1)+96,81920,196608,196608),"composed world translation");
    check(asset_source_node(a,0)==1 && asset_source_node(a,3)==2 && asset_attributes(a,0)==3,"source node tags");
    let t=asset_triangles(a);
    check(xyz_is(t,81920,196608,196608) && xyz_is(t+24,81920,327680,196608) &&
        xyz_is(t+48,-114688,196608,196608) && load64(t+72)==1,"Q16 world-space ABI");
    check(xyz_is(t+80,-114688,196608,196608) && xyz_is(t+128,-114688,327680,196608),"odd strip winding");
    check(xyz_is(t+160,-65536,0,65536) && xyz_is(t+184,-65536,65536,65536) &&
        xyz_is(t+208,-131072,0,65536),"mirrored winding and matrix");
    let n=asset_normal(a,0,1);
    check(!load64(n) && near(load64(n+8),58617,1) && near(load64(n+16),29309,1),"inverse transpose normals");
    check(near(load64(asset_normal(a,2,1)),-46341,1),"reflection normals");
    let uv=asset_uv(a,0,1);
    check(load64(uv)==65536 && !load64(uv+8) && load64(asset_uv(a,2,1)+8)==65536,"normalized UV and swapped attributes");
    let m=asset_material(a,1);
    check(xyz_is(m,1024,2048,4096) && xyz_is(m+24,512,1536,10240),"Q12 material ABI");
    check(load64(m+48)==3072 && xyz_is(m+56,10240,5120,2560),"emissive strength and alpha");
    check(xyz_is(m+80,1,1024,1) && h_equal(asset_material_name(a,1),"Lantern ☃"),"alpha mode and UTF-8 name");
    let tex=asset_material_texture(a,1,0);
    check(asset_texture_size(tex)==70 && h_equal(asset_texture_mime(tex),"image/png") &&
        ax_word32(asset_texture_bytes(tex))==0x474e5089,"embedded PNG payload");
    check(xyz_is(tex+8,33071,33648,9728),"sampler wrap and filter");
    let out=h_take(48);
    check(asset_texture_uv(tex,65536,0,out) && near(load64(out),16384,1) && near(load64(out+8),65536,1),"texture transform");
    check(asset_bounds(a,out) && xyz_is(out,-131072,0,65536) && xyz_is(out+24,81920,327680,196608),"world bounds");
    check(!asset_material(a,0) && !asset_material(a,2) && !asset_triangle(a,4) && !asset_normal(a,0,3) &&
        !asset_uv(a,-1,0) && !asset_node_world(a,10),"bounded accessors");return 1;
}
fn verify_obj() {
    let a=read_ok(fixture("concave.obj"));let t=asset_triangles(a);
    check(asset_count(a)==5 && asset_material_count(a)==2,"OBJ triangulation and material count");
    let area=0;let i=0;
    while i<3 {
        let q=t+80*i;let twice=ax_turn(q,q+24,q+48);check(twice>0,"concave winding");
        area=area+twice;check(load64(q+72)==1 && asset_attributes(a,i)==3,"OBJ face material and attributes");
        let j=0;while j<3 {
            let v=q+j*24;let uv=asset_uv(a,i,j);
            check(load64(uv)==load64(v)/2 && load64(uv+8)==load64(v+8)/2,"OBJ UV follows ear order");
            check(xyz_is(asset_normal(a,i,j),0,0,65536),"OBJ normalized normal");j=j+1;
        }
        i=i+1;
    }
    check(area==6*65536*65536,"concave polygon area");
    let m=asset_material(a,1);check(h_equal(asset_material_name(a,1),"Fired clay"),"material name with space");
    check(xyz_is(m,3072,1024,512) && xyz_is(m+24,2048,1024,8192),"MTL PBR values");
    check(load64(t+312)==2 && load64(asset_material(a,2)+32)==2048 &&
        load64(asset_material(a,2)+48)==3072,"MTL shininess and transparency");
    check(xyz_is(asset_normal(a,3,0),0,46341,46341) && xyz_is(asset_normal(a,3,2),0,0,65536),
        "OBJ smoothing group with shared positions");
    asset_free(a);return 1;
}
fn main() {
    let token="1e-305";let tiny=ax_decimal(token,token+6,1);
    let unit=h_take(24);
    check(ax_unit64(unit,tiny,f64_add(tiny,tiny),0) && near(load64(unit),29309,1) &&
        near(load64(unit+8),58617,1),"tiny nonzero cofactor preserves direction");
    let path=fixture("panel.gltf");let a=read_ok(path);verify_panel(a);
    let b=asset_clone(a);asset_free(a);verify_panel(b);asset_free(b);
    a=asset_read_scene(path,1);
    check(asset_count(a)==2 && asset_source_node(a,0)==3 && asset_attributes(a,0)==0,"explicit scene and fan");
    check(xyz_is(asset_triangle(a,1),0,0,0) && xyz_is(asset_triangle(a,1)+24,0,65536,0),"fan assembly");
    check(asset_material_count(a)==2 && load64(asset_triangles(a)+72)==2 &&
        load64(asset_material(a,2)+24)==4096,"default material distinct from index zero");
    check(xyz_is(asset_normal(a,0,0),0,0,65536),"missing normal fallback");asset_free(a);
    check(!asset_read_scene(path,2) && !asset_read_scene(path,-2),"scene bounds");
    a=read_ok(fixture("sparse.gltf"));
    check(asset_count(a)==1 && xyz_is(asset_triangles(a)+24,65536,0,0) &&
        xyz_is(asset_triangles(a)+48,0,65536,0),"sparse position accessor and 32-bit indices");
    check(xyz_is(asset_normal(a,0,2),0,0,65536),"signed byte quantized normals");asset_free(a);
    verify_obj();
    check(!asset_count(0) && !asset_material(0,1) && !asset_triangles(0) && !asset_free(0),"null-safe API");
    return checked("Asset import");
}
