import "../../libs/render/rdna.flex";
import "capture.flex";
import "director-audio.flex";

// Width, height, samples, depth, denoise, exposure, scene detail, fps,
// shutter us, first output frame, count, additional light, spectral paths.
fn director_settings(argc,argv,q) {
    let preset=b_option(argc,argv,"--preset","hd");
    let w="1280";let h="720";let spp="6";let depth="2";let filter="2";let detail="1";
    if h_equal(preset,"draft") {w="640";h="360";spp="2";depth="1";filter="1";detail="0";}
    else if h_equal(preset,"film") {w="1920";h="1080";spp="12";depth="3";filter="3";detail="2";}
    else if h_equal(preset,"4k") {w="3840";h="2160";spp="32";depth="4";filter="3";detail="2";}
    else if !h_equal(preset,"hd") {return 0;}
    let width=orb_arg(argc,argv,"--width",w);let height=orb_arg(argc,argv,"--height",h);
    let samples=orb_arg(argc,argv,"--samples",spp);let bounces=orb_arg(argc,argv,"--depth",depth);
    let denoise=orb_arg(argc,argv,"--denoise",filter);let gain=orb_arg(argc,argv,"--exposure","4096");
    let detail_level=orb_arg(argc,argv,"--quality",detail);let fps=orb_arg(argc,argv,"--fps","24");
    let angle=orb_arg(argc,argv,"--shutter","180");let start=orb_arg(argc,argv,"--start","0");
    let spectral=orb_flag(argc,argv,"--spectral");
    if !width || !height || width>8192 || height>8192 || width*height>16777216 || ((width|height)&1) ||
       !samples || samples>4096 || bounces>32 || denoise>5 || gain>1048576 || detail_level>2 ||
       !fps || fps>120 || angle>360 || (spectral && samples%16) {return 0;}
    if orb_flag(argc,argv,"--variance") {denoise=RDNA_VARIANCE;}
    let count=(director_end(q)*fps+999)/1000;if start>=count {return 0;}
    let frames=orb_arg(argc,argv,"--frames",h_int(count-start));
    if !frames || frames>count-start {return 0;}
    let p=h_take(104);
    sc_v(p,width,height,samples);sc_v(p+24,bounces,denoise,gain);
    sc_v(p+48,detail_level,fps,cine_shutter_us(fps,1,angle*1000));
    sc_v(p+72,start,frames,!orb_flag(argc,argv,"--no-lighting"));store64(p+96,spectral);return p;
}

