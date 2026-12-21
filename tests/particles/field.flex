import "support.flex";
import "topology.flex";
import "../../libs/physics/particles/field.flex";
import "../../libs/render/rdna_mesh/builder.flex";
import "../../libs/render/rdna_mesh/query.flex";

fn pc_scalar() {
    ft_eq(part_field_new(1,2,3,0,0,0,part_one()),0,"too few grid vertices");
    ft_eq(part_field_new(512,512,512,0,0,0,part_one()),0,"excessive grid volume");
    ft_eq(part_field_new(3,3,3,0,0,0,0),0,"empty cell size");
    let w=part_world(1,0); part_liquid(w,0,0,0,part_ratio(1,8));
    let f=part_field_new(21,23,25,part_ratio(-10,16),part_ratio(-11,16),part_ratio(-12,16),part_ratio(1,16));
    let n=part_field_count(f);
    ft_eq(n,21*23*25,"rectangular extent");
    ft_eq(part_field_at(f,20,23,3),0,"bounds");
    ft_ok(part_splat_field(w,f,2),"liquid deposit");
    let centre=part_field_at(f,10,11,12);
    pc_eq(load64(centre),0x3fd45f306dc9c883,"self contribution is 1/pi");
    pc_eq(load64(centre+4*8),f64_mul(part_ratio(1,4),load64(centre)),"kernel at one smoothing length");
    pc_eq(load64(centre+8*8),0,"compact support");
    let sum=0; let i=0;
    while i<n { sum=f64_add(sum,load64(f+1024+i*8)); i=i+1; }
    pc_near(f64_div(sum,part_i(4096)),part_volume(w),part_ratio(1,100000),"integrated volume");
    let dst=alloc(n*8+8); store64(dst+n*8,77);
    ft_eq(part_field_q12(f,dst,n-1),-1,"volume capacity");
    ft_eq(part_field_q12(f,dst,n),n,"packed volume");
    ft_eq(load64(dst+centre-f-1024),1304,"x-fastest Q12 occupancy");
    ft_eq(load64(dst+n*8),77,"volume canary");
    part_splat_field(w,f,1);
    pc_eq(load64(centre),0,"replacement clears old samples");
    ft_eq(part_field_triangles(f,0,0,part_ratio(1,10),1),0,"empty mesh");
    syscall(11,dst,n*8+8,0,0,0,0); part_field_close(f);
    return part_close(w);
}
fn pc_shell() {
    let w=part_world(1,0); part_liquid(w,0,0,0,part_ratio(1,8));
    let f=part_field_new(13,13,13,part_ratio(-3,4),part_ratio(-3,4),part_ratio(-3,4),part_ratio(1,8));
    part_splat_field(w,f,2);
    let iso=part_ratio(1,8);
    let n=part_field_triangles(f,0,0,iso,19);
    ft_gt(n,40,"implicit surface");
    let out=alloc(n*80+8); store64(out+n*80,88);
    ft_eq(part_field_triangles(f,out,n,iso,19),n,"exact count");
    ft_eq(load64(out+n*80),88,"triangle guard");
    ft_ok(pc_closed(out,n),"watertight interpolated shell");
    let i=0; let inward=0;
    while i<n {
        let p=out+80*i;
        let x=load64(p); let y=load64(p+8); let z=load64(p+16);
        let u=load64(p+24); let v=load64(p+32); let t=load64(p+40);
        let a=load64(p+48); let b=load64(p+56); let c=load64(p+64);
        if x*(v*c-t*b)+y*(t*a-u*c)+z*(u*b-v*a)<=0 { inward=inward+1; }
        i=i+1;
    }
    ft_eq(inward,0,"outward winding and nondegenerate faces");
    let tree=mesh_build(out,n);
    ft_ok(tree,"renderer accepts implicit mesh");
    if tree {
        let hit=mesh_hit(tree,0,0,65536,0,0,-65536);
        ft_eq((hit>>32)&65535,19,"surface ray material");
        ft_gt(hit&4294967295,49152,"isosurface inside kernel h");
        ft_lt(hit&4294967295,57344,"isosurface beyond radius");
        syscall(11,tree,mesh_bytes(tree)+16*n,0,0,0,0);
    }
    store64(out+80,42);
    ft_eq(part_field_triangles(f,out,1,iso,19),-1,"short output refused");
    ft_eq(load64(out+80),42,"short output bounded");
    ft_eq(part_field_triangles(f,out,n,0,19),-1,"positive threshold required");
    syscall(11,out,n*80+8,0,0,0,0); part_field_close(f);
    return part_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("sampled volume and packed field") { pc_scalar(); }
    if ft_case("closed implicit liquid mesh and renderer") { pc_shell(); }
    return ft_summary();
}
