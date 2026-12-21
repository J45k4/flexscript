import "../../libs/assets/import.flex";
import "../../libs/assets/geometry.flex";
import "../../libs/assets/export.flex";
import "check.flex";

// Each corner encodes the same point in two parameterizations. The second
// exchanges axes, shrinks the V range by half and adds a quarter.
fn paired(a,first) {
    if asset_count(a)<=first {return 0;}
    let i=first;
    while i<asset_count(a) {
        let j=0;while j<3 {
            let p=asset_uv_set(a,i,j,0);let q=asset_uv_set(a,i,j,1);
            if !p || !q || load64(p+8)!=load64(q) || !near(load64(q+8),16384+load64(p)/2,1) {return 0;}
            j=j+1;
        }
        i=i+1;
    }
    return 1;
}
fn editing(a) {
    let b=asset_clone(a);check(paired(b,0),"clone owns both arrays");
    let uv=h_zero(h_take(48),48);
    check(asset_set_uv1(b,0,uv) && !paired(b,0) && paired(a,0),"independent UV1 edits");asset_free(b);
    let m=h_zero(h_take(128),128);store64(m,-65536);store64(m+40,65536);store64(m+80,65536);store64(m+120,65536);
    b=asset_transform(a,m);
    check(paired(b,0) && load64(asset_uv_set(b,0,1,1)+8)==49152,"reordered after reflection");asset_free(b);
    b=asset_subdivide(a,2);check(asset_count(b)==32 && paired(b,0),"subdivided UV1");
    let c=asset_lod(b,32768);check(paired(c,0) && asset_count(c)<32,"simplified UV1");asset_free(c);asset_free(b);
    b=asset_loop_subdivide(a,2);check(paired(b,0),"Loop face-varying interpolation");asset_free(b);
    b=asset_clip(a,65536,0,0,-32768);check(paired(b,0) && asset_count(b)==3,"interpolated cut UV1");asset_free(b);
    b=asset_displace(a,uv,1,1,0,100);check(paired(b,0) && asset_attributes(b,0)==5,"flat normals keep UV flags");asset_free(b);
    b=asset_box(65536,65536,65536);let i=0;
    while i<12 {h_assert(asset_set_uv1(b,i,asset_uv(b,i,0)),"author UV1");i=i+1;}
    c=asset_clip_solid(b,65536,0,0,0,1);
    check(asset_is_closed(c) && asset_uv_set(c,0,0,1) && !asset_uv_set(c,asset_count(c)-1,0,1),
        "clipped shell retains UV1 and new caps have UV0");asset_free(c);asset_free(b);
    return 1;
}
fn main() {
    let a=asset_read(fixture("layers.gltf"));
    check(asset_count(a)==2 && asset_attributes(a,0)==7 && paired(a,0),"two interleaved UV sets");
    check(!asset_uv_set(a,-1,0,1) && !asset_uv_set(a,0,0,2) && !asset_uv_set(a,0,3,1) &&
        !asset_set_uv1(a,2,asset_uv(a,0,0)) && asset_texture_set(0)== -1,"layer bounds");
    let p=asset_uv_set(a,0,1,1);let out=h_take(32);
    check(load64(p)==65536 && load64(p+8)==16384,"glTF reflection reverses both UV sets");
    let normal=asset_material_texture(a,1,2);let ao=asset_material_texture(a,1,3);
    check(asset_texture_set(normal)==1 && load64(normal+40)==2048 && asset_texture_set(ao)==1 &&
        load64(ao+40)==3072 && asset_texture_set(asset_material_texture(a,1,4))==0,"per-binding UV set and strength");
    check(asset_texture_corner_uv(a,0,1,3,out) && load64(out)==98304 && !load64(out+8) &&
        !asset_texture_corner_uv(a,0,1,5,out),"texture transform overrides coordinate set");
    check(asset_tangent(a,0,0,out) && xyz_is(out,-65536,0,0) && load64(out+24)== -65536,"primary tangent");
    check(asset_tangent_set(a,0,0,1,out) && xyz_is(out,0,65536,0) && load64(out+24)==65536,"secondary tangent");
    editing(a);
    let mesh=asset_box(65536,65536,65536);let both=asset_join(mesh,a);asset_free(a);asset_free(mesh);
    check(!asset_uv_set(both,0,0,1) && paired(both,12) &&
        asset_texture_set(asset_material_texture(both,2,2))==1,"mixed joined resources");
    let path=output("layers.glb");
    check(asset_write_glb(both,path) && asset_write_usda(both,output("layers.usda")),"multi-UV export");
    a=asset_read(path);check(paired(a,12) && !asset_uv_set(a,0,1,1) && asset_count(a)==14,"mixed GLB readback");
    let i=0;while i<5 {
        let lhs=asset_material_texture(both,2,i);let rhs=asset_material_texture(a,2,i);
        check(lhs && rhs && h_bytes(lhs+8,rhs+8,88),"texture metadata round trip");i=i+1;
    }
    asset_free(a);asset_free(both);return checked("Texture coordinates and tangents");
}
