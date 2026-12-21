import "../../../scripts/lib/build.flex";
import "../../../libs/render/rdna_film/device.flex";
import "camera.flex";
import "fracture.flex";
import "model.flex";
import "output.flex";
import "../../../libs/render/rdna_film/present.flex";

fn film_curve() {
    let p=alloc(65536);let i=0;
    while i<65536 {
        let a=i*(251*i+3*4096);
        let b=i*(243*i+59*4096)+14*4096*4096;
        let v=3+isqrt_host(62000*a/b);if v>255 {v=255;}
        store8(p+i,v);i=i+1;
    }
    return film_upload(p,65536);
}
fn native_film(argc,argv,cutMode) {
    h_environment(argc,argv);
    let w=h_number(b_option(argc,argv,"--width","1280"));let h=h_number(b_option(argc,argv,"--height","536"));
    let start=h_number(b_option(argc,argv,"--time","0"));
    let capture=b_option(argc,argv,"--capture",0);
    let sequence=b_option(argc,argv,"--sequence",0);
    let frames=h_number(b_option(argc,argv,"--frames","0"));
    let live=h_number(b_option(argc,argv,"--preview","0"));
    if !frames {if capture || sequence {frames=1;}else {live=1;}}
    if !live && !capture && !sequence {
        h_assert(syscall(16,1,0x5401,h_take(64),0,0,0)!=0,"redirect raw RGBA to a file or pipe");
    }
    let samples=h_number(b_option(argc,argv,"--samples","1"));
    let dir=b_option(argc,argv,"--kernels","build/native-film/");
    let map=b_option(argc,argv,"--lightmap","build/droplet/rdna/light.rgba");
    h_assert(w>=64 && h>=64 && w<=4096 && h<=2160 && w*h%64==0,"dimensions require a multiple of 64 pixels");
    h_assert(samples>=1 && samples<=16 && frames<=2880 && start<120000,"invalid timeline");
    if !hsa_open() {h_die(hsa_error());}
    h_assert(h_equal(hsa_device_name(),"gfx1201"),"native film requires gfx1201");
    let sky=film_program(dir,"sky");let fleet=film_program(dir,"fleet");let blast=film_program(dir,"blast");
    let shards=film_program(dir,"shards");
    let probe=film_program(dir,"probe");let chrome=film_program(dir,"chrome");let cut=film_program(dir,"breach");
    let integrate=film_program(dir,"accumulate");let bloom=film_program(dir,"bloom");let finish=film_program(dir,"finish");
    let atlas=h_read(map);h_assert(h_file_size==33554432,"expected 4096 x 2048 RGBA8 atlas");
    let light=film_upload(atlas,h_file_size);
    let model=shell_model();let curve=film_curve();let pixels=w*h;
    let hdr=film_memory(pixels*8);let bg=film_memory(pixels*8);let hit=film_memory(pixels*8);
    let sum=film_memory(pixels*8);let rgb=hsa_alloc_host(pixels*4);h_assert(rgb,"HSA output allocation");
    let low=((w+7)/8)*((h+7)/8);let halo=film_memory((low+64)*8);
    let pieces=h_read(h_cat(dir,"hull.bin"));
    h_assert(h_file_size==1728*8+391*1728*40,"invalid structural cache size");
    let projected=alloc(16384*64);let plates=film_memory(16384*64);
    let route=alloc(80040);native_route(route);
    let cam=alloc(71168);let camera=film_memory(71168);
    h_copy(cam+64256,pieces,864*8);
    film_check(hsa_upload(camera,cam,71168));let param=alloc(64);let gp=film_memory(64);
    let events=alloc(2048*48);let ev=film_memory(2048*48);
    let size=((w+31)/32)*((h+31)/32)*520;let tiles=alloc(size);let lists=film_memory(size);
    let args=alloc(64);store64(args,w);store64(args+8,h);
    let k=0;
    while k<6 {
        store64(cam+112+16*k,1259*cosine(k*1047198)/65536);
        store64(cam+120+16*k,1259*sine(k*1047198)/65536);
        k=k+1;
    }
    let win=0;let startClock=0;
    if live {win=film_window(rgb,w,h);startClock=film_ticks(win);}
    let i=0;
    while !frames || i<frames {
        let ms=start+i*1000/24;
        if live {ms=start+film_ticks(win)-startClock;}
        let edit=ms%75000;
        if cutMode==2 {ms=ignition_time(edit);}
        else if cutMode==1 {ms=short_time(ms%24000);}
        else {ms=ms%120000;}
        let j=0;
        while j<samples {
            let offset=j*1000/(48*samples);
            let t=ms+offset;
            if cutMode==2 {t=ignition_time((edit+offset)%75000);}
            store64(args+16,t);
            if t>=34000 && t<48000 {
                store64(args+24,cutMode);
                film_dispatch(cut,pixels,0,hdr,args);
            }else {
                let macro=(t>=9000 && t<29000) || (t>=80000 && t<92000);
                horizon_pose(param,t);film_check(hsa_upload(gp,param,64));store64(args+24,gp);
                film_dispatch(sky,pixels,0,bg,args);
                camera_pose(cam,t);flash_lights(cam,route,t);film_check(hsa_upload(camera,cam,64256));
                let pass=0;
                while pass<2 {
                    if pass==0 || t>=29000 {
                        let j2=0;while j2<size {store64(tiles+j2,0);j2=j2+520;}
                        let n=project_list(cam,route,events,tiles,w,h,t,pass);
                        film_check(hsa_upload(ev,events,n*48));film_check(hsa_upload(lists,tiles,size));
                        store64(args+24,ev);store64(args+32,hit);store64(args+40,lists);store64(args+48,camera);store64(args+56,light);
                        if !pass {film_dispatch(fleet,pixels,bg,hdr,args);}
                        else if n {
                            film_dispatch(blast,pixels,hdr,hdr,args);
                            if t>=48000 {
                                j2=0;while j2<size {store64(tiles+j2,0);j2=j2+520;}
                                let m=project_fragments(cam,pieces,events,n,projected,tiles,w,h);
                                if m {
                                    film_check(hsa_upload(plates,projected,m*64));film_check(hsa_upload(lists,tiles,size));
                                    store64(args+24,plates);film_dispatch(shards,pixels,hdr,hdr,args);
                                }
                            }
                        }
                    }
                    pass=pass+1;
                }
                if macro {
                    if cutMode==2 {ignition_pose(param,t,edit+offset);}
                    else {inspection_pose(param,t);}
                    film_check(hsa_upload(gp,param,64));store64(args+24,gp);
                    store64(args+32,load64(model+8));film_dispatch(probe,pixels,load64(model),hit,args);
                    store64(args+32,hdr);film_dispatch(chrome,pixels,hit,bg,args);
                    let swap=bg;bg=hdr;hdr=swap;
                }
            }
            store64(args+24,j);film_dispatch(integrate,pixels,hdr,sum,args);
            j=j+1;
        }
        film_dispatch(bloom,low,sum,halo,args);
        let gain=4096;if ms>=48000 && ms<49700 {gain=1925+(ms-48000)*2171/1700;}
        store64(args+24,halo);store64(args+32,curve);store64(args+40,gain);
        film_dispatch(finish,pixels,sum,rgb,args);
        if capture {film_still(capture,rgb,w,h);}
        if sequence {film_ppm(sequence,i,rgb,w,h);}
        if live {if !film_present(win) {frames=i+1;}}
        else if !capture && !sequence {h_assert(h_write(1,rgb,pixels*4)==pixels*4,"writing raw RGBA frame");}
        i=i+1;
    }
    if win {film_window_close(win);}
    film_check(hsa_free(rgb));
    film_check(hsa_free(light));film_check(hsa_free(load64(model)));film_check(hsa_free(load64(model+8)));
    film_check(hsa_free(curve));film_check(hsa_free(hdr));film_check(hsa_free(bg));film_check(hsa_free(hit));
    film_check(hsa_free(sum));film_check(hsa_free(halo));film_check(hsa_free(camera));film_check(hsa_free(gp));
    film_check(hsa_free(ev));film_check(hsa_free(lists));
    film_check(hsa_free(plates));hsa_unload_module(shards);
    hsa_unload_module(sky);hsa_unload_module(fleet);hsa_unload_module(blast);
    hsa_unload_module(probe);hsa_unload_module(chrome);hsa_unload_module(cut);
    hsa_unload_module(integrate);hsa_unload_module(bloom);hsa_unload_module(finish);
    hsa_close();return 0;
}
