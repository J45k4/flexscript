import "common.flex";

// The barycentrics
// refer to the original source vertices, even after clipping and winding
// correction. Interpolate with w_i = edge_i / (area * Z_i), then divide by
// the sum stored in the visibility buffer.
fn rz_bary(q,x,y,depth) {
    let a=load64(q);let b=load64(q+8);let c=load64(q+16);
    let sample=rz_sample(x,y);
    x=rz_x(sample)-rz_x(a);y=rz_y(sample)-rz_y(a);
    let eb=x*rz_y(c)-y*rz_x(c);let ec=y*rz_x(b)-x*rz_y(b);
    let ab=load64(q+32);
    let wa=rz_weight(ab,load64(q+24)-eb-ec);
    let wb=rz_weight(ab>>32,eb);let wc=rz_weight(load64(q+40),ec);
    let ua=load64(q+48);let ub=load64(q+56);let uc=load64(q+64);
    let uf=gpu_f32_add(gpu_f32_mul(wa,ua),gpu_f32_add(gpu_f32_mul(wb,ub),gpu_f32_mul(wc,uc)));
    let vf=gpu_f32_add(gpu_f32_mul(wa,ua>>32),gpu_f32_add(gpu_f32_mul(wb,ub>>32),gpu_f32_mul(wc,uc>>32)));
    let scale=gpu_f32_mul(depth,0x47800000);
    let u=pt_clamp(pt_round(gpu_f32_mul(uf,scale)),0,65536);
    let v=pt_clamp(pt_round(gpu_f32_mul(vf,scale)),0,65536-u);
    return rz_pair(u,v);
}
