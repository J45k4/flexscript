// Alembic's Ogawa container uses absolute 64-bit offsets. A set top bit
// denotes a byte block, clear denotes a group of offsets. Empty blocks use
// the same tag with offset zero. Write children before parents.
import "output.flex";
global AB_MAX_SAMPLES=65535;

// MurmurHash3 x64 128-bit sample keys, seed zero, little-endian numeric data.
fn ab_rotate(v,n) {return (v<<n)|((v>>(64-n))&((1<<n)-1));}
fn ab_finish(v) {
    v=(v^((v>>33)&0x7fffffff))*0xff51afd7ed558ccd;
    v=(v^((v>>33)&0x7fffffff))*0xc4ceb9fe1a85ec53;
    return v^((v>>33)&0x7fffffff);
}
fn ab_key(p,bytes,out) {
    let a=0;let b=0;let i=0;
    let c=0x87c37b91114253d5;let d=0x4cf5ad432745937f;
    while i+16<=bytes {
        a=a^(ab_rotate(load64(p+i)*c,31)*d);a=(ab_rotate(a,27)+b)*5+0x52dce729;
        b=b^(ab_rotate(load64(p+i+8)*d,33)*c);b=(ab_rotate(b,31)+a)*5+0x38495ab5;
        i=i+16;
    }
    let low=0;let high=0;let shift=0;
    while i<bytes {
        if shift<64 {low=low|(load8(p+i)<<shift);}else {high=high|(load8(p+i)<<(shift-64));}
        shift=shift+8;i=i+1;
    }
    b=b^(ab_rotate(high*d,33)*c);a=a^(ab_rotate(low*c,31)*d);
    a=a^bytes;b=b^bytes;a=a+b;b=b+a;a=ab_finish(a);b=ab_finish(b);
    a=a+b;b=b+a;store64(out,a);store64(out+8,b);return out;
}
fn ab_u64(w,v) {store64(w+48,v);return ae_bytes(w,w+48,8);}
fn ab_data(w,p,n) {
    if !n {return 0x8000000000000000;}
    let offset=load64(w+32);ab_u64(w,n);ae_bytes(w,p,n);return offset|0x8000000000000000;
}
fn ab_group(w,refs,n) {
    if !n {return 0;}
    let offset=load64(w+32);ab_u64(w,n);ae_bytes(w,refs,8*n);return offset;
}
fn ab_text(w,s) {return ab_data(w,s,ax_len(s));}
fn ab_word(w,v,tmp) {store64(tmp,v);return ab_data(w,tmp,4);}
fn ab_byte_string(p,s) {
    let n=ax_len(s);store8(p,n);ax_copy(p+1,s,n);return p+n+1;
}
fn ab_metadata(w,p) {
    let q=ab_byte_string(p,"interpretation=box");
    q=ab_byte_string(q,"geoScope=vtx;interpretation=point");
    q=ab_byte_string(q,"schema=AbcGeom_PolyMesh_v1;schemaBaseType=AbcGeom_GeomBase_v1");
    q=ab_byte_string(q,"schema=AbcGeom_PolyMesh_v1;schemaBaseType=AbcGeom_GeomBase_v1;schemaObjTitle=AbcGeom_PolyMesh_v1:.geom");
    q=ab_byte_string(q,"arrayExtent=1;geoScope=fvr;interpretation=vector;isGeomParam=true;podExtent=2;podName=float32_t;sourceName=UVMap");
    q=ab_byte_string(q,"arrayExtent=1;geoScope=fvr;interpretation=normal;isGeomParam=true;podExtent=3;podName=float32_t");
    q=ab_byte_string(q,"schema=AbcGeom_FaceSet_v1;schemaBaseType=AbcGeom_GeomBase_v1");
    q=ab_byte_string(q,"schema=AbcGeom_FaceSet_v1;schemaBaseType=AbcGeom_GeomBase_v1;schemaObjTitle=AbcGeom_FaceSet_v1:.faceset");
    return ab_data(w,p,q-p);
}
fn ab_time(w,p,count,fps) {
    gpu_store_u32(p,1);store64(p+4,0x3ff0000000000000);gpu_store_u32(p+12,1);store64(p+16,0);
    if count==1 {return ab_data(w,p,24);}
    gpu_store_u32(p+24,count);store64(p+28,f64_div(0x3ff0000000000000,f64_from_i64(fps)));
    gpu_store_u32(p+36,1);store64(p+40,0);return ab_data(w,p,48);
}
// At most 8 properties with short names per compound in this writer.
// The low size hint controls *all* variable-width integers in a property
// header, including the time index and name length. Keep short clips compact.
fn ab_field(p,value,wide) {
    store8(p,value);if wide {store8(p+1,value>>8);}return p+1+wide;
}
fn ab_props(p) {store64(p,0);store64(p+8,p+96);return p;}
fn ab_property(p,name,kind,pod,extent,meta,count,group,homogeneous) {
    let wide=count>255;
    let q=load64(p+8);let flags=kind|(wide<<2)|(pod<<4)|(extent<<12)|(meta<<20);
    if kind {
        if homogeneous {flags=flags|0x400;}
        if count==1 {flags=flags|0x800;}else {flags=flags|0x100;}
    }
    gpu_store_u32(q,flags);q=q+4;
    if kind {q=ab_field(q,count,wide);if count>1 {q=ab_field(q,1,wide);}}
    let size=ax_len(name);q=ab_field(q,size,wide);ax_copy(q,name,size);
    store64(p+8,q+size);let n=load64(p);store64(p+16+n*8,group);store64(p,n+1);
    return 1;
}
fn ab_prop(p,name,kind,pod,extent,meta,count,group) {
    return ab_property(p,name,kind,pod,extent,meta,count,group,1);
}
fn ab_compound(w,p) {
    let n=load64(p);let start=p+96;
    store64(p+16+8*n,ab_data(w,start,load64(p+8)-start));
    return ab_group(w,p+16,n+1);
}
fn ab_child(p,name,metadata) {
    let n=ax_len(name);gpu_store_u32(p,n);ax_copy(p+4,name,n);store8(p+4+n,metadata);return p+5+n;
}
