import "support.flex";
import "topology.flex";
import "../../libs/physics/particles/demo.flex";
import "../../libs/scene/world.flex";

fn pc_match(a,b) {
    if part_count(a)!=part_count(b) || part_ticks(a)!=part_ticks(b) || part_contacts(a)!=part_contacts(b) { return 0; }
    let i=0;
    while i<part_count(a) {
        let p=part_at(a,i); let q=part_at(b,i); let k=0;
        while k<128 {
            if load64(p+k)!=load64(q+k) { return 0; }
            k=k+8;
        }
        i=i+1;
    }
    return 1;
}
fn pc_sand_shot() {
    let a=part_demo_sand(); let b=part_demo_sand();
    ft_ok(a && b,"two independent arenas");
    if !a || !b { return 0; }
    let mass=part_total_mass(a); let volume=part_volume(a);
    ft_eq(part_demo_step(a,-1),0,"negative film interval");
    ft_ok(part_demo_step(a,0),"zero film interval");
    ft_eq(part_count(a),81,"80 grains and the deflector");
    ft_ok(part_demo_step(a,300),"gravel impact");
    ft_ok(part_demo_step(b,137) && part_demo_step(b,163),"segmented impact");
    ft_ok(pc_match(a,b),"deterministic film replay across frame boundaries");
    pc_eq(part_time(a),part_ratio(3,10),"film clock in seconds");
    ft_gt(part_count(a),160,"local detail near impact");
    ft_eq(part_deferred(a),0,"sufficient refinement capacity");
    ft_gt(part_len(part_reaction(part_root(a,0))),part_one(),"deflector receives momentum");
    pc_eq(part_total_mass(a),mass,"gravel shot mass");
    pc_eq(part_volume(a),volume,"gravel shot volume");
    let n=part_count(a); let out=alloc(n*80);
    ft_eq(part_points(a,out,n,5),n,"point export");
    let scene=scene_new(n,3,1);
    scene_material(scene,sc_rgb(2100,1100,500),0,3300,0);
    scene_material(scene,sc_rgb(3200,2100,1100),0,3500,0);
    scene_material(scene,sc_rgb(900,1200,1550),3100,1200,0);
    let i=0; let ok=1;
    while i<n {
        let record=out+80*i;
        if !scene_sphere(scene,load64(record+72),load64(record),load64(record+8),load64(record+16),load64(record+24)) { ok=0; }
        i=i+1;
    }
    ft_ok(ok,"scene accepts particle spheres");
    scene_drop(scene); syscall(11,out,n*80,0,0,0,0);
    part_close(a); return part_close(b);
}
fn pc_water_shot() {
    let w=part_demo_water(); let field=part_demo_field();
    ft_ok(w && field,"water shot and render field");
    if !w || !field { return 0; }
    let iso=part_ratio(35,100); let out=alloc(80*65535); let frame=0;
    while frame<=12 {
        if frame { ft_ok(part_demo_step(w,100),"advance water shot"); }
        pc_eq(part_total_mass(w),part_i(120),"water shot mass");
        ft_ok(part_splat_field(w,field,2),"continuous water field");
        let n=part_field_triangles(field,out,65535,iso,1);
        ft_gt(n,4000,"surface detail within renderer capacity");
        if n>0 { ft_ok(pc_closed(out,n),"all cut edges paired after Q16 conversion"); }
        if frame==6 {
            ft_eq(part_field_triangles(field,0,0,iso,1),n,"measure exact mesh size at impact");
            ft_gt(part_len(part_reaction(part_root(w,0))),part_one(),"water loads the obstacle");
        }
        frame=frame+1;
    }
    syscall(11,out,80*65535,0,0,0,0);
    part_field_close(field); return part_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("deterministic gravel shot and scene spheres") { pc_sand_shot(); }
    if ft_case("water shot and field reconstruction") { pc_water_shot(); }
    return ft_summary();
}