// Keep the original suns and planet. A cool edge light in the station
// frame picks out the hull contours. The warm bounce from each passing
// gate builds and decays with distance, independent of the camera cut.
fn director_lights(w,s,ship) {
    let root=s+128;let axis=root+64;let z=load64(s+16)/120;
    let distance=3200;let j=0;
    while j<PILOT_GATES {
        distance=gas_min(distance,sc_abs(z-load64(pilot_gate(s,j)+16)));j=j+1;
    }
    let bounce=4096-(pilot_ease(distance,3200)>>4);
    let x=load64(ship+40);let y=load64(ship+48);let d=load64(ship+56);
    let dx=mm(1230);let dy=mm(830);let dz=mm(-620);
    let hue=sc_rgb(1730+(bounce*2090>>12),2740-(bounce*365>>12),4096-(bounce*2510>>12));
    return scene_bulb(w,x+sc_axis(axis,dx,dy,dz),y+sc_axis(axis+8,dx,dy,dz),
        d+sc_axis(axis+16,dx,dy,dz),hue,4270+bounce,0) && scene_glare(w,610);
}
// The game orbit lens is a close-up. Leave room for the banked wing on
// the film gate, and for both wings on narrow exports. Adjust the iris
// with the focal length to preserve the rig's f-number.
fn director_optics(cam,rig,width,height) {
    let scale=gas_min(65536,width*49152/height);
    if rig==2 {scale=scale*11/16;}
    store64(cam+96,gas_max(1,load64(cam+96)*scale>>16));
    store64(cam+112,load64(cam+112)*scale>>16);return cam;
}
fn director_world(q,cut,run,show,w,s,prev,p,us,period) {
    // Both samples belong to the same shot, even across a jump or retry.
    // Re-evaluate the simulation, optics and lighting at each shutter time.
    let now=director_local_us(run,cine_source_us(q,cut,us));
    let old=director_local_us(run,cine_source_us(q,cut,us-period));
    let take=load64(run+24);
    let t=pilot_take_sample(s,take,now);let last=pilot_take_sample(prev,take,old);
    let ship=pilot_scene_at(s,show,w,load64(p+48),prev,t,last,cine_shot(cut));
    director_optics(w,cine_shot(cut),load64(p),load64(p+8));
    director_optics(w+128,cine_shot(cut),load64(p),load64(p+8));
    if load64(p+96) {scene_spectral(w,1);}
    return ship && (!load64(p+88) || director_lights(w,s,ship));
}
fn director_picture(src,q,device,show,w,s,prev,p,frame,movie,rgba) {
    let width=load64(p);let height=load64(p+8);let samples=load64(p+16);
    let fps=load64(p+56);let shutter=load64(p+64);
    let center=cine_frame_us(frame,fps,1);let period=center-cine_frame_us(frame-1,fps,1);
    let cut=cine_find_cut_us(q,center);if !cut {return 0;}
    let run=director_cut_run(src,cut);
    if !rdna_begin(device,width,height,0) {return 0;}
    let j=0;
    while j<samples {
        let world=0;
        if !j || shutter {
            let us=cine_sample_us(center,shutter,j,samples);
            if !director_world(q,cut,run,show,w,s,prev,p,us,period) {return 0;}
            world=w;
        }
        if !rdna_sample(device,world) {return 0;}
        j=j+1;
    }
    let pixels=rgba;let target=orb_record_target(movie);
    if orb_record_hdr(movie) {
        if target {pixels=rdna_resolve_linear_into(device,0,cut,4096,target,width*height*8);}
        else {pixels=rdna_resolve_linear_surface(device,0,cut,4096);}
    }else if rgba {
        if !rdna_resolve(device,rgba,0,8,0,cut,4096) {return 0;}
    }else {
        if target {pixels=rdna_resolve_into(device,0,cut,4096,target,width*height*4);}
        else {pixels=rdna_resolve_surface(device,0,cut,4096);}
    }
    return pixels && orb_record_picture(movie,pixels,!rgba);
}
fn director_record(argc,argv,src,q,p,path,dir) {
    let args=h_vec();let i=0;
    while i<argc {h_add(args,load64(argv+8*i));i=i+1;}
    let fd= -1;
    if !orb_flag(argc,argv,"--silent") && !orb_flag(argc,argv,"--audio") {
        fd=director_sound(src,q,load64(p+56),load64(p+72),load64(p+80));
        if fd<0 {return 0;}
        h_add(args,"--audio");h_add(args,h_cat("/proc/self/fd/",h_int(fd)));
    }
    // The movie has a known frame count. Use the same native asynchronous
    // export as gameplay, including direct device targets when available.
    let movie=orb_record_open(h_count(args),args+8,dir,path,load64(p),load64(p+8),
        load64(p+56),1,load64(p+80),1,1);
    h_close(fd);return movie;
}
fn director_render(argc,argv,src,q,p,path) {
    let dir=b_option(argc,argv,"--kernels","build/orbit/");
    h_assert(hsa_open() && h_equal(hsa_device_name(),"gfx1201"),"director requires RDNA4 gfx1201");
    let s=pilot_create();let prev=pilot_create();
    h_assert(pilot_impact_args(s,argc,argv,0),"director impact cache or grid");
    let device=rdna_create(dir,RDNA_FILM);let w=orbit_world();
    h_assert(device && w && rdna_quality(device,load64(p+16),load64(p+24),load64(p+32),load64(p+40)),
        "director path settings");
    let show=orbit_new(dir,load64(p+48),32);
    let bytes=load64(p)*load64(p+8)*4;let rgba=0;
    let movie=director_record(argc,argv,src,q,p,path,dir);
    h_assert(movie,"director recording options, sound, codec or destination");
    if !orb_record_device(movie) {rgba=alloc(bytes);if rgba<=0 {orb_record_abort(movie);h_die("director frame buffer");}}
    let i=0;let start=net_now();let frames=load64(p+80);let ok=1;
    h_print(2,h_cat3("Path tracing ",h_int(load64(p)),h_cat3("x",h_int(load64(p+8)),
        h_cat3("  samples ",h_int(load64(p+16)),"\n"))));
    while ok && i<frames {
        let mark=h_mark();
        ok=director_picture(src,q,device,show,w,s,prev,p,i+load64(p+72),movie,rgba);i=i+1;
        if i%load64(p+56)==0 || i==frames {
            h_print(2,h_cat3("Director frame ",h_int(i),h_cat3(" / ",h_int(frames),"\n")));
        }
        h_reset(mark);
    }
    if ok {ok=orb_record_close(movie);}else {orb_record_abort(movie);}
    if rgba {syscall(11,rgba,bytes,0,0,0,0);}
    orbit_close(show);scene_drop(w);rdna_destroy(device);pilot_close(s);pilot_close(prev);
    if ok {
        h_print(2,h_cat3("Saved ",path,h_cat3(" in ",h_int(net_now()-start)," ms\n")));
    }
    return ok;
}
