import "../../../lib/rdna.flex";
import "query.flex";

// Ray and leaf coordinates share the same 65536 scale, so the returned
// float distance is in world units. The integer segment test prunes boxes.
fn mesh_hw_hit(tree,leaves,ox,oy,oz,dx,dy,dz) {
    let end=tree+load64(tree);let p=tree+8;
    let best=4294967295;let hit=0;
    let sx=gpu_f32_from_i64(ox);let sy=gpu_f32_from_i64(oy);let sz=gpu_f32_from_i64(oz);
    let vx=gpu_f32_from_i64(dx);let vy=gpu_f32_from_i64(dy);let vz=gpu_f32_from_i64(dz);
    while p<end {
        let tag=load64(p);let step=80;
        if tag {
            let leaf=leaves+((tag>>48)&65535)*64;
            let f=gpu_rdna_triangle_t(leaf,0x47800000,sx,sy,sz,vx,vy,vz);
            if f>=0x37800000 && f<0x47800000 {
                let t=(((f&8388607)|8388608)<<8)>>(142-(f>>23));
                if t<best || (t==best && ((tag>>48)&65535)<((hit>>48)&65535)) {
                    best=t;hit=tag|t;
                }
            }
        }else if !mesh_box(p,ox,oy,oz,dx,dy,dz,best+2) {step=load64(p+56);}
        p=p+step;
    }
    return hit;
}
