// Optional bridge to the existing binary32 rigid-body arena. Axes are
// shared literally. Use the same gravity in both worlds.
import "particles.flex";
import "../api.flex";

fn part_unpack3(dst,src) {
    return part_vec(dst,gpu_f32_unpack(load64(src)),gpu_f32_unpack(load64(src+8)),gpu_f32_unpack(load64(src+16)));
}
fn part_pack3(dst,src) {
    let x=gpu_f32_pack(load64(src)); let y=gpu_f32_pack(load64(src+8)); let z=gpu_f32_pack(load64(src+16));
    if !ph_finite(x) || !ph_finite(y) || !ph_finite(z) { return 0; }
    return ph_vset(dst,x,y,z);
}
// Rigid samples have no children. +144 is the borrowed body, +152 the
// body-space offset and +176 its world-space arm at the time of the pull.
fn part_ph_pull(w,p) {
    if !p || part_kind(p)!=4 || !load64(p+144) { return 0; }
    let b=load64(p+144); let arm=p+176;
    ph_cache_body(b); ph_rotate(arm,b+256,p+152);
    part_unpack3(p,ph_vadd(w+512,b+8,arm));
    part_unpack3(p+24,ph_point_velocity(w+512,b,arm,w+536));
    part_unpack3(p+48,b+88);
    if !part_finite_vec(p) || !part_finite_vec(p+24) || !part_finite_vec(p+48) { return part_fail(w,4); }
    return p;
}
fn part_ph_sample(w,rigid,id,x,y,z,radius) {
    if !rigid || id<0 || id>=load64(rigid+8) || !part_pack3(w+536,part_vec(w+512,x,y,z)) { return 0; }
    let p=part_rigid(w,0,0,0,radius,0);
    if !p { return 0; }
    store64(p+144,ph_body(rigid,id)); part_copy(p+152,w+536);
    return part_ph_pull(w,p);
}
// Consume the sample's linear and angular reactions once. ph_impulse adds
// the lever-arm term. The extra angular impulse is about the sample centre.
fn part_ph_push(w,p) {
    if !p || part_kind(p)!=4 || !load64(p+144) || part_fault(w) { return 0; }
    let b=load64(p+144);
    if load64(b+112) {
        let j=part_pack3(w+512,p+224); let torque=part_pack3(w+536,p+248);
        if !j || !torque { return part_fail(w,4); }
        ph_impulse(b,p+176,j,1065353216,w+560);
        ph_rotate(w+560,b+328,torque); ph_vadd(b+88,b+88,w+560);
    }
    return part_clear_reaction(p);
}
