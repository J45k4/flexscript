// Random access to the world-space Ogawa PolyMesh layout emitted by
// alembic.flex. Validate group extents, numeric keys, triangle corner order
// and face-set membership before exposing an owned triangle asset.
import "alembic.flex";

// Reader: read-only mapping, length, sample count, FPS, six streams,
// highest material ID, number of sets, face-set table and scratch.
fn asset_abc_frames(r) {if !r {return 0;}return load64(r+16);}
fn asset_abc_fps(r) {if !r {return 0;}return load64(r+24);}
// Nearest sample in Q16 seconds. Hold the end poses outside the clip.
fn asset_abc_index(r,seconds) {
    if !r {return -1;}
    let t=ax_max(0,ax_min(seconds,AB_MAX_SAMPLES*65536));
    return ax_min(asset_abc_frames(r)-1,(t*asset_abc_fps(r)+32768)>>16);
}
fn asset_abc_drop(r) {
    if !r {return 0;}
    ax_drop(load64(r),load64(r+8));ax_drop(load64(r+96),load64(r+88)*16);return ax_drop(r,272);
}
fn abr_group(r,at,lo,hi) {
    if at<16 || at>load64(r+8)-8 {return 0;}
    let p=load64(r)+at;let count=load64(p);
    if count<lo || count>hi || count>(load64(r+8)-at-8)/8 {return 0;}return p+8;
}
fn abr_data(r,at,lo,hi) {
    if at>=0 {return 0;}at=at&0x7fffffffffffffff;
    if at<16 || at>load64(r+8)-8 {return 0;}
    let p=load64(r)+at;let n=load64(p);
    if n<lo || n>hi || n>load64(r+8)-at-8 {return 0;}return p+8;
}
fn abr_equal(p,n,text) {
    if n!=ax_len(text) {return 0;}
    let i=0;while i<n {if load8(p+i)!=load8(text+i) {return 0;}i=i+1;}return 1;
}
fn abr_stream(r,at,stride) {
    let count=asset_abc_frames(r);let g=abr_group(r,at,stride,count*stride);
    if !g || (load64(g-8)!=stride && load64(g-8)!=stride*count) {return 0;}
    if stride==2 {
        let i=1;while i<load64(g-8) {
            if load64(g+8*i)!=0x8000000000000000 {return 0;}i=i+2;
        }
    }
    return g;
}
fn abr_set_id(name,len) {
    if len<10 || len>14 || !abr_equal(name,9,"Material_") {return 0;}
    let i=9;let id=0;
    while i<len {
        let c=load8(name+i);if c<48 || c>57 {return 0;}
        id=id*10+c-48;i=i+1;
    }
    if id>65536 {return 0;}return id;
}
fn abr_sets(r,mesh) {
    let count=load64(mesh-8)-2;let names=abr_data(r,load64(mesh+8*(count+1)),32,32+count*19);
    if !names || count<1 {return 0;}
    let end=names+load64(names-8)-32;let table=alloc(count*16);if table<=0 {return 0;}
    store64(r+88,count);store64(r+96,table);
    let i=0;let previous=0;
    while i<count {
        if end-names<5 {return 0;}
        let len=ax_word32(names);if len>end-names-5 || load8(names+4+len)!=8 {return 0;}
        let id=abr_set_id(names+4,len);if id<=previous {return 0;}
        previous=id;names=names+len+5;
        let set=abr_group(r,load64(mesh+8*(i+1)),2,2);if !set {return 0;}
        let props=abr_group(r,load64(set),2,2);if !props {return 0;}
        let values=abr_group(r,load64(props),3,3);if !values {return 0;}
        let stream=abr_stream(r,load64(values+8),2);if !stream {return 0;}
        store64(table+16*i,id);store64(table+16*i+8,stream);i=i+1;
    }
    store64(r+80,previous);return names==end;
}
fn abr_index(r) {
    let base=load64(r);if !abr_equal(base,5,"Ogawa") || load8(base+5)!=255 ||
        load8(base+6) || load8(base+7)!=1 {return 0;}
    let root=abr_group(r,load64(base+8),6,6);if !root {return 0;}
    let version=abr_data(r,load64(root),4,4);
    let library=abr_data(r,load64(root+8),4,4);
    if !version || !library || ax_word32(version) || ax_word32(library)!=10803 {return 0;}
    let meta=abr_data(r,load64(root+24),1,1024);
    if !meta || !abr_equal(meta,load64(meta-8),"_ai_Application=Flexscript;_ai_Description=World-space mesh cache") {return 0;}
    let ts=abr_data(r,load64(root+32),24,48);
    if !ts || ax_word32(ts)!=1 || load64(ts+4)!=0x3ff0000000000000 ||
        ax_word32(ts+12)!=1 || load64(ts+16) {return 0;}
    let frames=1;let fps=24;
    if load64(ts-8)!=24 {
        if load64(ts-8)!=48 || ax_word32(ts+36)!=1 || load64(ts+40) {return 0;}
        frames=ax_word32(ts+24);let dt=load64(ts+28);
        if frames<2 || frames>AB_MAX_SAMPLES || !f64_is_finite(dt) || dt<=0 {return 0;}
        fps=f64_to_i64_nearest(f64_div(0x3ff0000000000000,dt));
        if fps<1 || fps>1000 || dt!=f64_div(0x3ff0000000000000,f64_from_i64(fps)) {return 0;}
    }
    store64(r+16,frames);store64(r+24,fps);
    let scene=abr_group(r,load64(root+16),3,3);if !scene {return 0;}
    let mesh=abr_group(r,load64(scene+8),3,65538);if !mesh {return 0;}
    let props=abr_group(r,load64(mesh),2,2);if !props {return 0;}
    let streams=abr_group(r,load64(props),6,7);if !streams {return 0;}
    let i=0;
    while i<load64(streams-8)-1 {
        let k=i;if k==4 && load64(streams-8)==6 {k=5;}
        let s=abr_stream(r,load64(streams+8*i),1+(i!=0));if !s {return 0;}
        store64(r+32+k*8,s);i=i+1;
    }
    return abr_sets(r,mesh);
}
fn asset_abc_reader(path) {
    if !path || !load8(path) || ax_len(path)>4095 {return 0;}
    return asset_abc_reader_fd(syscall(2,path,0x80900,0,0,0,0));
}
// Takes ownership of an already resolved file, even on failure.
fn asset_abc_reader_fd(fd) {
    if fd<0 {return 0;}
    let r=alloc(272);if r<=0 {return ax_close(fd);}
    let stat=r+120;
    if syscall(5,fd,stat,0,0,0,0)<0 || (ax_word32(stat+24)&0xf000)!=0x8000 {
        ax_close(fd);return asset_abc_drop(r);
    }
    let bytes=load64(stat+48);let map=0;
    if bytes>=72 && bytes<=1073741824 {map=syscall(9,0,bytes,1,2,fd,0);}
    ax_close(fd);if map<=0 {return asset_abc_drop(r);}
    store64(r,map);store64(r+8,bytes);
    if !abr_index(r) {return asset_abc_drop(r);}return r;
}
fn abr_buffer(r,stream,frame,lo,hi,stride) {
    let j=0;if load64(stream-8)>stride {j=frame*stride*8;}
    let buf=abr_data(r,load64(stream+j),lo+16,hi+16);if !buf {return 0;}
    let key=ab_key(buf+16,load64(buf-8)-16,r+104);
    if load64(key)!=load64(buf) || load64(key+8)!=load64(buf+8) {return 0;}return buf+16;
}
fn abr_sample(r,stream,frame,lo,hi) {return abr_buffer(r,stream,frame,lo,hi,2);}
fn abr_bounds(r,a,frame) {
    let box=abr_buffer(r,load64(r+32),frame,48,48,1);
    if !box || !asset_bounds(a,r+120) {return 0;}
    // The box is stored in binary64, while the point stream is binary32.
    // Compare at the precision of the point stream for large coordinates.
    let k=0;
    while k<48 {
        let value=load64(box+k);
        if !f64_is_finite(value) || f64_gt(f64_magnitude(value),0x4140000000000000) ||
            gpu_f32_pack(value)!=gpu_f32_pack(ax_from_q16(load64(r+120+k))) {return 0;}
        k=k+8;
    }
    return 1;
}
fn abr_layers(r,a,frame) {
    let table=load64(r+96);let i=0;let remaining=asset_count(a);
    while i<load64(r+88) {
        let id=load64(table+16*i);let links=load64(table+16*i+8);
        let faces=abr_sample(r,links,frame,0,remaining*4);if !faces {return 0;}
        let size=load64(faces-24)-16;if size%4 {return 0;}
        let j=0;
        while j<size {
            let at=ax_word32(faces+j);let t=asset_triangle(a,at);
            if !t || load64(t+72) {return 0;}
            store64(t+72,id);remaining=remaining-1;j=j+4;
        }
        let name=ab_material_name(r+120,id);
        let owned=ax_string(load64(a+64),name);if !owned {return 0;}
        store64(asset_material(a,id)+104,owned);i=i+1;
    }
    return !remaining;
}
fn abr_vec(p,f,bytes,limit) {
    let k=0;
    while k<bytes {
        let v=gpu_f32_unpack(ax_word32(f+k/2));
        if !f64_is_finite(v) || f64_gt(f64_magnitude(v),0x4140000000000000) {return 0;}
        let q=ax_q16(v);if q< -limit || q>limit {return 0;}
        store64(p+k,q);k=k+8;
    }
    return 1;
}
fn asset_abc_snapshot(r,frame) {
    if !r || frame<0 || frame>=asset_abc_frames(r) {return 0;}
    let counts=abr_sample(r,load64(r+56),frame,4,8388608);if !counts {return 0;}
    let bytes=load64(counts-24)-16;if bytes%4 {return 0;}let n=bytes/4;
    let pos=abr_sample(r,load64(r+40),frame,n*36,n*36);
    let idx=abr_sample(r,load64(r+48),frame,n*12,n*12);
    let normal=abr_sample(r,load64(r+72),frame,n*36,n*36);
    if !pos || !idx || !normal {return 0;}
    let uv=0;
    if load64(r+64) {
        uv=abr_sample(r,load64(r+64),frame,n*24,n*24);if !uv {return 0;}
    }
    let a=asset_create(n,load64(r+80));if !a {return 0;}store64(a+16,n);
    let i=0;
    while i<n {
        if ax_word32(counts+4*i)!=3 {return asset_free(a);}
        let t=asset_triangle(a,i);let j=0;
        while j<3 {
            let v=i*3+j;let src=i*3+2-j;
            if ax_word32(idx+src*4)!=v || !abr_vec(t+j*24,pos+v*12,24,137438953471) ||
                !abr_vec(asset_normal(a,i,j),normal+src*12,24,65536) ||
                (uv && !abr_vec(asset_uv(a,i,j),uv+src*8,16,137438953471)) {return asset_free(a);}
            j=j+1;
        }
        let tag=load64(a+56)+16*i;store64(tag,-1);store64(tag+8,2+(uv!=0));i=i+1;
    }
    if !abr_bounds(r,a,frame) || !abr_layers(r,a,frame) {return asset_free(a);}return a;
}
