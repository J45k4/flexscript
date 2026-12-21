import "../../libs/assets/import.flex";
import "check.flex";

fn reject(path,data,n,label) {
    h_save_bytes(path,data,n,420);
    let error=h_take(8);let a=asset_read_ex(path,-1,error);
    check(!a && load64(error) && h_len(load64(error)),label);return 1;
}
fn bad_json(doc,old,replacement,label) {
    h_assert(h_has(doc,old),h_cat("missing test pattern ",old));
    let s=h_replace(doc,old,replacement);return reject(output("invalid.gltf"),s,h_len(s),label);
}
fn put32(p,v) {store8(p,v);store8(p+1,v>>8);store8(p+2,v>>16);store8(p+3,v>>24);return p;}
fn le32(b,v) {return h_append(b,put32(h_take(4),v),4);}
fn make_glb(json,data,size) {
    let b=h_buffer();let n=(h_len(json)+3)&-4;let m=(size+3)&-4;
    le32(b,0x46546c67);le32(b,2);le32(b,28+n+m);
    le32(b,n);le32(b,0x4e4f534a);h_text(b,json);h_append(b,"   ",n-h_len(json));
    le32(b,m);le32(b,0x004e4942);h_append(b,data,size);h_append(b,"\0\0\0",m-size);return b;
}
fn corrupt32(p,n,offset,v,label) {
    let prev=ax_word32(p+offset);put32(p+offset,v);reject(output("invalid.glb"),p,n,label);put32(p+offset,prev);return 1;
}
fn containers() {
    let doc="{\"asset\":{\"version\":\"2.0\"},\"buffers\":[{\"byteLength\":39}],\"bufferViews\":[{\"buffer\":0,\"byteLength\":36},{\"buffer\":0,\"byteOffset\":36,\"byteLength\":3}],\"accessors\":[{\"componentType\":5126,\"count\":3,\"type\":\"VEC3\",\"bufferView\":0,\"max\":[1,1,0],\"min\":[0,0,0]},{\"componentType\":5121,\"count\":3,\"type\":\"SCALAR\",\"bufferView\":1}],\"meshes\":[{\"primitives\":[{\"attributes\":{\"POSITION\":0},\"indices\":1}]}],\"nodes\":[{\"mesh\":0}],\"scenes\":[{\"nodes\":[0]}]}";
    let bin=h_unhex("0000000000000000000000000000803f0000000000000000000000000000803f00000000000102");
    let glb=make_glb(doc,bin,39);let p=h_data(glb);let n=h_size(glb);
    h_save_bytes(output("triangle.glb"),p,n,420);
    let a=asset_read(output("triangle.glb"));
    check(asset_count(a)==1 && xyz_is(asset_triangles(a)+48,0,65536,0) && load64(asset_triangles(a)+72)==1,
        "GLB binary padding and byte indices");asset_free(a);
    corrupt32(p,n,0,0,"bad GLB magic");corrupt32(p,n,4,1,"GLB version");
    corrupt32(p,n,8,n-4,"declared GLB size");corrupt32(p,n,12,0xffffffff,"oversized chunk");
    corrupt32(p,n,12,4,"JSON fragment");corrupt32(p,n,16,0,"missing JSON chunk");
    corrupt32(p,n,n-48,39,"unaligned BIN");corrupt32(p,n,n-44,0x4e4f534a,"duplicate JSON");
    corrupt32(p,n,n-40,0x7f800000,"infinite position");corrupt32(p,n,n-28,0x7fc00000,"NaN position");
    corrupt32(p,n,n-4,0x00030100,"out of range index");corrupt32(p,n,n-4,0x00ff0100,"restart index");
    corrupt32(p,n,n-4,0x01020100,"nonzero padding");reject(output("invalid.glb"),p,n-1,"truncated binary");
    let i=0;while i<20 {reject(output("invalid.glb"),p,i,"short GLB header");i=i+1;}
    let uri=h_replace(doc,"\"byteLength\":39","\"byteLength\":39,\"uri\":\"tri%20data.bin\"");
    let path=output("external.GLTF");h_save(path,uri);h_save_bytes(output("tri data.bin"),bin,39,420);
    a=asset_read(path);check(asset_count(a)==1,"percent-decoded relative buffer and mixed-case suffix");asset_free(a);
    h_save_bytes(output("tri data.bin"),bin,38,420);reject(path,uri,h_len(uri),"short external file");
    h_save_bytes(output("tri data.bin"),bin,39,420);
    bad_json(uri,"tri%20data.bin","%2e%2e/asset-test/tri%20data.bin","encoded parent traversal");
    bad_json(uri,"tri%20data.bin","tri%20data.bin%00suffix","encoded NUL");
    bad_json(uri,"tri%20data.bin","file:///etc/hosts","scheme rejected");
    bad_json(uri,"tri%20data.bin","%2Fetc%2Fhosts","absolute URI");
    bad_json(uri,"tri%20data.bin","tri%2","truncated percent encoding");
    bad_json(uri,"tri%20data.bin","asset-link.bin","symlink not followed");
    return 1;
}
fn invalid_gltf() {
    let doc=h_read(fixture("panel.gltf"));
    bad_json(doc,"\"version\":\"2.0\"","\"version\":\"1.0\"","version");
    bad_json(doc,"\"scene\":0","\"scene\":0,\"scene\":1","duplicate key");
    bad_json(doc,"\"scene\":0","\"scene\":0.5","fractional index");
    bad_json(doc,"\"scene\":0","\"scene\":00","leading zero");
    bad_json(doc,"\"scene\":0","\"scene\":-1","negative scene");
    bad_json(doc,"\\u2603","\\ud800","lone surrogate");bad_json(doc,"\\u2603","\\u0000","escaped NUL");
    bad_json(doc,"\"scene\":0","\"scene\":1e9999","huge exponent");
    bad_json(doc,"\"scene\":0",h_cat3("\"extras\":",h_repeat("[",65),h_cat("0",h_repeat("]",65))),"depth bound");
    bad_json(doc,"\"scene\":0","\"extensionsRequired\":[\"KHR_draco_mesh_compression\"]","unsupported required extension");
    bad_json(doc,"\"byteLength\":140","\"byteLength\":139","embedded length");
    bad_json(doc,"QUJDRA","QUJD@A","base64 alphabet");bad_json(doc,"AwA=","AwB=","base64 pad bits");
    bad_json(doc,"\"byteStride\":32","\"byteStride\":24","layout stride below accessor");
    bad_json(doc,"\"byteStride\":32","\"byteStride\":33","stride alignment");
    bad_json(doc,"\"byteStride\":32","\"byteStride\":256","stride maximum");
    bad_json(doc,"\"byteLength\":128","\"byteLength\":107","accessor overrun");
    bad_json(doc,"\"byteOffset\":132","\"byteOffset\":136","view overrun");
    bad_json(doc,"\"byteOffset\":12","\"byteOffset\":13","unaligned attribute");
    bad_json(doc,"\"type\":\"VEC2\"","\"type\":\"VEC3\"","UV dimension");
    bad_json(doc,"\"normalized\":true","\"normalized\":false","UV normalization");
    bad_json(doc,"\"count\":4","\"count\":2147483648","accessor count overflow");
    bad_json(doc,"\"count\":4,\"type\":\"VEC2\"","\"count\":3,\"type\":\"VEC2\"","attribute count mismatch");
    bad_json(doc,"\"indices\":3","\"indices\":2","wrong index accessor");
    bad_json(doc,"\"material\":0","\"material\":1","bad material reference");
    bad_json(doc,"\"roughnessFactor\":0.375","\"roughnessFactor\":1.1","PBR factor out of range");
    let block="\"KHR_materials_emissive_strength\":{\"emissiveStrength\":2.5}";
    bad_json(doc,block,"\"KHR_materials_ior\":{\"ior\":0.9}","index below one");
    bad_json(doc,block,"\"KHR_materials_ior\":{\"ior\":4.1}","unsupported index");
    bad_json(doc,block,"\"KHR_materials_transmission\":{\"transmissionFactor\":1.1}","invalid transmission");
    bad_json(doc,block,"\"KHR_materials_transmission\":{\"transmissionTexture\":{\"index\":4}}","unknown transmission map");
    bad_json(doc,block,"\"KHR_materials_transmission\":{\"transmissionTexture\":{\"index\":0,\"texCoord\":1}}","transmission missing UV");
    bad_json(doc,"\"index\":0","\"index\":2","dangling texture");
    bad_json(doc,"\"index\":0","\"index\":0,\"texCoord\":1","required UV1 missing from primitive");
    bad_json(doc,"\"index\":0","\"index\":0,\"texCoord\":2","unsupported texture coordinate set");
    bad_json(doc,"\"TEXCOORD_0\":2","\"TEXCOORD_1\":2","missing first texture coordinate set");
    bad_json(doc,"\"TEXCOORD_0\":2","\"TEXCOORD_0\":2,\"TEXCOORD_1\":0","invalid secondary coordinate dimension");
    bad_json(doc,"\"wrapS\":33071","\"wrapS\":1","sampler enum");
    bad_json(doc,"\"children\":[1]","\"children\":[1,1]","duplicate child");
    bad_json(doc,"\"name\":\"Scaled\"","\"children\":[0]","hierarchy cycle");
    bad_json(doc,"\"name\":\"Other\"","\"children\":[1]","shared child across scenes");
    bad_json(doc,"\"nodes\":[0,2]","\"nodes\":[1,2]","non-root reference");
    bad_json(doc,"\"nodes\":[0,2]","\"nodes\":[0,0]","duplicate root");
    bad_json(doc,"\"name\":\"Mirrored\"","\"scale\":[1,1,1]","matrix plus TRS");
    bad_json(doc,"0.707106781187","0","zero quaternion");
    bad_json(doc,"1.25,2,3","1e30,2,3","coordinate range");
    bad_json(doc,"\"mesh\":0","\"mesh\":0,\"skin\":0","unbaked skin");
    let sparse=h_read(fixture("sparse.gltf"));
    bad_json(sparse,"AAECAA","AAACAA","unordered sparse indices");
    bad_json(sparse,"AAECAA","AAEDAA","sparse index overrun");
    bad_json(sparse,"\"byteLength\":36","\"byteLength\":35","sparse value bounds");
    let n=h_len(doc);let tmp=h_take(n+3);h_copy(tmp,doc,n);store8(tmp+n,0);store8(tmp+n+1,32);
    reject(output("invalid.gltf"),tmp,n+2,"trailing NUL");
    store8(tmp+h_find(doc,"Assembly"),0xff);reject(output("invalid.gltf"),tmp,n,"invalid UTF-8");
    return 1;
}
fn invalid_obj() {
    let v="v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nvt 0 0\nvn 0 0 1\n";
    let bad=h_args("f 1 2 0","f 1 2 5","f 1 2 -5","f 1 2 3/1","f 1//2 2//1 3//1","f 1 3 2 4");
    h_add(bad,"f 1 2 2");h_add(bad,"f 1 2");h_add(bad,"f 1/ 2/ 3/");h_add(bad,"f 1 2 99999999999999999");
    h_add(bad,"f 1 2 3\nv 1e999 0 0");h_add(bad,"f 1 2 3\nv nan 0 0");h_add(bad,"mtllib ../no.mtl\nf 1 2 3");
    let i=0;while i<h_count(bad) {let s=h_cat(v,h_at(bad,i));reject(output("invalid.obj"),s,h_len(s),h_at(bad,i));i=i+1;}
    let s=h_cat(v,"s off\r\nusemtl unknown\r\nf 1//1 2//1 3//1 # valid");
    h_save(output("normals.obj"),s);let a=asset_read(output("normals.obj"));
    check(asset_count(a)==1 && asset_attributes(a,0)==2 && h_equal(asset_material_name(a,1),"unknown"),
        "OBJ v//vn, CRLF and absent MTL");asset_free(a);return 1;
}
fn main() {
    check(!asset_read(0) && !asset_read("") && !asset_read("build/asset-test") && !asset_read(output("missing.obj")),
        "bad paths and file types");
    containers();invalid_gltf();invalid_obj();return checked("Container and malformed input");
}
