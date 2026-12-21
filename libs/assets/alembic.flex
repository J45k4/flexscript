// Ogawa PolyMesh cache. One world-space mesh, face-varying
// UVs and normals, one FaceSet per used material, uniform time sampling.
import "ogawa.flex";
import "matrix.flex";

// Cache: pool, writer, frame pointers, count, fps, first mesh, triangle count,
// sample data, sample references, digest input, digest byte count, properties,
// scratch, UV flag, material heads, next faces, bounds property.
// Optional streaming state: column links, number of materials, scratch
// capacity in faces, temporary material heads and column capacity in frames.
fn ab_sample(c,bytes) {
    let p=load64(c+56);ab_key(p,bytes,p-16);
    let at=load64(c+80);ax_copy(load64(c+72)+at,p-16,16);store64(c+80,at+16);
    return ab_data(load64(c+8),p-16,bytes+16);
}
fn ab_values(c,a,kind) {
    let n=load64(c+48);let p=load64(c+56);let i=0;
    if !kind {
        let temp=load64(c+96);if !asset_bounds(a,temp) {return 0;}
        while i<48 {store64(p+i,ax_from_q16(load64(temp+i)));i=i+8;}
        return ab_sample(c,48);
    }
    let at=0;
    while i<n {
        if kind==3 {gpu_store_u32(p+at,3);at=at+4;}else {
            let j=0;while j<3 {
                // Alembic PolyMesh faces wind clockwise. Reverse corner data
                // along with the indices, leaving the vertex sample untouched.
                if kind==2 {gpu_store_u32(p+at,3*i+2-j);at=at+4;}else {
                    let v=asset_triangle(a,i)+j*24;let bytes=24;
                    if kind==4 {v=asset_uv(a,i,2-j);bytes=16;}
                    if kind==5 {v=asset_normal(a,i,2-j);}
                    let k=0;while k<bytes {
                        gpu_store_u32(p+at,gpu_f32_pack(ax_from_q16(load64(v+k))));k=k+8;at=at+4;
                    }
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    return ab_sample(c,at);
}
fn ab_stream(c,kind) {
    if load64(c+136) {
        let links=load64(c+136)+kind*load64(c+168)*16;
        return ab_group(load64(c+8),links,load64(c+24)*(1+(kind!=0)));
    }
    let count=load64(c+24);if kind==2 || kind==3 {count=1;}
    let links=load64(c+64);let used=0;let i=0;
    while i<count {
        let sample=ab_values(c,load64(load64(c+16)+8*i),kind);if !sample {return 0;}
        store64(links+used*8,sample);used=used+1;
        if kind {store64(links+used*8,0x8000000000000000);used=used+1;}
        i=i+1;
    }
    return ab_group(load64(c+8),links,used);
}
fn ab_mesh_props(c) {
    let w=load64(c+8);let p=ab_props(load64(c+88));let count=load64(c+24);
    let bounds=ab_stream(c,0);store64(c+128,bounds);
    ab_prop(p,".selfBnds",1,11,6,1,count,bounds);
    let fixed=!load64(c+136);let faces=count;if fixed {faces=1;}
    ab_property(p,"P",2,10,3,2,count,ab_stream(c,1),fixed);
    ab_property(p,".faceIndices",2,6,1,0,faces,ab_stream(c,2),fixed);
    ab_property(p,".faceCounts",2+(fixed && load64(c+48)==1),6,1,0,faces,ab_stream(c,3),fixed);
    if load64(c+104) {ab_property(p,"uv",2,10,2,5,count,ab_stream(c,4),fixed);}
    ab_property(p,"N",2,10,3,6,count,ab_stream(c,5),fixed);
    let geom=ab_compound(w,p);
    ab_props(p);ab_prop(p,".geom",0,0,0,3,0,geom);return ab_compound(w,p);
}
fn ab_material_name(p,id) {
    ax_copy(p,"Material_",9);let div=1;while id/div>=10 {div=div*10;}
    let k=9;while div {store8(p+k,48+(id/div)%10);div=div/10;k=k+1;}
    store8(p+k,0);return p;
}
fn ab_set(c,first,digest) {
    let w=load64(c+8);let p=ab_props(load64(c+88));let data=load64(c+56);
    let refs=load64(c+64);let count=load64(c+24);
    ab_prop(p,".selfBnds",1,11,6,1,load64(c+24),load64(c+128));
    if load64(c+136) {
        let column=5+first;
        ab_key(load64(c+72)+column*load64(c+168)*16,count*16,digest);
        ab_property(p,".faces",2,6,1,0,count,ab_stream(c,column),0);
    }else {
        let i=first;let n=0;while i {
            gpu_store_u32(data+4*n,i-1);n=n+1;i=load64(load64(c+120)+8*(i-1));
        }
        store64(refs,ab_sample(c,4*n));store64(refs+8,0x8000000000000000);
        ax_copy(digest,data-16,16);
        ab_prop(p,".faces",2+(n==1),6,1,0,1,ab_group(w,refs,2));
    }
    let set=ab_compound(w,p);ab_props(p);ab_prop(p,".faceset",0,0,0,7,0,set);
    store64(refs,ab_compound(w,p));let hash=load64(c+96);ax_copy(hash,digest,16);
    store64(hash+16,0);store64(hash+24,0);store64(refs+8,ab_data(w,hash,32));
    return ab_group(w,refs,2);
}
fn ab_objects(c) {
    let w=load64(c+8);let pool=load64(c);let n=load64(c+144);
    let refs=ax_take(pool,(n+2)*8);let names=ax_take(pool,n*24+32);let keys=ax_take(pool,(n+2)*16);
    if !refs || !names || !keys {return 0;}
    let mesh=ab_mesh_props(c);store64(refs,mesh);
    // Deterministic object comparison digests from the actual sample keys.
    // These are local to this writer, not identity tokens across software.
    ab_key(load64(c+72),load64(c+80),keys);let meshBytes=load64(c+80);
    let end=names;let i=0;let used=0;
    while i<n {
        let face=load64(load64(c+112)+i*8);
        if face {
            used=used+1;let set=ab_set(c,face,keys+used*16);store64(refs+used*8,set);
            end=ab_child(end,ab_material_name(load64(c+96),i+1),8);store64(c+80,meshBytes);
        }
        i=i+1;
    }
    ax_copy(end,keys,16);ab_key(keys+16,used*16,end+16);
    store64(refs+8*(used+1),ab_data(w,names,end+32-names));let object=ab_group(w,refs,used+2);
    let p=ab_props(load64(c+88));ab_prop(p,".childBnds",1,11,6,1,load64(c+24),load64(c+128));
    store64(refs,ab_compound(w,p));store64(refs+8,object);
    end=ab_child(names,"Geometry",4);
    ab_key(load64(c+72),load64(c+24)*16,end);ab_key(keys,16*(used+1),end+16);
    store64(refs+16,ab_data(w,names,end+32-names));return ab_group(w,refs,3);
}
fn ab_start(c) {
    let w=load64(c+8);let scratch=load64(c+96);let root=scratch+1024;
    ae_text(w,"Ogawa");ae_char(w,255);ae_char(w,0);ae_char(w,1);ab_u64(w,0);
    store64(root,ab_word(w,0,scratch));store64(root+8,ab_word(w,10803,scratch));
    return !load64(w+40);
}
fn ab_finish_archive(c) {
    let w=load64(c+8);let scratch=load64(c+96);let root=scratch+1024;
    let tree=ab_objects(c);if !tree {return 0;}store64(root+16,tree);
    store64(root+24,ab_text(w,"_ai_Application=Flexscript;_ai_Description=World-space mesh cache"));
    store64(root+32,ab_time(w,scratch,load64(c+24),load64(c+32)));
    store64(root+40,ab_metadata(w,scratch));let offset=ab_group(w,root,6);
    if !ae_flush(w) {return 0;}store64(scratch,offset);return syscall(18,load64(w),scratch,8,8,0,0)==8;
}
fn ab_initialize(c,frames,count,fps) {
    let a=load64(frames);let n=asset_count(a);if !n {return 0;}
    store64(c+144,asset_material_count(a));
    let pool=load64(c);ax_xyz(c+16,frames,count,fps);store64(c+40,a);store64(c+48,n);
    let data=ax_take(pool,16+ax_max(48,n*36));let links=ax_take(pool,ax_max(16,count*16));
    let keys=ax_take(pool,16*(4*count+4));let properties=ax_take(pool,512);let tmp=ax_take(pool,1080);
    let heads=ax_take(pool,8*asset_material_count(a));let next=ax_take(pool,n*8);
    if !data || !links || !keys || !properties || !tmp || !heads || !next {return 0;}
    ax_xyz(c+56,data+16,links,keys);store64(c+88,properties);store64(c+96,tmp);
    store64(c+112,heads);store64(c+120,next);
    let i=n;while i {
        i=i-1;let id=load64(asset_triangle(a,i)+72);if !asset_material(a,id) {return 0;}
        let head=heads+(id-1)*8;store64(next+i*8,load64(head));store64(head,i+1);
        if asset_attributes(a,i)&1 {store64(c+104,1);}
    }
    let j=1;while j<count {
        let b=load64(frames+8*j);if asset_count(b)!=n {return 0;}
        i=0;while i<n {
            if load64(asset_triangle(a,i)+72)!=load64(asset_triangle(b,i)+72) ||
                ((asset_attributes(a,i)^asset_attributes(b,i))&1) {return 0;}
            i=i+1;
        }
        j=j+1;
    }
    return 1;
}
fn asset_write_alembic_frames(frames,count,fps,path) {
    if !frames || count<1 || count>AB_MAX_SAMPLES || fps<1 || fps>1000 {return 0;}
    let pool=ax_pool();if !pool {return 0;}let c=ax_take(pool,168);if !c {return ax_release(pool);}store64(c,pool);
    if !ab_initialize(c,frames,count,fps) {return ax_release(pool);}
    let w=ae_open(pool,path);if !w {return ax_release(pool);}store64(c+8,w);
    let ok=ae_close(w,ab_start(c) && ab_finish_archive(c));ax_release(pool);return ok;
}
fn asset_write_alembic(a,path) {
    let frame=alloc(8);if frame<=0 {return 0;}store64(frame,a);
    let ok=asset_write_alembic_frames(frame,1,24,path);ax_drop(frame,8);return ok;
}

// A changing-topology cache writes samples immediately, keeping only
// references, sample keys and enough scratch space for one mesh. The caller
// can release each mesh immediately after asset_abc_frame returns.
fn ab_stream_release(c,ok) {
    let written=ae_close(load64(c+8),ok);
    if load64(c+56) {ax_drop(load64(c+56)-16,16+44*load64(c+152));}
    ax_drop(load64(c+72),32*(6+load64(c+144))*load64(c+168));
    ax_release(load64(c));return written;
}
fn asset_abc_abort(c) {if !c {return 0;}return ab_stream_release(c,0);}
fn asset_abc_open(path,fps,materials,uv) {
    if !path || !ax_len(path) || fps<1 || fps>1000 || materials<1 || materials>4096 ||
        (uv!=0 && uv!=1) {return 0;}
    let pool=ax_pool();if !pool {return 0;}
    let c=ax_take(pool,176);let target=ax_string(pool,path);
    if !c || !target {return ax_release(pool);}
    store64(c,pool);store64(c+32,fps);store64(c+104,uv);store64(c+144,materials);
    store64(c+64,ax_take(pool,16));
    store64(c+88,ax_take(pool,512));store64(c+96,ax_take(pool,1080));
    store64(c+112,ax_take(pool,8*materials));
    store64(c+160,ax_take(pool,8*materials));
    if !load64(c+64) || !load64(c+88) || !load64(c+96) ||
       !load64(c+112) || !load64(c+160) {return ax_release(pool);}
    let w=ae_open(pool,target);if !w {return ax_release(pool);}
    store64(c+8,w);if !ab_start(c) {return asset_abc_abort(c);}return c;
}
// Grow all key columns and link columns together. Bounds use only one
// link per frame. Their unused half stays zero and follows the same stride.
fn ab_reserve_columns(c) {
    let count=load64(c+24);let old=load64(c+168);if count<old {return 1;}
    let columns=6+load64(c+144);let limit=ax_min(AB_MAX_SAMPLES,268435456/(32*columns));
    if count>=limit {return 0;}
    let cap=ax_min(limit,ax_max(16,old*2));
    let p=alloc(32*columns*cap);if p<=0 {return 0;}
    let prev=load64(c+72);
    if prev {
        let i=0;
        while i<2*columns {
            ax_copy(p+i*cap*16,prev+i*old*16,count*16);i=i+1;
        }
        ax_drop(prev,32*columns*old);
    }
    store64(c+72,p);store64(c+136,p+16*columns*cap);store64(c+168,cap);return 1;
}
fn ab_reserve_frame(c,n) {
    if n<=load64(c+152) {return 1;}
    let cap=64;while cap<n {cap=cap*2;}
    let p=alloc(16+44*cap);if p<=0 {return 0;}
    if load64(c+56) {ax_drop(load64(c+56)-16,16+44*load64(c+152));}
    store64(c+56,p+16);store64(c+120,p+16+36*cap);store64(c+152,cap);return 1;
}
fn ab_column_sample(c,a,kind,bytes) {
    let frame=load64(c+24);let base=kind*load64(c+168)*16;
    store64(c+80,base+16*frame);
    let at=load64(c+136)+base;let sample=0;
    if kind<6 {sample=ab_values(c,a,kind);}else {sample=ab_sample(c,bytes);}
    if !sample || load64(load64(c+8)+40) {return 0;}
    if kind {
        store64(at+16*frame,sample);store64(at+16*frame+8,0x8000000000000000);
    }else {store64(at+8*frame,sample);}
    return 1;
}
// All meshes must be nonempty and have valid material IDs in the declared
// range. A failed append invalidates this private output until close/abort.
fn asset_abc_frame(c,a) {
    if !c {return 0;}let w=load64(c+8);if load64(w+40) {return 0;}
    let n=asset_count(a);let count=load64(c+24);let materials=load64(c+144);
    if !n || !ab_reserve_columns(c) || !ab_reserve_frame(c,n) {return ae_error(w);}
    store64(c+48,n);
    let seen=load64(c+112);let heads=load64(c+160);let next=load64(c+120);
    let i=0;while i<materials {store64(heads+8*i,0);i=i+1;}
    i=n;
    while i {
        i=i-1;let id=load64(asset_triangle(a,i)+72);
        if id<1 || id>materials || !asset_material(a,id) ||
            (load64(c+104) && !(asset_attributes(a,i)&1)) {return ae_error(w);}
        let head=heads+8*(id-1);store64(next+8*i,load64(head));store64(head,i+1);
        store64(seen+8*(id-1),id);
    }
    i=0;while i<6 {
        if (i!=4 || load64(c+104)) && !ab_column_sample(c,a,i,0) {return ae_error(w);}
        i=i+1;
    }
    let data=load64(c+56);i=0;
    while i<materials {
        let face=load64(heads+i*8);let size=0;
        while face {
            gpu_store_u32(data+size,face-1);size=size+4;face=load64(next+8*(face-1));
        }
        if !ab_column_sample(c,a,6+i,size) {return ae_error(w);}i=i+1;
    }
    store64(c+24,count+1);return 1;
}
fn asset_abc_close(c) {
    if !c {return 0;}let count=load64(c+24);
    if !count || load64(load64(c+8)+40) {return asset_abc_abort(c);}
    // Gather only live geometry keys in property-major order. Face-set
    // columns follow these six columns and stay available to ab_set.
    let keys=load64(c+72);let at=0;let k=0;
    while k<6 {
        if k!=4 || load64(c+104) {
            ax_copy(keys+at,keys+k*load64(c+168)*16,count*16);at=at+count*16;
        }
        k=k+1;
    }
    store64(c+80,at);return ab_stream_release(c,ab_finish_archive(c));
}
