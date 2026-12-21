import "../../../lib/gpu.flex";
// Immutable 64-byte BVH4 triangle leaves in original primitive order.
// Validate the source with mesh_build before uploading either array.
fn mesh_leaves(triangles,count) {
    if !triangles || count<1 || count>65535 {return 0;}
    let p=alloc(count*64);
    if p<=0 {return 0;}
    let i=0;
    while i<count {
        let j=0;
        while j<9 {
            gpu_store_u32(p+i*64+j*4,gpu_f32_from_i64(load64(triangles+i*80+j*8)));
            j=j+1;
        }
        gpu_store_u32(p+i*64+60,9);
        i=i+1;
    }
    return p;
}
