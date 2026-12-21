import "support.flex";
import "../../libs/physics/particles/rigid.flex";

fn pc_body() {
    let bytes=ph_world_bytes_raw(1,0,1,0);
    let rigid=ph_world_init_raw(alloc(bytes),1,0,1,0);
    ph_vset(rigid+128,0,0,0);
    let two=gpu_f32_from_i64(2);
    ph_body_add_raw(rigid,1,0,0,0,two,two,two,two);
    return rigid;
}
fn pc_close_body(rigid) { return syscall(11,rigid,load64(rigid+112),0,0,0,0); }
fn pc_attached() {
    let rigid=pc_body(); let b=ph_body(rigid,0);
    let w=part_world(2,1);
    ft_eq(part_ph_sample(w,rigid,1,0,0,0,part_one()),0,"invalid body index");
    ft_eq(part_ph_sample(w,rigid,0,f64_nan(),0,0,part_one()),0,"nonfinite offset");
    let probe=part_ph_sample(w,rigid,0,0,part_one(),0,part_ratio(1,2));
    ft_ok(probe,"attach sample");
    ft_eq(part_child(probe,1),0,"sample metadata is private");
    let grain=part_grain(w,part_i(-1),part_one(),0,part_ratio(1,2),part_one());
    part_surface(grain,0,0,0,0); part_velocity(grain,part_i(2),0,0);
    ft_gt(part_collide(w),0,"contact");
    pc_vec(part_reaction(probe),part_i(2),0,0,"sample reaction");
    ft_eq(part_ph_push(w,grain),0,"ordinary grain rejected");
    ft_ok(part_ph_push(w,probe),"apply rigid impulse");
    ft_ok(part_ph_push(w,probe),"second push is a no-op");
    pc_vec(part_reaction(probe),0,0,0,"consumed");
    pc_near(gpu_f32_unpack(load64(b+64)),part_one(),part_ratio(1,100000),"rigid translation");
    pc_near(gpu_f32_unpack(load64(b+104)),part_i(-1),part_ratio(1,100000),"off-centre recoil");
    ft_ok(ph_step(rigid),"rigid integration");
    ft_ok(part_ph_pull(w,probe),"update attachment after rigid step");
    ft_ok(f64_gt(load64(probe),0),"sample follows both rotation and translation");
    pc_near(load64(probe+24),part_i(2),part_ratio(1,1000),"rigid point velocity");
    part_close(w); return pc_close_body(rigid);
}
fn pc_surface_moment() {
    let rigid=pc_body(); let b=ph_body(rigid,0);
    let w=part_world(2,1);
    let p=part_ph_sample(w,rigid,0,0,0,0,part_ratio(1,2));
    let g=part_grain(w,0,part_one(),0,part_ratio(1,2),part_one());
    part_surface(g,part_one(),part_one(),0,0); part_surface(p,part_one(),part_one(),0,0);
    part_velocity(g,part_one(),part_i(-1),0);
    part_collide(w);
    pc_eq(load64(part_torque(p)+16),part_ratio(-1,7),"tangential sample moment");
    part_ph_push(w,p);
    pc_near(gpu_f32_unpack(load64(b+104)),part_ratio(-1,14),part_ratio(1,100000),"intrinsic sample torque");
    part_close(w); return pc_close_body(rigid);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("two-way sampled rigid coupling") { pc_attached(); }
    if ft_case("finite contact arm torque transfer") { pc_surface_moment(); }
    return ft_summary();
}
