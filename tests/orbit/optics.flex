import "../../scripts/lib/build.flex";
import "../../libs/render/path/export.flex";
import "../../libs/cinema/cinema.flex";
fn optics_camera(w) {
    h_assert(cine_look(w,0,0,5*65536,0,0,0,0,248000,0,0),"optical bench");
    return 0;
}
fn optics_mean(c,w,tmp,samples,depth) {
    let n=67*33;
    path_render(c,w,67,33,samples,depth,0,4096,tmp+n*8);
    film_check(hsa_download(tmp,load64(c+48),n*8));
    let i=0;let r=0;let g=0;let b=0;
    while i<n {
        let v=load64(tmp+i*8);r=r+(v&65535);g=g+((v>>16)&65535);b=b+(v>>32);i=i+1;
    }
    return sc_rgb(r/n,g/n,b/n);
}
fn optics_walk(c,w,tmp,mean,albedo) {
    scene_reset(w);scene_environment(w,0,sc_rgb(4096,4096,4096));
    let m=scene_material(w,albedo,0,0,0);
    h_assert(scene_subsurface(w,m,mean,4096),"walk setup");
    h_assert(scene_box(w,m,0,0,0,655360,655360,6554),"slab");
    return optics_mean(c,w,tmp,32,3)&65535;
}
fn optics_run(dir) {
    h_assert(hsa_open(),"HSA");let c=path_create(dir);
    let w=scene_new(8,8,2);optics_camera(w);
    let tmp=alloc(67*33*16);
    scene_environment(w,0,sc_rgb(183,1252,3450));scene_spectral(w,1);
    let samples=16;
    while samples<=128 {
        let neutral=optics_mean(c,w,tmp,samples,0);
        h_assert(sc_abs((neutral&65535)-183)<=2 && sc_abs(((neutral>>16)&65535)-1252)<=2 && sc_abs((neutral>>32)-3450)<=2,"CIE reconstruction");
        let i=0;
        while i<67*33 {h_assert(load64(tmp+i*8)==neutral,"band stratification");i=i+1;}
        let cycle=0;if !(samples%32) {cycle=32;if !(samples%64) {cycle=64;}}
        h_assert(load64(c+816)==cycle,"largest complete spectral cycle");
        samples=samples+16;
    }
    // Straight through a 20 cm absorbing slab at normal incidence. The
    // unscattered fraction is exp(-2) within integration and sampling error.
    let ballistic=optics_walk(c,w,tmp,6554,0);
    let less=optics_walk(c,w,tmp,13107,0);
    let wax=optics_walk(c,w,tmp,6554,sc_rgb(3980,3700,2300));
    h_print(2,h_cat3("slab transmission Q12 ",h_int(ballistic),h_cat3(" ",h_int(less),h_cat3(" ",h_int(wax),"\n"))));
    h_assert(ballistic>505 && ballistic<600 && less>1420 && less<1590,"Beer-Lambert transmission");
    h_assert(wax>3200 && wax<=4100,"multiple internal scattering");
    scene_reset(w);optics_camera(w);
    let m=scene_material(w,sc_rgb(4070,4020,3880),0,100,0);
    h_assert(scene_glass(w,m,4096,6210) && scene_dispersion(w,m,970),"Cauchy setup");
    h_assert(scene_sphere(w,m,0,0,0,22000),"test lens");
    scene_environment(w,0,sc_rgb(3900,3910,3900));
    let dark=scene_material(w,sc_rgb(0,0,0),0,4096,0);
    scene_box(w,dark,82000,0,-174000,82000,200000,1200);
    let col=optics_mean(c,w,tmp,64,5);
    h_assert((col&65535)>500 && (col&65535)<3800,"refractive interface");
    h_assert(load64(w+800) && (col&65535)!=((col>>16)&65535),"wavelength setup");
    syscall(11,tmp,67*33*16,0,0,0,0);
    scene_drop(w);path_destroy(c);hsa_close();return 0;
}
fn main(argc,argv) {h_environment(argc,argv);return optics_run(b_option(argc,argv,"--kernels","build/orbit/"));}
