import "../../scripts/lib/build.flex";
import "../../libs/render/path/export.flex";
import "../../examples/orbit/damage.flex";
import "../../libs/cinema/cinema.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(hsa_open(),"HSA");
    let ctx=path_create("build/orbit/");let w=scene_new(128,12,8);
    let d=damage_new("build/orbit/",h_number(b_option(argc,argv,"--grid","64")));
    let t=h_number(b_option(argc,argv,"--time","1050"));let b=load64(d+16);
    h_assert(damage_advance(d,gas_min(t,600)),"advance before impact");
    h_assert(!coupled_ruptures(b) && !coupled_heat_j(b),"premature combustion");
    h_assert(damage_advance(d,t),"coupled motion");
    h_print(2,h_cat3("first rupture (ms) ",h_int(coupled_first(b)),"\n"));
    h_print(2,h_cat3("ruptures ",h_int(coupled_ruptures(b)),"\n"));
    h_print(2,h_cat3("heat returned to shell (J) ",h_int(coupled_heat_j(b)),"\n"));
    h_print(2,h_cat3("probe sum ",h_int(coupled_glow(b)),"\n"));
    h_print(2,h_cat3("melted ",h_int(fem_melts(load64(b))),"\n"));
    if t>=1000 {h_assert(coupled_ruptures(b)>0 && coupled_first(b)>600 && coupled_heat_j(b)>0,"no thermal feedback");}
    let steel=scene_material(w,sc_rgb(2280,2450,2670),2560,1500,0);
    scene_finish(w,steel,4,4*65536);
    let heat=scene_material(w,sc_rgb(4096,1380,350),0,1000,22900);
    damage_put(w,d,0,0,0,65536,steel,heat);
    scene_environment(w,0,sc_rgb(23,43,91));
    scene_sun(w,4,6,3,sc_rgb(2700,3400,4096),6260,2100);
    cine_look(w,106000,23200,316000,0,0,0,0,30500,0,0);
    let rgba=alloc(880*400*4);
    path_render(ctx,w,880,400,6,1,1,4096,rgba);
    h_assert(path_png(b_option(argc,argv,"--capture","build/orbit/impact.png"),rgba,880,400),"impact png");
    damage_close(d);scene_drop(w);path_destroy(ctx);hsa_close();return 0;
}
