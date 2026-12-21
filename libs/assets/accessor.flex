// glTF 2.0 containers, buffer layout and typed accessors. Parse every declared
// range once before any scene traversal. All descriptors belong to the import
// arena. Sparse overlays are applied to a private packed copy.
import "json.flex";

// Reader: arena, path, root, BIN pointer, BIN length, buffers, views,
// accessors, meshes, nodes, traversal count, triangles, needs default,
// output, images, textures, traversal order, quantization, scratch.
fn ag_fail(g,s) {return ax_error(load64(g),s);}
fn ag_container(g,file) {
    let p=load64(file);let n=load64(file+8);
    if n>=4 && ax_word32(p)==0x46546c67 {
        if n<20 || ax_word32(p+4)!=2 || ax_word32(p+8)!=n || n%4 {return ag_fail(g,"Invalid GLB header");}
        let at=12;let count=0;let start=0;let size=0;
        while at<n {
            if n-at<8 {return ag_fail(g,"Truncated GLB header");}
            let length=ax_word32(p+at);let kind=ax_word32(p+at+4);at=at+8;
            if length%4 || length>n-at {return ag_fail(g,"Invalid GLB chunk bounds");}
            if kind==0x4e4f534a {
                if count || !length {return ag_fail(g,"Invalid GLB JSON chunk");}
                start=p+at;size=length;
            }else if kind==0x004e4942 {
                if count!=1 || !length {return ag_fail(g,"Invalid GLB BIN chunk");}
                store64(g+24,p+at);store64(g+32,length);
            }else if !count {return ag_fail(g,"GLB must start with JSON");}
            at=at+length;count=count+1;
        }
        p=start;n=size;
    }else if ax_ext(load64(g+8),".glb") {return ag_fail(g,"Missing GLB magic");}
    let root=aj_parse(load64(g),p,n);if !root {return 0;}store64(g+16,root);
    let meta=aj_get(root,"asset");let version=aj_string(meta,"version");
    let min=aj_get(meta,"minVersion");
    if !ax_same(version,"2.0") || (min && !ax_same(aj_text(min),"2.0")) {
        return ag_fail(g,"Expected glTF 2.0");
    }
    let req=aj_get(root,"extensionsRequired");let used=aj_get(root,"extensionsUsed");
    if (req && aj_kind(req)!=2) || (used && aj_kind(used)!=2) {return 0;}
    let i=0;while i<aj_count(req) {
        let s=aj_text(aj_at(req,i));if !s {return 0;}
        if !ax_same(s,"KHR_mesh_quantization") && !ax_same(s,"KHR_materials_emissive_strength")
            && !ax_same(s,"KHR_materials_unlit") && !ax_same(s,"KHR_texture_transform")
            && !ax_same(s,"KHR_materials_transmission") && !ax_same(s,"KHR_materials_ior")
            && !ax_same(s,"EXT_texture_webp") && !ax_same(s,"KHR_animation_pointer") {
            return ag_fail(g,"Unsupported required glTF extension");
        }
        if ax_same(s,"KHR_mesh_quantization") {store64(g+136,1);}i=i+1;
    }
    i=0;while i<aj_count(used) {
        let s=aj_text(aj_at(used,i));if !s {return 0;}
        if ax_same(s,"KHR_mesh_quantization") {store64(g+136,1);}i=i+1;
    }
    return 1;
}

