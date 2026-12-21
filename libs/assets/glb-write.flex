// Flattened glTF 2.0 binary export. Preserve triangle order using one primitive
// per contiguous material/UV run. Vertices are interleaved little-endian float32.
// Encoded images are embedded once per image object and padded to four bytes.
import "output.flex";
import "surface.flex";

// Export: asset, writer, pool, runs, run count, image map, binding map,
// ordered images, ordered bindings, binary size, extension mask, scratch.
fn ae_order(pool,t) {
    let n=load64(t+24);if !n {return 0;}
    let list=ax_take(pool,n*8);if !list {return 0;}
    let p=load64(t+16);while p {store64(list+8*load64(p+48),p);p=load64(p+40);}return list;
}
fn ae_xform(t) {
    return load64(t+48) || load64(t+56) || load64(t+64)!=65536 || load64(t+72)!=65536 || load64(t+80);
}
fn ae_vertex_stride(e) {
    let stride=32;if asset_uvs_set(load64(e),1) {stride=40;}
    if load64(e+80)&16 {stride=stride+16;}return stride;
}
fn ae_collect(e) {
    let a=load64(e);let pool=load64(e+16);let n=asset_material_count(a);
    let images=aw_table(pool,n,8);let textures=aw_table(pool,n,8);if !images || !textures {return 0;}
    store64(e+40,images);store64(e+48,textures);let mask=0;let i=1;
    while i<=n {
        let m=asset_material(a,i);if !ae_material_ok(m) {return 0;}
        if ae_emission(m)>4096 {mask=mask|1;}if load64(m+152) {mask=mask|2;}
        if asset_transmission(a,i) || asset_material_texture(a,i,5) {mask=mask|32;}
        if asset_ior(a,i)!=6144 {mask=mask|64;}
        let j=0;while j<6 {
            let t=asset_material_texture(a,i,j);
            if t {
                if j==2 {mask=mask|16;}
                let img=aw_entry(images,load64(t),0,0,0,1);let bind=aw_entry(textures,t,0,0,0,1);
                if !img || !bind {return 0;}store64(bind+56,load64(img+48));
                if ae_xform(t) {mask=mask|4;}if ax_same(asset_texture_mime(t),"image/webp") {mask=mask|8;}
            }
            j=j+1;
        }
        i=i+1;
    }
    store64(e+80,mask);let bytes=asset_count(a)*3*ae_vertex_stride(e);
    if load64(images+24) {
        if load64(images+24)>16384 || load64(textures+24)>65536 {return 0;}
        let imgs=ae_order(pool,images);let bindings=ae_order(pool,textures);if !imgs || !bindings {return 0;}
        store64(e+56,imgs);store64(e+64,bindings);
        i=0;while i<load64(images+24) {
            let img=load64(imgs+8*i);store64(img+56,bytes);
            bytes=bytes+((load64(load64(img)+8)+3)&-4);i=i+1;
        }
    }
    store64(e+72,bytes);return bytes<134217728;
}
fn ae_f32_round(q) {
    if q>= -16777216 && q<=16777216 {return q;}
    return ax_q16(gpu_f32_unpack(gpu_f32_pack(ax_from_q16(q))));
}
// Run: first triangle, count, material, flags (1 UV0, 4 UV1, 8 tangent), first accessor,
// min and max vectors in rounded Q16, next run.
fn ae_runs(e) {
    let a=load64(e);let prev=0;let i=0;let index=0;
    while i<asset_count(a) {
        let t=asset_triangle(a,i);let id=load64(t+72);let uv=asset_attributes(a,i)&5;
        if !asset_material(a,id) {return 0;}
        let j=0;while !(uv&4) && j<6 {
            let binding=asset_material_texture(a,id,j);
            if binding {if asset_texture_set(binding)==1 {return 0;}uv=1;}j=j+1;
        }
        if asset_material_texture(a,id,2) {uv=uv|8;}
        if !prev || load64(prev+16)!=id || load64(prev+24)!=uv {
            if load64(e+32)>=8192 {return 0;}
            let r=ax_take(load64(e+16),96);if !r {return 0;}
            if prev {store64(prev+88,r);}else {store64(e+24,r);}
            ax_xyz(r,i,0,id);store64(r+24,uv);store64(r+32,index);
            index=index+2+(uv&1)+((uv>>2)&1)+(uv>>3);prev=r;store64(e+32,load64(e+32)+1);
        }
        j=0;while j<72 {
            let value=ae_f32_round(load64(t+j));let q=prev+40+j%24;
            if !load64(prev+8) && j<24 {store64(q,value);store64(q+24,value);}
            else {store64(q,ax_min(value,load64(q)));store64(q+24,ax_max(value,load64(q+24)));}
            j=j+8;
        }
        store64(prev+8,load64(prev+8)+1);i=i+1;
    }
    return 1;
}
fn ae_extensions(w,mask) {
    if mask {
        ae_text(w,",\"extensionsUsed\":[");
        if mask&1 {ae_quoted(w,"KHR_materials_emissive_strength");}
        if mask&2 {if mask&1 {ae_char(w,44);}ae_quoted(w,"KHR_materials_unlit");}
        if mask&4 {if mask&3 {ae_char(w,44);}ae_quoted(w,"KHR_texture_transform");}
        if mask&8 {if mask&7 {ae_char(w,44);}ae_quoted(w,"EXT_texture_webp");}
        if mask&32 {if mask&15 {ae_char(w,44);}ae_quoted(w,"KHR_materials_transmission");}
        if mask&64 {if mask&47 {ae_char(w,44);}ae_quoted(w,"KHR_materials_ior");}
        ae_char(w,93);
        if mask&8 {ae_text(w,",\"extensionsRequired\":[\"EXT_texture_webp\"]");}
    }
    return 1;
}
fn ae_binding(e,t,key,slot) {
    if !t {return 1;}
    let w=load64(e+8);let record=aw_entry(load64(e+48),t,0,0,0,0);if !record {return ae_error(w);}
    ae_char(w,44);ae_quoted(w,key);ae_text(w,":{\"index\":");ae_int(w,load64(record+48));
    if asset_texture_set(t)==1 {ae_text(w,",\"texCoord\":1");}
    if slot==2 {ae_text(w,",\"scale\":");ae_ratio(w,load64(t+40),4096);}
    if slot==3 {ae_text(w,",\"strength\":");ae_ratio(w,load64(t+40),4096);}
    if ae_xform(t) {
        ae_text(w,",\"extensions\":{\"KHR_texture_transform\":{\"offset\":[");ae_list(w,t+48,2,65536,",");
        ae_text(w,"],\"scale\":[");ae_list(w,t+64,2,65536,",");ae_text(w,"],\"rotation\":");
        ae_ratio(w,load64(t+80),65536);ae_text(w,"}}");
    }
    return ae_char(w,125);
}
fn ae_glb_material(e,id) {
    let a=load64(e);let m=asset_material(a,id);
    let w=load64(e+8);let strength=ax_max(4096,ae_emission(m));
    ae_text(w,"{\"name\":");ae_quoted(w,load64(m+104));
    ae_text(w,",\"pbrMetallicRoughness\":{\"baseColorFactor\":[");
    ae_list(w,m,3,4096,",");ae_char(w,44);ae_ratio(w,load64(m+48),4096);
    ae_text(w,"],\"metallicFactor\":");ae_ratio(w,load64(m+24),4096);
    ae_text(w,",\"roughnessFactor\":");ae_ratio(w,load64(m+32),4096);
    ae_binding(e,load64(m+112),"baseColorTexture",0);ae_binding(e,load64(m+120),"metallicRoughnessTexture",1);
    ae_text(w,"},\"emissiveFactor\":[");ae_rgb(w,m,strength,",");ae_char(w,93);
    ae_binding(e,load64(m+128),"normalTexture",2);ae_binding(e,load64(m+136),"occlusionTexture",3);
    ae_binding(e,load64(m+144),"emissiveTexture",4);
    if load64(m+80)==1 {ae_text(w,",\"alphaMode\":\"MASK\",\"alphaCutoff\":");ae_ratio(w,load64(m+88),4096);}
    if load64(m+80)==2 {ae_text(w,",\"alphaMode\":\"BLEND\"");}
    if load64(m+96) {ae_text(w,",\"doubleSided\":true");}
    let tx=asset_material_texture(a,id,5);let tr=asset_transmission(a,id);let ior=asset_ior(a,id);
    if strength>4096 || load64(m+152) || tr || tx || ior!=6144 {
        ae_text(w,",\"extensions\":{");
        if strength>4096 {
            ae_text(w,"\"KHR_materials_emissive_strength\":{\"emissiveStrength\":");
            ae_ratio(w,strength,4096);ae_char(w,125);
        }
        if load64(m+152) {if strength>4096 {ae_char(w,44);}ae_text(w,"\"KHR_materials_unlit\":{}");}
        if tr || tx {
            if strength>4096 || load64(m+152) {ae_char(w,44);}
            ae_text(w,"\"KHR_materials_transmission\":{\"transmissionFactor\":");ae_ratio(w,tr,4096);
            ae_binding(e,tx,"transmissionTexture",5);ae_char(w,125);
        }
        if ior!=6144 {
            if strength>4096 || load64(m+152) || tr || tx {ae_char(w,44);}
            ae_text(w,"\"KHR_materials_ior\":{\"ior\":");ae_ratio(w,ior,4096);ae_char(w,125);
        }
        ae_char(w,125);
    }
    return ae_char(w,125);
}
fn ae_glb_images(e) {
    let w=load64(e+8);let images=load64(e+56);let bindings=load64(e+64);
    let n=load64(load64(e+40)+24);let count=load64(load64(e+48)+24);
    if !n {return 1;}
    ae_text(w,",\"images\":[");let i=0;
    while i<n {
        if i {ae_char(w,44);}let img=load64(load64(images+8*i));
        ae_text(w,"{\"bufferView\":");ae_int(w,i+1);ae_text(w,",\"mimeType\":");ae_quoted(w,load64(img+16));
        ae_char(w,125);i=i+1;
    }
    ae_text(w,"],\"samplers\":[");i=0;
    while i<count {
        if i {ae_char(w,44);}let t=load64(load64(bindings+8*i));
        ae_text(w,"{\"wrapS\":");ae_int(w,load64(t+8));ae_text(w,",\"wrapT\":");ae_int(w,load64(t+16));
        ae_text(w,",\"magFilter\":");ae_int(w,load64(t+24));ae_text(w,",\"minFilter\":");ae_int(w,load64(t+32));
        ae_char(w,125);i=i+1;
    }
    ae_text(w,"],\"textures\":[");i=0;
    while i<count {
        if i {ae_char(w,44);}let t=load64(bindings+8*i);
        ae_text(w,"{\"sampler\":");ae_int(w,i);let web=ax_same(asset_texture_mime(load64(t)),"image/webp");
        if web {ae_text(w,",\"extensions\":{\"EXT_texture_webp\":{\"source\":");}else {ae_text(w,",\"source\":");}
        ae_int(w,load64(t+56));if web {ae_text(w,"}}");}ae_char(w,125);i=i+1;
    }
    return ae_char(w,93);
}
fn ae_accessor(w,r,kind,stride) {
    let offset=load64(r)*3*stride+kind*12;if kind==3 {offset=offset-4;}
    if kind==4 {offset=(load64(r)*3+1)*stride-16;}
    ae_text(w,"{\"bufferView\":0,\"componentType\":5126,\"byteOffset\":");ae_int(w,offset);
    ae_text(w,",\"count\":");ae_int(w,load64(r+8)*3);
    if kind==4 {ae_text(w,",\"type\":\"VEC4\"");}
    else if kind>=2 {ae_text(w,",\"type\":\"VEC2\"");}else {ae_text(w,",\"type\":\"VEC3\"");}
    if !kind {
        ae_text(w,",\"min\":[");ae_list(w,r+40,3,65536,",");
        ae_text(w,"],\"max\":[");ae_list(w,r+64,3,65536,",");ae_char(w,93);
    }
    return ae_char(w,125);
}
fn ae_glb_json(e) {
    let a=load64(e);let w=load64(e+8);
    ae_text(w,"{\"asset\":{\"version\":\"2.0\",\"generator\":\"Flexscript assets\"}");
    ae_extensions(w,load64(e+80)&111);
    ae_text(w,",\"scene\":0,\"scenes\":[{\"nodes\":[0]}],\"nodes\":[{\"mesh\":0}]");
    ae_text(w,",\"buffers\":[{\"byteLength\":");ae_int(w,load64(e+72));
    let stride=ae_vertex_stride(e);
    ae_text(w,"}],\"bufferViews\":[{\"buffer\":0,\"byteStride\":");ae_int(w,stride);
    ae_text(w,",\"target\":34962,\"byteLength\":");ae_int(w,asset_count(a)*3*stride);ae_char(w,125);
    let i=0;while i<load64(load64(e+40)+24) {
        let record=load64(load64(e+56)+8*i);let img=load64(record);
        ae_text(w,",{\"buffer\":0,\"byteOffset\":");ae_int(w,load64(record+56));
        ae_text(w,",\"byteLength\":");ae_int(w,load64(img+8));ae_char(w,125);i=i+1;
    }
    ae_text(w,"],\"accessors\":[");let r=load64(e+24);
    while r {
        if load64(r) {ae_char(w,44);}ae_accessor(w,r,0,stride);ae_char(w,44);ae_accessor(w,r,1,stride);
        if load64(r+24)&1 {ae_char(w,44);ae_accessor(w,r,2,stride);}
        if load64(r+24)&4 {ae_char(w,44);ae_accessor(w,r,3,stride);}
        if load64(r+24)&8 {ae_char(w,44);ae_accessor(w,r,4,stride);}r=load64(r+88);
    }
    ae_text(w,"],\"meshes\":[{\"primitives\":[");r=load64(e+24);
    while r {
        if load64(r) {ae_char(w,44);}
        ae_text(w,"{\"material\":");ae_int(w,load64(r+16)-1);
        ae_text(w,",\"attributes\":{\"POSITION\":");ae_int(w,load64(r+32));
        ae_text(w,",\"NORMAL\":");ae_int(w,load64(r+32)+1);
        if load64(r+24) {ae_text(w,",\"TEXCOORD_0\":");ae_int(w,load64(r+32)+2);}
        if load64(r+24)&4 {ae_text(w,",\"TEXCOORD_1\":");ae_int(w,load64(r+32)+3);}
        if load64(r+24)&8 {ae_text(w,",\"TANGENT\":");ae_int(w,load64(r+32)+3+((load64(r+24)>>2)&1));}
        ae_text(w,"}}");r=load64(r+88);
    }
    ae_text(w,"]}],\"materials\":[");i=1;
    while i<=asset_material_count(a) {
        if i>1 {ae_char(w,44);}ae_glb_material(e,i);i=i+1;
    }
    ae_char(w,93);ae_glb_images(e);ae_char(w,125);
    while (load64(w+32)&3) && !load64(w+40) {ae_char(w,32);}
    return !load64(w+40);
}
fn ae_floats(w,p,n) {
    let k=0;while k<n {ae_u32(w,gpu_f32_pack(ax_from_q16(load64(p+k*8))));k=k+1;}return !load64(w+40);
}
fn ae_glb_tangent(a,i,j,t,tmp) {
    if asset_tangent_set(a,i,j,asset_texture_set(t),tmp) {return 1;}
    // At collapsed UVs the derivative is undefined. Pick a stable tangent
    // perpendicular to the normal to keep the exported frame orthonormal.
    let n=asset_normal(a,i,j);let x=load64(n);let y=load64(n+8);let z=load64(n+16);
    store64(tmp+24,65536);
    if ax_abs(x)>ax_abs(z) {return ax_unit(tmp,-y,x,0);}return ax_unit(tmp,0,-z,y);
}
fn ae_glb_data(e) {
    let a=load64(e);let w=load64(e+8);let tmp=load64(e+88);
    let second=asset_uvs_set(a,1);
    let i=0;
    while i<asset_count(a) {
        let tangent=asset_material_texture(a,load64(asset_triangle(a,i)+72),2);
        let j=0;
        while j<3 {
            ax_copy(tmp,asset_normal(a,i,j),24);if !ax_normalize(tmp) {return 0;}
            if !ae_floats(w,asset_triangle(a,i)+24*j,3) || !ae_floats(w,tmp,3) ||
                !ae_floats(w,asset_uv(a,i,j),2) {return 0;}
            if second && !ae_floats(w,second+48*i+16*j,2) {return 0;}
            if load64(e+80)&16 {
                if !tangent {store64(tmp,0);store64(tmp+8,0);ae_bytes(w,tmp,16);}
                else if !ae_glb_tangent(a,i,j,tangent,tmp) || !ae_floats(w,tmp,4) {return 0;}
            }
            j=j+1;
        }
        i=i+1;
    }
    i=0;while i<load64(load64(e+40)+24) {
        let img=load64(load64(load64(e+56)+8*i));
        if !ae_bytes(w,load64(img),load64(img+8)) {return 0;}
        while (load64(w+32)&3) && !load64(w+40) {ae_char(w,0);}
        i=i+1;
    }
    return !load64(w+40);
}
fn ae_glb_write(e) {
    let w=load64(e+8);let tmp=load64(e+88);
    ae_u32(w,0x46546c67);ae_u32(w,2);ae_u32(w,0);ae_u32(w,0);ae_u32(w,0x4e4f534a);
    if !ae_glb_json(e) {return 0;}
    let json=load64(w+32)-20;let total=28+json+load64(e+72);if total>134217728 {return 0;}
    ae_u32(w,load64(e+72));ae_u32(w,0x004e4942);
    if !ae_glb_data(e) || load64(w+32)!=total || !ae_flush(w) {return 0;}
    store64(tmp,total|(json<<32));return syscall(18,load64(w),tmp,8,8,0,0)==8;
}
fn asset_write_glb(a,path) {
    if !asset_count(a) {return 0;}let pool=ax_pool();if !pool {return 0;}
    let e=ax_take(pool,128);if !e {return ax_release(pool);}
    store64(e,a);store64(e+16,pool);store64(e+88,e+96);
    if !ae_collect(e) || !ae_runs(e) {return ax_release(pool);}
    let w=ae_open(pool,path);if !w {return ax_release(pool);}store64(e+8,w);
    let ok=ae_close(w,ae_glb_write(e));ax_release(pool);return ok;
}
