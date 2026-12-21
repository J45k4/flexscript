import "../../libs/assets/import.flex";
import "../../libs/assets/alembic.flex";
import "check.flex";

fn pose(clip,t) {
    let a=asset_read_pose(fixture("pose.gltf"),0,clip,t);
    check(a && asset_count(a)==1 && asset_source_node(a,0)==0,"sampled pose");return a;
}
fn reject_pose(doc,from,to,clip) {
    h_assert(h_has(doc,from),"animation test pattern");
    let file=output("invalid-pose.gltf");h_save(file,h_replace(doc,from,to));
    check(!asset_read_pose(file,0,clip,65536),from);return 1;
}
fn bad_track(bytes,offset,value,clip,label) {
    let saved=ax_word32(bytes+offset);gpu_store_u32(bytes+offset,value);
    h_save_bytes(output("track.bin"),bytes,500,420);gpu_store_u32(bytes+offset,saved);
    let err=h_take(8);let a=asset_read_pose_ex(output("track.gltf"),0,clip,0,err);
    check(!a && load64(err),label);return 1;
}
fn invalid_tracks(doc) {
    let start=doc+h_find(doc,"data:");let uri=h_slice(start,h_find(start,"\""));
    let pool=ax_pool();let blob=ax_data_uri(pool,uri,500);h_assert(blob,"pose buffer");
    let bytes=load64(blob);
    h_save(output("track.gltf"),h_replace(doc,uri,"track.bin"));
    bad_track(bytes,260,0xbf800000,0,"negative key time");
    bad_track(bytes,264,0,0,"duplicate key time");
    bad_track(bytes,264,0x7f800000,0,"infinite key time");
    bad_track(bytes,280,0x7fc00000,0,"non-finite output after sample time");
    bad_track(bytes,324,0,2,"zero rotation after sample time");
    bad_track(bytes,332,0x7fc00000,3,"non-finite unused incoming tangent");
    bad_track(bytes,108,2,0,"invalid joint index");
    bad_track(bytes,120,0,0,"all-zero skin influence");
    bad_track(bytes,132,0x7f800000,0,"non-finite bind matrix");
    ax_release(pool);return 1;
}
fn pointer_animation() {
    let path=fixture("pointer.gltf");let source=asset_read(path);
    check(asset_count(source)==1 && xyz_is(asset_material(source,1),4096,0,0),"static material before animation");
    let a=asset_read_pose(path,-1,0,32768);let m=asset_material(a,1);
    check(m && xyz_is(m,2048,2048,2048) && load64(m+48)==3072 && load64(m+24)==2048,
        "pointer animation of base color, alpha and metallic factor");
    check(xyz_is(m+56,0,2048,0) && load64(m+40)==2048,"pointer animation of emission");
    check(xyz_is(asset_triangles(a),0,32768,0) && xyz_is(asset_node_world(a,0)+96,0,32768,0),
        "node translation pointer");
    let uv=h_take(16);
    check(asset_texture_corner_uv(a,0,0,0,uv) && load64(uv)==16384 && load64(uv+8)== -16384,
        "pointer animation of texture offset");
    check(asset_texture_corner_uv(source,0,0,0,uv) && !load64(uv) && !load64(uv+8),"static asset independent of sample");
    asset_free(a);asset_free(source);
    let doc=h_read(path);
    let glass=h_replace(doc,"\"alphaMode\":\"BLEND\"",
        "\"extensions\":{\"KHR_materials_ior\":{\"ior\":1.33},\"KHR_materials_transmission\":{\"transmissionFactor\":0,\"transmissionTexture\":{\"index\":0,\"extensions\":{\"KHR_texture_transform\":{\"offset\":[0,0]}}}}}");
    glass=h_replace(glass,"/pbrMetallicRoughness/metallicFactor","/extensions/KHR_materials_transmission/transmissionFactor");
    glass=h_replace(glass,"/pbrMetallicRoughness/baseColorTexture/","/extensions/KHR_materials_transmission/transmissionTexture/");
    h_save(output("glass.gltf"),glass);a=asset_read_pose(output("glass.gltf"),0,0,32768);
    check(a && asset_transmission(a,1)==2048 && asset_ior(a,1)==5448,"animated glass factor");
    check(asset_texture_corner_uv(a,0,0,5,uv) && load64(uv)==16384 && load64(uv+8)== -16384,
        "animated transmission transform");asset_free(a);
    glass=h_replace(glass,"/KHR_materials_transmission/transmissionFactor","/KHR_materials_ior/ior");
    h_save(output("index.gltf"),glass);a=asset_read_pose(output("index.gltf"),0,0,65536);
    check(a && asset_ior(a,1)==4096 && !asset_transmission(a,1),"animated index of refraction");asset_free(a);
    check(!asset_read_pose(output("index.gltf"),0,0,32768),"reject animated index below one");
    reject_pose(doc,"/nodes/0/translation","/nodes/00/translation",0);
    reject_pose(doc,"/nodes/0/translation","/nodes/1/translation",0);
    reject_pose(doc,"/nodes/0/translation","/materials/0/emissiveFactor",0);
    reject_pose(doc,"/nodes/0/translation","/cameras/0/perspective/yfov",0);
    reject_pose(doc,"/metallicFactor","/roughnessFactor",0);
    reject_pose(doc,"/baseColorFactor","/baseColorFactor/0",0);
    reject_pose(doc,"/offset","/rotation",0);
    return 1;
}
fn main() {
    // At a quarter of a 0.06-radian turn the quaternion's Z component
    // should be sin(0.0075). Linear interpolation misses at this scale.
    let start=h_zero(h_take(32),32);let end=h_zero(h_take(32),32);let turn=h_take(32);
    store64(start+24,0x3ff0000000000000);
    store64(end+16,0x3f9eb723f19667c6);store64(end+24,0x3feffc505a355cf6);
    check(ag_slerp(turn,start,end,0x3fd0000000000000) &&
        near(f64_to_i64_round(f64_mul(load64(turn+16),f64_from_i64(1000000000000))),7499929688,1),
        "short rotation follows the spherical arc");
    let doc=h_read(fixture("pose.gltf"));let a=pose(-1,0);let t=asset_triangles(a);
    check(xyz_is(t,0,0,0) && xyz_is(t+24,65536,0,32768) && xyz_is(t+48,0,65536,0),
        "default node weights override mesh weights before skinning");asset_free(a);
    let path=output("default-weight.gltf");
    h_save(path,h_replace(doc,",\"weights\":[0.5]",""));a=asset_read(path);
    check(a && load64(asset_triangles(a)+40)==16384,"mesh default morph weight");asset_free(a);
    let frames=h_take(24);let k=0;
    while k<3 {
        a=pose(0,k*65536);t=asset_triangles(a);store64(frames+8*k,a);
        check(xyz_is(t+24,(k+1)*65536,0,k*32768),"linear translation and weight channel");
        check(near(load64(t+48),k*65536*127/255,1) && load64(t+56)==65536,"normalized mixed skin influences");
        check(xyz_is(asset_node_world(a,2)+96,(k+1)*65536,65536,0),"animated world transform");k=k+1;
    }
    check(asset_write_alembic_frames(frames,3,1,output("pose.abc")),"baked glTF to Alembic");
    k=0;while k<3 {asset_free(load64(frames+k*8));k=k+1;}
    a=pose(1,131071);check(load64(asset_triangles(a)+24)==65536,"STEP before next key");asset_free(a);
    a=pose(1,131072);check(load64(asset_triangles(a)+24)==196608,"STEP exactly at next key");asset_free(a);
    a=pose(0,-65536);check(load64(asset_triangles(a)+24)==65536,"clamp before beginning");asset_free(a);
    a=pose(0,262144);check(load64(asset_triangles(a)+24)==196608,"clamp after end");asset_free(a);
    a=pose(2,32768);t=asset_triangles(a);
    check(near(load64(t),46341,1) && near(load64(t+8),19195,1),"quarter rotation follows sphere arc");
    check(near(load64(asset_normal(a,0,0)),46341,1) && near(load64(asset_normal(a,0,0)+8),46341,1),"skinned normal");asset_free(a);
    a=pose(3,65536);check(load64(asset_triangles(a)+24)==163840,"Hermite tangent scales by two-second interval");asset_free(a);
    a=pose(4,65536);check(xyz_is(asset_triangles(a)+24,65536,131072,32768),"normalized cubic quaternion");asset_free(a);
    check(!asset_read_pose(fixture("pose.gltf"),0,5,0) && !asset_read_pose(fixture("concave.obj"),-1,0,0),"unsupported clips");
    reject_pose(doc,"\"joints\":[1,2]","\"joints\":[2,2]",0);
    reject_pose(doc,"\"inverseBindMatrices\":5","\"inverseBindMatrices\":4",0);
    reject_pose(doc,"\"weights\":[0.5]","\"weights\":[0.5,0.5]",0);
    reject_pose(doc,"\"WEIGHTS_0\":4","\"WEIGHTS_0\":3",0);
    reject_pose(doc,"\"WEIGHTS_0\":4","\"WEIGHTS_0\":4,\"JOINTS_2\":3,\"WEIGHTS_2\":4",0);
    reject_pose(doc,"\"JOINTS_0\":3","\"JOINTS_0\":3,\"JOINTS_1\":3",0);
    reject_pose(doc,"\"input\":6","\"input\":0",0);
    reject_pose(doc,"\"output\":7","\"output\":9",0);
    reject_pose(doc,"\"path\":\"weights\"","\"path\":\"bad\"",0);
    reject_pose(doc,"\"interpolation\":\"CUBICSPLINE\"","\"interpolation\":\"LINEAR\"",3);
    invalid_tracks(doc);pointer_animation();
    return checked("Animation, morphs and skinning");
}
