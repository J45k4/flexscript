import "support.flex";
import "../../libs/physics/particles/render.flex";
import "../../libs/fx/particles.flex";
import "../../libs/render/rdna_mesh/builder.flex";
import "../../libs/render/rdna_mesh/query.flex";

fn pc_points() {
    let w=part_world(3,3);
    part_grain(w,0,0,0,part_one(),part_one());
    let p=part_liquid(w,part_ratio(1,2),part_i(-2),part_i(3),part_ratio(1,8));
    part_velocity(p,part_i(-2),part_i(3),part_ratio(1,2)); part_tag(p,14);
    part_rigid(w,0,0,0,part_one(),0);
    let out=alloc(88); store64(out+80,42);
    ft_eq(part_points(w,out,1,7),-1,"point capacity enforced");
    ft_eq(part_points(w,out,1,2),1,"filter liquid only");
    ft_eq(load64(out),32768,"Q16 X"); ft_eq(load64(out+8),-131072,"signed Y");
    ft_eq(load64(out+16),196608,"Q16 Z"); ft_eq(load64(out+24),8192,"radius");
    ft_eq(load64(out+32),-131072,"velocity X"); ft_eq(load64(out+48),32768,"velocity Z");
    ft_eq(load64(out+56),2,"liquid mask"); ft_eq(load64(out+64),part_id(p),"stable serial");
    ft_eq(load64(out+72),14,"material"); ft_eq(load64(out+80),42,"point canary");
    let sim=fx_sim_new(1);
    ft_eq(part_splats(w,sim,2,0xaabb77,750,1,2),1,"splat liquid");
    ft_eq(fx_sim_count(sim),1,"valid sprite count");
    ft_eq(fx_sim_get(sim,0,1),-2000,"millimetres");
    ft_eq(fx_sim_get(sim,0,3),250,"diameter");
    ft_eq(fx_sim_get(sim,0,4),0xaabb77,"RGB"); ft_eq(fx_sim_get(sim,0,5),750,"alpha");
    ft_eq(fx_sim_get(sim,0,10),3000,"real velocity");
    ft_eq(fx_sim_get(sim,0,12),1,"velocity stretch"); ft_eq(fx_sim_get(sim,0,13),2,"soft blend");
    ft_eq(part_splats(w,sim,3,0,0,0,0),-1,"short sprite buffer");
    ft_eq(fx_sim_count(sim),1,"failure leaves prior samples");
    fx_sim_free(sim); syscall(11,out,88,0,0,0,0); return part_close(w);
}
fn pc_sphere_mesh() {
    let w=part_world(1,0); let p=part_grain(w,0,0,0,part_one(),part_one());
    part_tag(p,42);
    let out=alloc(128*80+8); store64(out+128*80,99);
    let level=0;
    while level<3 {
        let expected=8<<(level*2);
        ft_eq(part_triangles(w,0,0,1,level),expected,"count-only mode");
        let n=part_triangles(w,out,expected,1,level);
        ft_eq(n,expected,"spherical subdivisions");
        let tree=mesh_build(out,n);
        ft_ok(tree,"renderer accepts sphere triangles");
        if tree {
            let hit=mesh_hit(tree,0,0,3*65536,0,0,-65536);
            ft_eq(hit&4294967295,2*65536,"axial ray hits sphere pole");
            ft_eq((hit>>32)&65535,42,"ray material");
            syscall(11,tree,mesh_bytes(tree)+n*16,0,0,0,0);
        }
        level=level+1;
    }
    ft_eq(load64(out+128*80),99,"mesh bounds");
    store64(out+80,77);
    ft_eq(part_triangles(w,out,1,1,2),-1,"mesh overflow");
    ft_eq(load64(out+80),77,"no partial record after capacity");
    store64(p,part_i(4096));
    ft_eq(part_triangles(w,out,128,1,0),-1,"out-of-scene mesh range");
    syscall(11,out,128*80+8,0,0,0,0);
    return part_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("scene points and existing FX sprite records") { pc_points(); }
    if ft_case("subdivided spherical geometry and renderer ray query") { pc_sphere_mesh(); }
    return ft_summary();
}
