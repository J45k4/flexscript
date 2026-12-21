// glTF metallic-roughness PBR, image payloads and texture sampler metadata.
// Keep compressed image bytes in the owned resource pool. Import itself has
// no image codec dependency and does not interpret compressed pixel streams.
import "accessor.flex";

fn ax_image_mime(p,size) {
    if size>=8 && ax_word32(p)==0x474e5089 && ax_word32(p+4)==0x0a1a0a0d {return "image/png";}
    if size>=3 && load8(p)==255 && load8(p+1)==216 && load8(p+2)==255 {return "image/jpeg";}
    if size>=12 && ax_word32(p)==0x46464952 && ax_word32(p+8)==0x50424557 {return "image/webp";}
    return 0;
}
fn ax_image(pool,p,size,mime,uri) {
    if size<1 || size>67108864 {return 0;}
    let kind=ax_image_mime(p,size);if !kind || (mime && !ax_same(kind,mime)) {return 0;}
    let image=ax_take(pool,32+size);if !image {return 0;}
    if uri {uri=ax_string(pool,uri);if !uri {return 0;}}else {uri="";}
    ax_xyz(image,image+32,size,kind);store64(image+24,uri);ax_copy(image+32,p,size);
    return image;
}
fn ag_image(g,obj) {
    let source=aj_get(obj,"uri");let mime=aj_string(obj,"mimeType");
    if aj_get(obj,"mimeType") && !mime {return 0;}
    let p=0;let size=0;let name=0;
    if source {
        name=aj_text(source);if !name || aj_get(obj,"bufferView") {return 0;}
        let file=0;
        if ax_starts(name,"data:") {
            file=ax_data_uri(load64(g),name,-1);if !file {return 0;}
            name=0;
            if mime && !ax_same(mime,load64(file+16)) {return 0;}mime=load64(file+16);
        }else {file=ax_relative(load64(g),load64(g+8),name,1);}
        if !file {return 0;}p=load64(file);size=load64(file+8);
    }else {
        let v=ag_ref(g,48,aj_int(obj,"bufferView",-1),48);
        if !v || !mime || load64(v+24) || load64(v+32) {return 0;}
        p=load64(v+8);size=load64(v+16);
    }
    return ax_image(load64(load64(g+104)+64),p,size,mime,name);
}
fn ag_wrap_ok(mode) {return mode==33071 || mode==33648 || mode==10497;}
fn ag_textures(g) {
    if !ag_table(g,112,"images",16,16384) || !ag_table(g,120,"textures",48,65536) {return 0;}
    let samplers=aj_get(load64(g+16),"samplers");if samplers && aj_kind(samplers)!=2 {return 0;}
    let i=0;
    while i<ag_size(g,112) {
        let image=ag_ref(g,112,i,16);let bytes=ag_image(g,load64(image));
        if !bytes {return ag_fail(g,"Invalid glTF image or MIME type");}store64(image+8,bytes);i=i+1;
    }
    i=0;while i<ag_size(g,120) {
        let t=ag_ref(g,120,i,48);let obj=load64(t);
        let web=aj_get(aj_get(obj,"extensions"),"EXT_texture_webp");
        let source=obj;if web {source=web;}
        let image=ag_ref(g,112,aj_int(source,"source",-1),16);if !image {return 0;}
        if web && !ax_same(load64(load64(image+8)+16),"image/webp") {return 0;}
        let s=aj_int(obj,"sampler",-1);let sampler=aj_at(samplers,s);
        if s!= -1 && aj_kind(sampler)!=1 {return 0;}
        let wrapS=aj_int(sampler,"wrapS",10497);let wrapT=aj_int(sampler,"wrapT",10497);
        let mag=aj_int(sampler,"magFilter",9729);let min=aj_int(sampler,"minFilter",9987);
        if !ag_wrap_ok(wrapS) || !ag_wrap_ok(wrapT) ||
            (mag!=9728 && mag!=9729) || (min!=9728 && min!=9729 && (min<9984 || min>9987)) {return 0;}
        ax_xyz(t+8,load64(image+8),wrapS,wrapT);store64(t+32,mag);store64(t+40,min);i=i+1;
    }
    return 1;
}
fn ax_binding(pool,image) {
    let t=ax_take(pool,96);if !t {return 0;}
    ax_xyz(t,image,10497,10497);ax_xyz(t+24,9729,9987,4096);store64(t+64,65536);store64(t+72,65536);
    return t;
}
fn ag_binding(g,id,info,slot) {
    if !info {return 1;}
    let t=ag_ref(g,120,aj_int(info,"index",-1),48);if !t {return 0;}
    let dst=ax_binding(load64(load64(g+104)+64),load64(t+8));if !dst {return 0;}
    ax_copy(dst,t+8,40);store64(ax_texture_slot(load64(g+104),id,slot),dst);
    let uv=aj_int(info,"texCoord",0);if uv<0 {return 0;}let one=0x3ff0000000000000;
    if slot==2 {
        let scale=ax_q12(aj_num(aj_get(info,"scale"),one));
        if scale< -16777216 || scale>16777216 {return 0;}store64(dst+40,scale);
    }
    if slot==3 {
        let strength=ax_q12(aj_num(aj_get(info,"strength"),one));
        if strength<0 || strength>4096 {return 0;}store64(dst+40,strength);
    }
    let tr=aj_get(aj_get(info,"extensions"),"KHR_texture_transform");
    if tr {
        if aj_kind(tr)!=1 {return 0;}uv=aj_int(tr,"texCoord",uv);
        let tmp=load64(g+144);ax_xyz(tmp,0,0,one);store64(tmp+24,one);
        if !aj_vec(tr,"offset",tmp,2) || !aj_vec(tr,"scale",tmp+16,2) {return 0;}
        store64(tmp+32,aj_num(aj_get(tr,"rotation"),0));let k=0;
        while k<40 {
            let v=ax_q16(load64(tmp+k));if v< -16777216 || v>16777216 {return 0;}
            store64(dst+48+k,v);k=k+8;
        }
    }
    if uv<0 || uv>1 {return ag_fail(g,"Expected TEXCOORD_0 or TEXCOORD_1");}
    store64(dst+88,uv);return 1;
}
// KHR_texture_transform: scale, positive rotation about zero, translation.
// The returned pair is unwrapped. Sampler wrap is applied at sample time.
fn asset_texture_uv(t,u,v,out) {
    if !t || !out || !ax_coord(u) || !ax_coord(v) {return 0;}
    let x=ax_round(u*load64(t+64),65536);let y=ax_round(v*load64(t+72),65536);
    let a=ax_round(load64(t+80)*180000000,205887416);
    let c=fixed3_cos(a);let s=fixed3_sin(a);
    // Keep intermediate products bounded for very large tiled coordinates.
    if !ax_coord(x) || !ax_coord(y) {return 0;}
    store64(out,load64(t+48)+ax_round(x*c-y*s,1000000));
    store64(out+8,load64(t+56)+ax_round(x*s+y*c,1000000));return 1;
}
fn asset_texture_corner_uv(a,i,corner,slot,out) {
    let tri=asset_triangle(a,i);if !tri {return 0;}
    let t=asset_material_texture(a,load64(tri+72),slot);if !t {return 0;}
    let uv=asset_uv_set(a,i,corner,asset_texture_set(t));if !uv {return 0;}
    return asset_texture_uv(t,load64(uv),load64(uv+8),out);
}
fn ag_factor(n,otherwise) {
    let v=aj_num(n,otherwise);
    if !f64_is_finite(v) || f64_lt(v,0) || f64_gt(v,0x3ff0000000000000) {return -1;}
    return ax_q12(v);
}
fn ag_material(g,id,obj) {
    if aj_kind(obj)!=1 {return 0;}
    let a=load64(g+104);let m=asset_material(a,id);
    let pool=load64(load64(g+104)+64);let name=aj_string(obj,"name");
    if aj_get(obj,"name") {
        if !name {return 0;}name=ax_string(pool,name);if !name {return 0;}store64(m+104,name);
    }
    let one=0x3ff0000000000000;
    let pbr=aj_get(obj,"pbrMetallicRoughness");if pbr && aj_kind(pbr)!=1 {return 0;}
    let ext=aj_get(obj,"extensions");if ext && aj_kind(ext)!=1 {return 0;}
    let tr=aj_get(ext,"KHR_materials_transmission");let eta=aj_get(ext,"KHR_materials_ior");
    if (tr && aj_kind(tr)!=1) || (eta && aj_kind(eta)!=1) {return 0;}
    let index=aj_num(aj_get(eta,"ior"),0x3ff8000000000000);
    if !f64_is_finite(index) || f64_lt(index,one) || f64_gt(index,0x4010000000000000) ||
        !asset_set_glass(a,id,ag_factor(aj_get(tr,"transmissionFactor"),0),ax_q12(index)) {return 0;}
    let metallic=ag_factor(aj_get(pbr,"metallicFactor"),one);
    let rough=ag_factor(aj_get(pbr,"roughnessFactor"),one);
    if metallic<0 || rough<0 {return 0;}store64(m+24,metallic);store64(m+32,rough);
    let base=aj_get(pbr,"baseColorFactor");let emit=aj_get(obj,"emissiveFactor");
    if (base && aj_count(base)!=4) || (emit && aj_count(emit)!=3) {return 0;}
    let boost=aj_get(ext,"KHR_materials_emissive_strength");
    if boost && aj_kind(boost)!=1 {return 0;}
    let strength=aj_num(aj_get(boost,"emissiveStrength"),one);
    if !f64_is_finite(strength) || f64_lt(strength,0) || ax_q12(strength)>1073741824 {return 0;}
    let k=0;let peak=0;
    while k<3 {
        let color=ag_factor(aj_at(base,k),one);let e=aj_at(emit,k);
        if color<0 || ag_factor(e,0)<0 {return 0;}
        let light=ax_q12(f64_mul(aj_num(e,0),strength));
        store64(m+8*k,color);store64(m+56+8*k,light);peak=ax_max(peak,light);k=k+1;
    }
    store64(m+40,peak);let alpha=ag_factor(aj_at(base,3),one);if alpha<0 {return 0;}store64(m+48,alpha);
    let mode=aj_get(obj,"alphaMode");if mode {
        let s=aj_text(mode);
        if ax_same(s,"MASK") {store64(m+80,1);}else if ax_same(s,"BLEND") {store64(m+80,2);}
        else if !ax_same(s,"OPAQUE") {return 0;}
    }
    let cutoff=ax_q12(aj_num(aj_get(obj,"alphaCutoff"),0x3fe0000000000000));let two=aj_flag(obj,"doubleSided");
    if cutoff<0 || cutoff>1073741824 || two<0 {return 0;}store64(m+88,cutoff);store64(m+96,two);
    let unlit=aj_get(ext,"KHR_materials_unlit");if unlit && aj_kind(unlit)!=1 {return 0;}store64(m+152,unlit!=0);
    return ag_binding(g,id,aj_get(pbr,"baseColorTexture"),0) &&
        ag_binding(g,id,aj_get(pbr,"metallicRoughnessTexture"),1) &&
        ag_binding(g,id,aj_get(obj,"normalTexture"),2) &&
        ag_binding(g,id,aj_get(obj,"occlusionTexture"),3) &&
        ag_binding(g,id,aj_get(obj,"emissiveTexture"),4) &&
        ag_binding(g,id,aj_get(tr,"transmissionTexture"),5);
}
fn ag_materials(g,a) {
    if !ag_textures(g) {return ag_fail(g,"Bad glTF texture or sampler");}
    let list=aj_get(load64(g+16),"materials");let i=0;
    while i<aj_count(list) {
        if !ag_material(g,i+1,aj_at(list,i)) {return ag_fail(g,"Invalid glTF material");}
        i=i+1;
    }
    if load64(g+96) {ax_default(asset_material(a,i+1),4096);}
    return 1;
}
