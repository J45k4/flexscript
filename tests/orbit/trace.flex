import "../../libs/render/path/host.flex";
fn main() {
    h_assert(hsa_open(),"HSA");
    let w=scene_new(8,2,2);
    let mat=scene_material(w,sc_rgb(4096,4096,4096),0,100,0);
    let triangle=alloc(160);
    sc_v(triangle,-65536,-65536,0);sc_v(triangle+24,65536,-65536,0);sc_v(triangle+48,0,65536,0);store64(triangle+72,mat);
    let m=path_mesh(triangle,1,0);h_assert(m,"mesh");
    scene_sphere(w,mat,0,0,0,65536);
    scene_box(w,mat,3*65536,0,0,65536,65536,65536);
    scene_instance(w,m,0,-3*65536,0,65536,32768);
    scene_cylinder(w,mat,6*65536,0,0,65536,65536);
    let ctx=alloc(16);let gpu=path_upload(ctx,w);
    let mod=film_program("build/orbit/","trace");
    let p=alloc(64*160);let k=0;
    while k<64 {
        let r=p+k*160;
        sc_v(r,(k%5-1)*3*65536,0,6*65536);sc_v(r+24,0,0,-65536);store64(r+48,1);
        k=k+1;
    }
    let buf=film_upload(p,64*160);let args=alloc(64);store64(args+16,gpu);film_dispatch(mod,64,buf,0,args);
    film_check(hsa_download(p,buf,64*160));
    k=0;
    while k<64 {
        let r=p+k*160;let distance=load64(r+72)&4294967295;
        if k<5 {h_print(2,h_cat3("distance ",h_int(distance),"\n"));}
        if k%5==4 {h_assert(!distance,"miss");}
        else {h_assert(sc_abs(distance-327680)<5,"hit depth");}
        k=k+1;
    }
    // A very near triangle and a second opaque one share the same tree.
    // Skip the first one within the bias, still hit the one behind it.
    scene_reset(w);scene_material(w,1,0,100,0);
    sc_words(triangle+80,triangle,80);k=0;
    while k<72 {store64(triangle+k+16,-4);store64(triangle+k+96,-65536);k=k+24;}
    let pair=path_mesh(triangle,2,0);
    h_assert(pair && scene_instance(w,pair,0,0,0,0,65536),"two layers");
    gpu=path_upload(ctx,w);store64(args+16,gpu);k=0;
    while k<64 {
        let r=p+k*160;
        sc_v(r,0,0,0);sc_v(r+24,0,0,-65536);store64(r+48,1);
        k=k+1;
    }
    film_check(hsa_upload(buf,p,64*160));film_dispatch(mod,64,buf,0,args);
    film_check(hsa_download(p,buf,64*160));
    h_assert(sc_abs((load64(p+72)&4294967295)-65536)<=1 && (load64(p+72)>>48)==1,"mesh self-hit");
    let shadow=film_program("build/orbit/","shadow");
    let rays=alloc(64*64);k=0;
    while k<64 {
        let r=rays+k*64;sc_v(r,0,0,0);sc_v(r+24,0,0,-65536);
        store64(r+48,65536-25+50*(k%2));store64(r+56,123);
        store64(p+k*160+56,0);k=k+1;
    }
    let segments=film_upload(rays,64*64);
    film_check(hsa_upload(buf,p,64*160));film_dispatch(shadow,64,segments,buf,args);
    film_check(hsa_download(p,buf,64*160));k=0;
    while k<64 {
        h_assert(load64(p+k*160+56)==123*(1-k%2),"finite shadow segment");k=k+1;
    }
    film_check(hsa_free(segments));hsa_unload_module(shadow);path_mesh_drop(pair);
    path_mesh_drop(m);film_check(hsa_free(buf));film_check(hsa_free(gpu));hsa_unload_module(mod);
    syscall(11,rays,64*64,0,0,0,0);syscall(11,p,64*160,0,0,0,0);
    syscall(11,args,64,0,0,0,0);syscall(11,ctx,16,0,0,0,0);syscall(11,triangle,160,0,0,0,0);
    scene_drop(w);hsa_close();return 0;
}
