// Bind a cached scalar volume to the regular scene_volume transport path.
// There is no solver state here. The scene borrows the uploaded cells until
// the next successful update, or until the owner drops the buffer.
import "../../assets/vdb-read.flex";
import "host.flex";

fn path_fog_create(n) {
    if n<2 || n>256 || !hsa_is_open {return 0;}
    let bytes=8*n*n*n;let f=alloc(32+bytes);if f<=0 {return 0;}
    ax_xyz(f,n,bytes,film_memory(bytes));return f;
}
fn path_fog_drop(f) {
    if !f {return 0;}
    film_check(hsa_free(load64(f+16)));return ax_drop(f,32+load64(f+8));
}
// Transfer the last upload to a read-only handle. Only the reusable
// staging buffer has a CPU cube. A pinned pose owns just its device data.
fn path_fog_pin(f) {
    if !f || !load64(f+8) || !load64(f+24) {return 0;}
    let pose=alloc(32);if pose<=0 {return 0;}
    let next=hsa_alloc_gpu(load64(f+8));if !next {return ax_drop(pose,32);}
    ax_copy(pose,f,32);store64(pose+8,0);
    store64(f+16,next);store64(f+24,0);return pose;
}
fn path_fog_channel(f,r,name,shift,ox,oy,oz) {
    if !name {return 1;}
    let n=load64(f);let sites=asset_vdb_samples(r,name);if !sites {return 0;}
    let count=asset_vdb_active(r,name);let i=0;
    while i<count {
        let s=sites+i*32;
        let x=load64(s)-ox;let y=load64(s+8)-oy;let z=load64(s+16)-oz;
        let q=(load64(s+24)+8)>>4;
        if x<0 || x>=n || y<0 || y>=n || z<0 || z>=n || q>65535 {return 0;}
        let p=f+32+8*(x+n*(y+n*z));
        store64(p,load64(p)|(q<<shift));i=i+1;
    }
    return 1;
}
// All named fields must occupy the same lattice. A null name gives a
// constant zero channel. Q16 values round to the live solver's Q12 format.
fn path_fog_read(f,r,density,heat,fuel,ox,oy,oz) {
    if !f || !load64(f+8) || !r || (!density && !heat) || !av_inside(ox) || !av_inside(oy) || !av_inside(oz) {return 0;}
    let scale=asset_vdb_voxel(r,density);if !density {scale=asset_vdb_voxel(r,heat);}
    if !scale || (heat && asset_vdb_voxel(r,heat)!=scale) || (fuel && asset_vdb_voxel(r,fuel)!=scale) {return 0;}
    h_zero(f+32,load64(f+8));
    if !path_fog_channel(f,r,density,0,ox,oy,oz) || !path_fog_channel(f,r,heat,16,ox,oy,oz) ||
        !path_fog_channel(f,r,fuel,32,ox,oy,oz) {return 0;}
    film_check(hsa_upload(load64(f+16),f+32,load64(f+8)));
    store64(f+24,scale);return 1;
}
// The caller chooses the world-space extent. At native scale the width
// is the number of cells times the voxel size, both expressed in metres.
fn path_fog_bind(w,f,x,y,z,extent,density,brightness) {
    if !w || !f || !load64(f+24) {return 0;}
    return scene_volume(w,load64(f+16),load64(f),0,x,y,z,extent,density,brightness);
}