// A table has an entry count followed by fixed-size records. The first word
// of each record points back into the JSON tree. Missing tables have count 0.
fn ag_table(g,slot,key,stride,limit) {
    let a=aj_get(load64(g+16),key);let n=aj_count(a);
    if (a && aj_kind(a)!=2) || n>limit {return ag_fail(g,"Invalid glTF table");}
    let t=ax_take(load64(g),8+n*stride);if !t {return 0;}store64(g+slot,t);store64(t,n);
    let i=0;while i<n {
        let v=aj_at(a,i);if aj_kind(v)!=1 {return ag_fail(g,"Expected glTF object");}
        store64(t+8+i*stride,v);i=i+1;
    }
    return 1;
}
fn ag_size(g,slot) {return load64(load64(g+slot));}
fn ag_ref(g,slot,i,stride) {
    let t=load64(g+slot);if !t || i<0 || i>=load64(t) {return 0;}return t+8+i*stride;
}
fn ag_buffers(g) {
    if !ag_table(g,40,"buffers",24,4096) || !ag_table(g,48,"bufferViews",48,262144) {return 0;}
    let i=0;let pool=load64(g);
    while i<ag_size(g,40) {
        let b=ag_ref(g,40,i,24);let obj=load64(b);let n=aj_int(obj,"byteLength",-1);
        if n<=0 || n>134217728 {return ag_fail(g,"Invalid glTF buffer length");}
        let uri=aj_get(obj,"uri");let data=0;
        if !uri {
            if i || !load64(g+24) || n>load64(g+32) || load64(g+32)-n>3 {
                return ag_fail(g,"Missing or inconsistent GLB buffer");
            }
            data=load64(g+24);let k=n;
            while k<load64(g+32) {if load8(data+k) {return ag_fail(g,"Nonzero GLB padding");}k=k+1;}
        }else {
            let name=aj_text(uri);if !name {return 0;}
            let file=0;
            if ax_starts(name,"data:") {
                file=ax_data_uri(pool,name,n);if !file {return 0;}
                let mime=load64(file+16);
                if !ax_same(mime,"application/octet-stream") && !ax_same(mime,"application/gltf-buffer") {
                    return ag_fail(g,"Invalid glTF buffer MIME type");
                }
            }else {file=ax_relative(pool,load64(g+8),name,1);}
            if !file || load64(file+8)<n {return ag_fail(g,"Short external glTF buffer");}
            data=load64(file);
        }
        store64(b+8,data);store64(b+16,n);i=i+1;
    }
    i=0;while i<ag_size(g,48) {
        let v=ag_ref(g,48,i,48);let obj=load64(v);
        let b=ag_ref(g,40,aj_int(obj,"buffer",-1),24);
        let off=aj_int(obj,"byteOffset",0);let n=aj_int(obj,"byteLength",-1);
        let stride=aj_int(obj,"byteStride",0);let target=aj_int(obj,"target",0);
        if !b || off<0 || n<=0 || off+n>load64(b+16) ||
            (aj_get(obj,"byteStride") && (stride<4 || stride>252 || stride%4)) ||
            (aj_get(obj,"target") && target!=34962 && target!=34963) {
            return ag_fail(g,"Invalid glTF bufferView");
        }
        ax_xyz(v+8,load64(b+8)+off,n,stride);store64(v+32,target);store64(v+40,off);i=i+1;
    }
    return 1;
}
fn ag_component(type) {
    if type==5120 || type==5121 {return 1;}
    if type==5122 || type==5123 {return 2;}
    if type==5125 || type==5126 {return 4;}return 0;
}
fn ag_dimension(type) {
    if ax_same(type,"SCALAR") {return 1;}
    if ax_same(type,"VEC2") {return 2;}if ax_same(type,"VEC3") {return 3;}
    if ax_same(type,"VEC4") {return 4;}
    if ax_same(type,"MAT2") {return 5;}if ax_same(type,"MAT3") {return 6;}
    if ax_same(type,"MAT4") {return 7;}return 0;
}
fn ag_element(dim,size) {
    if dim<=4 {return dim*size;}let width=dim-3;return ((width*size+3)&-4)*width;
}
fn ag_uint(p,size) {
    if size==1 {return load8(p);}if size==2 {return load8(p)|(load8(p+1)<<8);}
    return ax_word32(p);
}
fn ag_sparse_range(g,part,n,size,align) {
    let view=ag_ref(g,48,aj_int(part,"bufferView",-1),48);let off=aj_int(part,"byteOffset",0);
    if !view || load64(view+24) || load64(view+32) || off<0 || off%align ||
        (load64(view+40)+off)%align || off+n*size>load64(view+16) {return 0;}
    return load64(view+8)+off;
}
fn ag_sparse(g,acc,s,element) {
    let n=aj_int(s,"count",-1);let count=load64(acc+16);if n<=0 || n>count {return 0;}
    let part=aj_get(s,"indices");let type=aj_int(part,"componentType",-1);
    if type!=5121 && type!=5123 && type!=5125 {return 0;}
    let step=ag_component(type);
    let index=ag_sparse_range(g,part,n,step,step);
    let values=ag_sparse_range(g,aj_get(s,"values"),n,element,load64(acc+56));
    if !index || !values {return 0;}
    let out=ax_take(load64(g),count*element);if !out {return 0;}
    let i=0;if load64(acc+8) {
        while i<count {ax_copy(out+i*element,load64(acc+8)+i*load64(acc+24),element);i=i+1;}
    }
    i=0;let prev=-1;
    while i<n {
        let id=ag_uint(index+i*step,step);if id<=prev || id>=count {return 0;}
        ax_copy(out+id*element,values+i*element,element);prev=id;i=i+1;
    }
    store64(acc+8,out);store64(acc+24,element);return 1;
}
// Accessor: JSON, data, count, byte stride, type, dimension, normalized,
// component byte width, original view, original offset.
fn ag_accessor(g,a) {
    let obj=load64(a);let type=aj_int(obj,"componentType",-1);let size=ag_component(type);
    let dim=ag_dimension(aj_string(obj,"type"));let count=aj_int(obj,"count",-1);
    let norm=aj_flag(obj,"normalized");let off=aj_int(obj,"byteOffset",0);
    if !size || !dim || count<=0 || count>6291456 || norm<0 ||
        (norm && type>=5125) || off<0 || off%size {return 0;}
    let element=ag_element(dim,size);let stride=element;let data=0;
    let id=aj_int(obj,"bufferView",-1);let view=ag_ref(g,48,id,48);
    if view {
        if load64(view+24) {stride=load64(view+24);}
        if stride<element || stride%size || (off+load64(view+40))%size ||
            off+(count-1)*stride+element>load64(view+16) {return 0;}
        data=load64(view+8)+off;
    }else if id!= -1 || off || !aj_get(obj,"sparse") {return 0;}
    ax_xyz(a+8,data,count,stride);ax_xyz(a+32,type,dim,norm);
    ax_xyz(a+56,size,view,off);
    let sparse=aj_get(obj,"sparse");
    if sparse && !ag_sparse(g,a,sparse,element) {return 0;}
    return 1;
}
fn ag_accessors(g) {
    if !ag_table(g,56,"accessors",80,262144) {return 0;}
    let i=0;while i<ag_size(g,56) {
        if !ag_accessor(g,ag_ref(g,56,i,80)) {return ag_fail(g,"Invalid glTF accessor or sparse overlay");}
        i=i+1;
    }
    return 1;
}
fn ag_fetch(a,i,lane) {
    let p=load64(a+8)+i*load64(a+24)+lane*load64(a+56);let type=load64(a+32);
    if type==5126 {return gpu_f32_unpack(ax_word32(p));}
    let v=ag_uint(p,load64(a+56));let d=1;
    if type==5120 {if v>=128 {v=v-256;}d=127;}
    if type==5121 {d=255;}
    if type==5122 {if v>=32768 {v=v-65536;}d=32767;}
    if type==5123 {d=65535;}
    if !load64(a+48) {return f64_from_i64(v);}
    return f64_div(f64_from_i64(ax_max(v,-d)),f64_from_i64(d));
}
fn ag_vertex_ok(a,kind,quant) {
    if !a {return 0;}
    let view=load64(a+64);
    if view && (load64(view+32)==34963 || load64(a+72)%4 ||
        (load64(view+24)==0 && (load64(a+40)*load64(a+56))%4)) {return 0;}
    let type=load64(a+32);let dim=load64(a+40);let norm=load64(a+48);
    if kind==2 {
        return dim==2 && (type==5126 || (norm && (type==5121 || type==5123)) || (quant && type<5125));
    }
    if dim!=3 {return 0;}
    if type==5126 {return 1;}
    if kind==1 {return quant && norm && (type==5120 || type==5122);}
    return quant && type<5125;
}
fn ag_index_ok(a) {
    if !a || load64(a+40)!=1 || load64(a+48) {return 0;}
    let view=load64(a+64);if view && (load64(view+32)==34962 || load64(view+24)) {return 0;}
    let type=load64(a+32);return type==5121 || type==5123 || type==5125;
}
fn ag_index(a,i) {
    if !a {return i;}return ag_uint(load64(a+8)+i*load64(a+24),load64(a+56));
}
