import "support.flex";
import "../../libs/physics/particles/measure.flex";

fn pc_snapshot(w,s) {
    store64(s,part_total_mass(w)); store64(s+8,part_volume(w));
    store64(s+16,f64_add(part_kinetic(w),part_unresolved(w)));
    part_center(w,s+24); part_momentum(w,s+48); part_angular(w,s+72);
    return s;
}
fn pc_conserved(w,s) {
    let a=pc_snapshot(w,s+96);
    pc_eq(load64(a),load64(s),"mass");
    pc_eq(load64(a+8),load64(s+8),"represented volume");
    pc_eq(load64(a+16),load64(s+16),"kinetic plus unresolved energy");
    pc_vec(a+24,load64(s+24),load64(s+32),load64(s+40),"centre of mass");
    pc_vec(a+48,load64(s+48),load64(s+56),load64(s+64),"linear momentum");
    pc_vec(a+72,load64(s+72),load64(s+80),load64(s+88),"angular momentum about origin");
    return 0;
}
fn pc_split() {
    let w=part_world(66,2048);
    let p=part_grain(w,part_i(-2),0,part_i(3),part_one(),part_i(7));
    part_velocity(p,part_i(4),part_i(-3),part_i(2)); part_spin(p,part_i(-7),part_i(3),part_i(2));
    part_tag(p,9);
    part_grain(w,part_i(20),0,0,part_one(),part_i(2));
    part_rigid(w,0,0,0,part_one(),part_i(5));
    let s=pc_snapshot(w,alloc(192));
    ft_ok(part_focus(w,0,0,0,part_i(6),part_i(7),2),"two levels enabled");
    ft_eq(part_adapt(w),9,"root then eight octants");
    ft_eq(part_count(w),66,"only the grain inside the focus refines");
    ft_eq(part_root_count(w),3,"roots stable");
    ft_eq(part_live(p),0,"root dormant");
    ft_eq(part_velocity(p,0,0,0),0,"cannot change a dormant root's velocity");
    ft_eq(part_tag(p,3),0,"cannot retag an inactive record");
    ft_gt(part_unresolved(w),0,"spinning grain retains unresolved energy");
    pc_conserved(w,s);
    let i=0;
    while i<64 {
        let q=part_at(w,i);
        ft_eq(part_parent(part_parent(q)),p,"family");
        ft_eq(part_material(q),9,"material retained");
        ft_eq(part_level(q),2,"active leaf depth");
        pc_eq(part_radius(q),part_ratio(1,4),"level radius");
        pc_eq(part_mass(q),part_ratio(7,64),"level mass");
        i=i+1;
    }
    ft_eq(part_adapt(w),0,"idempotent focus");
    part_focus(w,part_i(25),0,0,part_one(),part_i(2),2);
    ft_eq(part_adapt(w),9,"bottom up coarsening");
    ft_eq(part_count(w),3,"original resolution");
    ft_eq(part_at(w,0),p,"root address stable");
    pc_conserved(w,s);
    pc_vec(p+48,part_i(-7),part_i(3),part_i(2),"spin restored");
    i=0;
    while i<64 {
        part_focus(w,0,0,0,part_i(6),part_i(7),2); part_adapt(w);
        part_focus(w,0,0,0,0,0,0); part_adapt(w);
        i=i+1;
    }
    ft_eq(load64(w+32),75,"subtree storage recycled");
    pc_conserved(w,s);
    syscall(11,s,192,0,0,0,0);
    return part_close(w);
}
fn pc_limits() {
    let w=part_world(8,28);
    let a=part_liquid(w,0,0,0,part_ratio(1,8));
    let s=pc_snapshot(w,alloc(192));
    ft_eq(part_focus(w,0,0,0,part_i(2),part_one(),1),0,"invalid hysteresis");
    part_focus(w,0,0,0,part_one(),part_i(2),2);
    ft_eq(part_adapt(w),1,"whole octet only");
    ft_eq(part_count(w),8,"capacity");
    ft_eq(part_deferred(w),8,"deferred splits visible");
    pc_conserved(w,s);
    part_focus(w,part_ratio(3,2),0,0,part_one(),part_i(2),1);
    ft_eq(part_adapt(w),0,"retains detail in hysteresis band");
    part_focus(w,part_i(10),0,0,part_one(),part_i(2),1);
    let q=part_child(a,0);
    part_tag(q,5);
    ft_eq(part_adapt(w),0,"different material cannot merge");
    part_tag(q,1);
    let x=load64(q);
    store64(q,part_i(-8));
    ft_eq(part_adapt(w),0,"spray cannot merge at a distance");
    store64(q,x);
    part_velocity(q,part_i(2),0,0); part_merge_speed(w,part_one());
    ft_eq(part_adapt(w),0,"relative motion limit");
    part_merge_speed(w,0); pc_snapshot(w,s);
    ft_eq(part_adapt(w),1,"merge a compact group");
    pc_conserved(w,s);
    ft_gt(part_unresolved(w),0,"relative energy remains accounted for");
    part_freeze(w);
    ft_eq(part_adapt(w),0,"frozen tree");
    syscall(11,s,192,0,0,0,0);
    part_close(w);
    w=part_world(7,4); a=part_grain(w,0,0,0,part_one(),part_one());
    part_focus(w,0,0,0,part_one(),part_i(2),1);
    ft_eq(part_adapt(w),0,"one slot too few");
    ft_eq(part_count(w),1,"atomic refusal");
    ft_eq(part_child(a,0),0,"no incomplete family");
    return part_close(w);
}
fn pc_spin_guard() {
    let w=part_world(8,28);
    part_grain(w,0,0,0,part_one(),part_one());
    part_focus(w,0,0,0,part_one(),part_i(2),1); part_adapt(w);
    let i=0;
    while i<8 {
        let p=part_at(w,i);
        part_velocity(p,part_neg(load64(p+8)),load64(p),0); part_spin(p,0,0,part_one());
        i=i+1;
    }
    part_focus(w,0,0,0,0,0,0);
    ft_eq(part_adapt(w),0,"coarsening cannot create energy to carry angular momentum");
    ft_eq(part_count(w),8,"resolved rotating group retained");
    return part_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("multilevel conservation, identity and recycling") { pc_split(); }
    if ft_case("hysteresis, liquid refinement and merge guards") { pc_limits(); }
    if ft_case("insufficient rotational energy") { pc_spin_guard(); }
    return ft_summary();
}
