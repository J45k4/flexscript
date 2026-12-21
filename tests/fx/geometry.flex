import "../../libs/fx/geometry.flex";
import "../../scripts/lib/build.flex";

fn geom_xyz(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn geom_at(data,i,offset) {return render_load_f32(data+i*36+offset,1000);}
fn main(argc,argv) {
    let bytes=fx_geometry_bytes(6);let mem=alloc(bytes+8);store64(mem+bytes,12345);
    h_assert(!fx_geometry_bytes(0) && !fx_geometry_init(mem,471),"reject short batch");
    let b=fx_geometry_init(mem,bytes);let d=fx_geometry_data(b);
    let r=geom_xyz(alloc(24),1000000,0,0);
    let up=geom_xyz(alloc(24),0,1000000,0);
    let normal=geom_xyz(alloc(24),0,0,1000000);
    let p=geom_xyz(alloc(144),0,0,0);
    geom_xyz(p+48,1000,0,0);geom_xyz(p+96,1000,1000,0);
    h_assert(fx_beam(b,p,p+48,normal,200,0xff123456)==1,"beam");
    h_assert(geom_at(d,0,4)==-100 && geom_at(d,2,4)==100 && geom_at(d,2,0)==1000,"beam extent");
    h_assert(gui__u32(d+32)==0xff123456 && geom_at(d,2,24)==1000,"packed color and UV");
    h_assert(fx_trail(b,p,3,48,normal,400,7)==2,"trail");
    h_assert(geom_at(d,6,4)==0 && geom_at(d,14,0)==800,"taper");
    h_assert(geom_at(d,7,0)==geom_at(d,12,0) && geom_at(d,7,4)==geom_at(d,12,4),"shared joint");
    h_assert(!fx_shockwave(b,p,r,up,1000,50,5,10,4,0) && fx_geometry_count(b)==18,"atomic capacity");
    h_assert(fx_decal(b,p,r,up,400,200,3,1) && geom_at(d,18,8)==3 && geom_at(d,18,20)==1000,"surface bias and normal");
    store64(p+24,200);store64(p+72,0);store64(p+120,400);store64(p+128,42);
    h_assert(fx_billboards(b,p,3,48,r,up)==2 && gui__u32(d+30*36+32)==42,"strided particles");
    h_assert(!fx_billboards(b,p,3,48,r,up) && fx_geometry_count(b)==36 && load64(mem+bytes)==12345,"capacity guard");
    fx_geometry_reset(b);
    h_assert(!fx_beam(b,p,p,normal,200,1) && !fx_decal(b,p,r,r,2,2,0,1),"degenerate inputs");
    h_assert(fx_shockwave(b,p,r,up,1000,50,5,10,4,0)==4,"live wave");
    h_assert(geom_at(d,0,0)==500 && geom_at(d,5,0)==450 && geom_at(d,1,4)==500,"wave radius and thickness");
    h_assert(geom_at(d,19,0)==500 && geom_at(d,19,24)==1000,"closed UV seam");
    h_assert(!fx_shockwave(b,p,r,up,1000,50,10,10,4,0),"expired wave");
    fx_geometry_reset(b);
    let sim=fx_sim_new(10);let asset=fx_asset_new();
    h_assert(fx_sim_step(sim,asset,100)==8 && fx_sim_billboards(b,sim,r,up)==6,"CPU simulation batch");
    h_assert(gui__u32(d+32)==0xffffac42 && load64(mem+bytes)==12345,"simulation alpha and bounds");
    h_print(1,"FX geometry checks passed\n");return 0;
}
