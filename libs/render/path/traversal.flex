// Slab intersection with one reciprocal per direction component per
// traversal. A large finite reciprocal keeps zero directions parallel
// without multiplying zero by infinity at a box face. All distances in
// the slab test are Q16 units represented as binary32.
import "../../../lib/rdna.flex";
import "math.flex";
fn pt_inverse(d) {
    if !d {return 0x5e800000;}
    return gpu_f32_mul(0x47800000,gpu_f32_rcp_approx(d));
}
fn pt_min_float(a,b) {return gpu_f32_max(a^2147483648,b^2147483648)^2147483648;}
fn pt_slab(p,x,y,z,u,v,w,limit) {
    let x0=gpu_f32_mul(gpu_f32_sub(gpu_load_u32(p+8),x),u);
    let y0=gpu_f32_mul(gpu_f32_sub(gpu_load_u32(p+12),y),v);
    let z0=gpu_f32_mul(gpu_f32_sub(gpu_load_u32(p+16),z),w);
    let x1=gpu_f32_mul(gpu_f32_sub(gpu_load_u32(p+20),x),u);
    let y1=gpu_f32_mul(gpu_f32_sub(gpu_load_u32(p+24),y),v);
    let z1=gpu_f32_mul(gpu_f32_sub(gpu_load_u32(p+28),z),w);
    let near=gpu_f32_max(gpu_f32_max(pt_min_float(x0,x1),pt_min_float(y0,y1)),gpu_f32_max(pt_min_float(z0,z1),0));
    let far=pt_min_float(pt_min_float(gpu_f32_max(x0,x1),gpu_f32_max(y0,y1)),pt_min_float(gpu_f32_max(z0,z1),limit));
    // near is non-negative. A negative far plane is behind the origin.
    return near<=far && far<2147483648;
}
fn pt_limit(t) {return pt_float(t+16+(t>>18));}
fn pt_mesh_hit(tree,leaves,ox,oy,oz,dx,dy,dz) {
    let end=tree+load64(tree);let p=tree+32;
    let best=4294967295;let hit=0;let limit=pt_limit(best);
    let sx=pt_float(ox);let sy=pt_float(oy);let sz=pt_float(oz);
    let vx=pt_small(dx);let vy=pt_small(dy);let vz=pt_small(dz);
    let u=pt_inverse(vx);let v=pt_inverse(vy);let w=pt_inverse(vz);
    while p<end {
        let tag=load64(p);let step=32;
        if tag>>32 {
            let leaf=leaves+((tag>>48)&65535)*64;
            let f=gpu_rdna_triangle_t(leaf,0x47800000,sx,sy,sz,vx,vy,vz);
            if f>=0x37800000 && f<0x47800000 {
                let t=(((f&8388607)|8388608)<<8)>>(142-(f>>23));
                if t<best || (t==best && ((tag>>48)&65535)<((hit>>48)&65535)) {
                    best=t;hit=tag|t;limit=pt_limit(t);
                }
            }
        }else if !pt_slab(p,sx,sy,sz,u,v,w,limit) {step=tag;}
        p=p+step;
    }
    return hit;
}
