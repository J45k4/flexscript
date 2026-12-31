// Device-independent checks run in the default suite. Only --rays requires
// a physical Vulkan GPU with acceleration structures and ray queries.
fn ray_bundle() {
    let source=h_read("libs/engine/rays.comp");
    check_engine(render__crc32(source,h_file_size)==en_ray_source_crc,"regenerate the ray shaders after editing rays.comp");
    let raw=en_ray_unpack();
    check_engine(raw && render__crc32(raw,en_ray_raw_bytes)==en_ray_program_crc,"unpack the native ray programs");
    let p=raw;let end=p+en_ray_raw_bytes;let count=0;
    while p+8<=end {
        let n=load64(p);p=p+8;
        check_engine(n>=20 && n<=end-p && !(n&3) && vk_get_u32(p)==0x07230203,"valid SPIR-V module boundary");
        p=p+n;count=count+1;
    }
    check_engine(p==end && count==en_ray_passes+en_ray_film_passes && count==11,"complete ray preview and film programs");
    en_release(raw,en_ray_raw_bytes);
    let e=engine_create(48,36,8,ENGINE_SOFTWARE);
    check_engine(e && !engine_preview_method(e) && !engine_preview_samples(e) && !engine_refining(e),"no image before submission");
    let node=engine_add(e,0,engine_box(e,500,500,500),engine_material(e,0xc1b793));frame(e);
    check_engine(engine_preview_method(e)==ENGINE_RASTERIZED && engine_preview_reason(e)==ENGINE_RAY_PINNED &&
                 !engine_refining(e) && !engine_stat(e,ENGINE_DISPATCHES) && engine_preview_samples(e)==1,
                 "explicit software stays on the rasterizer");
    check_engine(en_ray_compatible(e) && engine_flags(e,node,ENGINE_SELECTED) && !en_ray_compatible(e),
                 "selection requires the raster pass");
    engine_flags(e,node,0);engine_profile(e,ENGINE_FAST,16667);
    check_engine(!en_ray_compatible(e),"fixed fast profile remains raster");
    engine_profile(e,ENGINE_ADAPTIVE,16667);engine_interacting(e,1);
    check_engine(en_ray_compatible(e),"an adaptive camera drag preserves ray eligibility");
    engine_close(e);return 1;
}
fn ray_frame(e) {
    frame(e);
    check_engine(engine_preview_method(e)==ENGINE_RAY_TRACED && !engine_preview_reason(e) &&
                 !engine_stat(e,ENGINE_DRAW_CALLS) && !engine_stat(e,ENGINE_FALLBACKS),"automatic hardware preview");
    return 1;
}
fn ray_settle(e) {
    let i=engine_preview_samples(e);
    while engine_refining(e) {
        ray_frame(e);i=i+1;
        check_engine(engine_preview_samples(e)==i && i<=64 && engine_stat(e,ENGINE_DISPATCHES)==en_ray_passes &&
                     !engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
                     !engine_stat(e,ENGINE_AS_BUILDS) && !engine_stat(e,ENGINE_INSTANCE_BYTES),
                     "unchanged views only advance the lighting sequence");
    }
    check_engine(i==64,"bounded, converged preview");
    ray_frame(e);
    check_engine(!engine_stat(e,ENGINE_DISPATCHES) && !engine_stat(e,ENGINE_UPLOAD_BYTES) &&
                 !engine_stat(e,ENGINE_TRIANGLES) && engine_preview_samples(e)==64,"no work after convergence");
    return 1;
}
fn ray_shadows(e) {
    let top=canopy(e);ceiling_light(e);ray_frame(e);
    check_engine(engine_stat(e,ENGINE_AS_BUILDS)==4 && engine_stat(e,ENGINE_INSTANCES)==6 &&
                 engine_stat(e,ENGINE_TRIANGLES)==72 && engine_stat(e,ENGINE_DISPATCHES)==en_ray_passes,
                 "three shared mesh structures and one scene structure");
    let resident=engine_stat(e,ENGINE_RESIDENT_BYTES);let first=engine_buffer(160*90*4);
    en_copy(first,engine_rgba(e),160*90*4);
    check_engine(load8(first+3)==255 && engine_pick(e,80,59) && engine_focus_at(e,80,59)>0,
                 "preview is readable and the visible list still supports picking");
    ray_settle(e);
    check_engine(!en_equal(first,engine_rgba(e),160*90*4),"additional samples change stochastic lighting");
    let shade=load8(pixel(e,80,59));engine_flags(e,top,ENGINE_NO_SHADOW);ray_frame(e);
    check_engine(engine_preview_samples(e)==1 && engine_stat(e,ENGINE_AS_BUILDS)==1 &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES),"changing the ray mask only rebuilds the scene structure");
    ray_settle(e);
    check_engine(load8(pixel(e,80,59))>shade+60,"the canopy blocks real area-light rays to the floor");
    engine_flags(e,top,0);ray_frame(e);
    check_engine(en_equal(first,engine_rgba(e),160*90*4),"a lighting edit discards old samples and restarts deterministically");
    engine_tint(e,top,0x24b91a);ray_frame(e);
    check_engine(engine_preview_samples(e)==1 && !engine_stat(e,ENGINE_AS_BUILDS) &&
                 engine_stat(e,ENGINE_INSTANCE_BYTES)==64 && !engine_stat(e,ENGINE_TRANSFORMS),
                 "one tint uploads one material record without touching acceleration");
    engine_position(e,top,0,970,0);ray_frame(e);
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==1 && engine_stat(e,ENGINE_INSTANCE_BYTES)==64 &&
                 engine_stat(e,ENGINE_AS_BUILDS)==1 && engine_stat(e,ENGINE_RESIDENT_BYTES)==resident,
                 "a rigid edit reuses the geometry, material and storage");
    let c=load64(e+17168);
    engine_interacting(e,1);
    engine_camera(e,30,1670,4370,0,350,0,3600000,30,20000);ray_frame(e);
    check_engine(!engine_refining(e) && engine_preview_samples(e)==1 && vk_get_u32(c+704+228)==1 &&
                 !engine_stat(e,ENGINE_TRANSFORMS),"camera motion reprojects history from the same world");
    ray_frame(e);check_engine(!engine_stat(e,ENGINE_DISPATCHES),"a held drag does not refine");
    let fps=engine_fps_create(e);
    check_engine(engine_fps_input(fps,9,16,-5,16667) && engine_fps_moving(fps),"sample first-person motion");
    ray_frame(e);
    check_engine(vk_get_u32(c+704+228)==1 && !engine_stat(e,ENGINE_AS_BUILDS) &&
                 !engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
                 "first-person motion reuses acceleration, lighting history and geometry");
    engine_interacting(e,0);ray_frame(e);
    check_engine(engine_preview_samples(e)==2 && engine_refining(e),"refinement resumes automatically");
    check_engine(engine_expose(e,first,1,0,0,0) && engine_photo_method(e)==ENGINE_RAY_TRACED &&
                 en_equal(first,engine_rgba(e),160*90*4),"a one-frame exposure identifies its actual preview method");
    engine_buffer_free(first,160*90*4);
    engine_resize(e,173,99);ray_frame(e);
    check_engine(engine_preview_samples(e)==1 && !engine_stat(e,ENGINE_GEOMETRY_BYTES) && !engine_stat(e,ENGINE_AS_BUILDS) &&
                 load8(pixel(e,172,98)+3)==255,"resize the histories and cover partial workgroups");
    engine_resize(e,160,90);ray_frame(e);
    check_engine(engine_stat(e,ENGINE_RESIDENT_BYTES)==resident,"resize retires its previous working set");
    let player=engine_group(e,0);
    check_engine(engine_position(e,player,0,0,4370) && engine_fps_attach(fps,player,1670) &&
                 engine_fps_angles(fps,0,-17000),"attach a camera rig on Vulkan");
    ray_frame(e);
    engine_position(e,player,30,0,4370);ray_frame(e);
    check_engine(vk_get_u32(load64(e+17168)+704+228)==1 && engine_stat(e,ENGINE_TRANSFORMS)==1 &&
                 !engine_stat(e,ENGINE_AS_BUILDS) && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
                 "moving an empty player rig keeps the lighting history and acceleration structures");
    return 1;
}
fn ray_slots(e) {
    engine_profile(e,ENGINE_FULL,16667);
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,64,1000);
    let box=engine_box(e,1200,1200,30);let paint=engine_surface(e,0xffffff,255,0,1000,0);
    let center=engine_add(e,0,box,paint);let side=engine_add(e,0,box,paint);
    engine_position(e,side,3400,0,0);engine_tint(e,center,0xd02212);ray_frame(e);
    let p=pixel(e,160,90);
    check_engine(load8(p)>load8(p+1)+80 && engine_pick(e,160,90)==center,"emissive red front face");
    engine_flags(e,side,ENGINE_HIDDEN);engine_tint(e,center,0x12d022);ray_frame(e);p=pixel(e,160,90);
    check_engine(load8(p+1)>load8(p)+80,"repacked instance keeps its material address");
    engine_flags(e,side,0);engine_tint(e,center,0xd02212);ray_frame(e);p=pixel(e,160,90);
    check_engine(load8(p)>load8(p+1)+80,"returning to a previous ordinal restores the correct material");
    engine_remove(e,center);let next=engine_add(e,0,box,paint);engine_tint(e,next,0x2212d0);ray_frame(e);p=pixel(e,160,90);
    check_engine(next!=center && engine_pick(e,160,90)==next && load8(p+2)>load8(p)+80,
                 "reused node slots start a new lighting history");
    // Make a previously unused map visible, then test both ends of alpha
    // cutout with hardware non-opaque candidates, including the first pixel.
    let bytes=engine_buffer(4);vk_u32(bytes,0x00ffffff);
    let map=engine_texture(e,bytes,1,1);engine_buffer_free(bytes,4);
    let hole=engine_cutout(e,engine_surface(e,0xffffff,255,map,1000,0),128);
    check_engine(hole && engine_set_material(e,next,hole),"make cutout");ray_frame(e);
    check_engine(engine_stat(e,ENGINE_TEXTURE_BYTES)==12 && !engine_pick(e,160,90) &&
                 load8(pixel(e,160,90)+2)<90,"alpha cutout transmits camera rays and picking");
    engine_set_material(e,next,paint);ray_frame(e);
    check_engine(!engine_stat(e,ENGINE_TEXTURE_BYTES) && load8(pixel(e,160,90)+2)>150,"opaque instance after cutout");
    engine_flags(e,side,ENGINE_HIDDEN);
    engine_flags(e,next,ENGINE_SELECTED);frame(e);
    check_engine(engine_preview_method(e)==ENGINE_RASTERIZED && engine_preview_reason(e)==ENGINE_RAY_FEATURES &&
                 !engine_refining(e) && engine_stat(e,ENGINE_DRAW_CALLS),"preserve the selection pass");
    engine_flags(e,next,0);ray_frame(e);
    check_engine(engine_preview_samples(e)==1,"resume tracing after selection");
    engine_limits(e,0,0,2000000,30);frame(e);
    check_engine(engine_preview_method(e)==ENGINE_RASTERIZED && engine_preview_reason(e)==ENGINE_RAY_MEMORY &&
                 engine_stat(e,ENGINE_GPU_BYTES)<=2000000 && !load64(e+17168),"drop ray allocations when storage is constrained");
    frame(e);check_engine(!engine_stat(e,ENGINE_UPLOAD_BYTES),"a rejected budget does not repeatedly rebuild the scene");
    engine_limits(e,0,0,0,30);ray_frame(e);
    check_engine(engine_recover(e) && engine_alive(e,next) && !engine_preview_method(e),"recover the device from retained assets");
    ray_frame(e);check_engine(engine_preview_samples(e)==1 && engine_stat(e,ENGINE_GEOMETRY_BYTES),"recovery recreates geometry");
    return 1;
}
// A red emitter above the frustum can only colour the centre pixel by
// reflecting off the floor. Editing it must invalidate the old reflection.
fn ray_reflections() {
    let e=engine_create(96,64,8,ENGINE_AUTO);check_engine(e,"create mirror scene");
    let floor=engine_add(e,0,engine_box(e,6000,100,7000),engine_material(e,0xffffff));
    let lamp=engine_add(e,0,engine_box(e,1000,800,200),engine_surface(e,0xff0804,255,0,1000,0));
    check_engine(engine_position(e,floor,0,-50,0) && engine_position(e,lamp,0,1500,-3000) &&
                 engine_reflector(e,floor,50,1000) && engine_sun(e,1,1,1,0,0) &&
                 engine_camera(e,0,1500,3000,0,0,0,4000000,10,20000),"set up offscreen reflection");
    ray_frame(e);
    let p=pixel(e,48,32);
    check_engine(!engine_visible(e,lamp) && engine_pick(e,48,32)==floor && load8(p)>180 &&
                 load8(p+2)<40,"secondary rays reach geometry outside the view");
    ray_frame(e);engine_timing(e,100000);engine_timing(e,100000);engine_timing(e,100000);ray_frame(e);
    check_engine(engine_quality(e)==ENGINE_FULL && engine_preview_samples(e)==3,
                 "slow idle samples do not reset the resolution and history");
    engine_tint(e,lamp,0x0408ff);ray_frame(e);p=pixel(e,48,32);
    check_engine(load8(p)<40 && load8(p+2)>180 && engine_preview_samples(e)==1 &&
                 !engine_stat(e,ENGINE_AS_BUILDS) && engine_stat(e,ENGINE_INSTANCE_BYTES)==64,
                 "an invisible emitter changes the reflection immediately");
    let photo=engine_buffer(96*64*4);p=photo+(32*96+48)*4;
    check_engine(photo && engine_expose(e,photo,8,0,0,0) && engine_photo_method(e)==ENGINE_PATH_TRACED &&
                 load8(p)<40 && load8(p+2)>180,"the film includes the reflected light source");
    engine_buffer_free(photo,96*64*4);engine_flags(e,lamp,ENGINE_HIDDEN);ray_frame(e);p=pixel(e,48,32);
    check_engine(!load8(p) && !load8(p+1) && !load8(p+2),"hiding a source removes its reflection");
    // Let an interactive backing image adapt to the measured scene cost.
    // Explicit offscreen dimensions must never be reduced to force tracing.
    engine_profile(e,ENGINE_ADAPTIVE,1000000);engine_limits(e,0,0,12000000,60);
    check_engine(engine_fit(e,640,360),"request an interactive viewport");ray_frame(e);
    let w=engine_width(e);let h=engine_height(e);
    check_engine(w<640 && w>=320 && h<360 && h>=180 && engine_stat(e,ENGINE_BUDGET_STEPS) &&
                 engine_stat(e,ENGINE_GPU_BYTES)<=12000000,"fit the ray buffers inside the display budget");
    check_engine(engine_fit(e,640,360) && engine_width(e)==w && engine_height(e)==h,"stable display scale");
    ray_frame(e);check_engine(engine_preview_samples(e)==2 && !engine_stat(e,ENGINE_AS_BUILDS),
                              "repeated display polls leave the converging history intact");
    engine_resize(e,640,360);frame(e);
    check_engine(engine_width(e)==640 && engine_height(e)==360 && engine_preview_method(e)==ENGINE_RASTERIZED &&
                 engine_preview_reason(e)==ENGINE_RAY_MEMORY,"explicit resolution wins over ray tracing");
    engine_limits(e,0,0,0,60);engine_fit(e,640,360);ray_frame(e);
    // A canvas that had to rasterize can start with the software size.
    // The following poll sees the new ray device.
    engine_fit(e,640,360);ray_frame(e);
    check_engine(engine_width(e)==640 && engine_height(e)==360,"recover the full viewport with a larger budget");
    let header=load64(e+17168)+704;
    engine_flags(e,lamp,0);
    engine_interacting(e,1);
    engine_timing(e,2000000);engine_timing(e,2000000);engine_timing(e,2000000);
    check_engine(engine_fit(e,800,450),"larger interactive display");ray_frame(e);
    w=engine_stat(e,ENGINE_RAY_WIDTH);h=engine_stat(e,ENGINE_RAY_HEIGHT);
    let resident=engine_stat(e,ENGINE_RESIDENT_BYTES);p=pixel(e,400,225);
    check_engine(engine_width(e)==800 && engine_height(e)==450 && w>0 && w<800 && h>0 && h<450 &&
                 vk_get_u32(header+236)==(w|(h<<16)) && !vk_get_u32(header+228),
                 "a moving view keeps the display size and fits only the lighting grid");
    check_engine(load8(p)<40 && load8(p+2)>180 && engine_pick(e,400,225)==floor,
                 "adaptive ray lighting preserves the reflected emitter and display picking");
    engine_interacting(e,0);engine_fit(e,800,450);ray_frame(e);
    check_engine(engine_width(e)==800 && engine_height(e)==450 && vk_get_u32(header+228)==1 &&
                 engine_stat(e,ENGINE_RAY_WIDTH)==800 && engine_stat(e,ENGINE_RAY_HEIGHT)==450 &&
                 engine_stat(e,ENGINE_RESIDENT_BYTES)==resident && !engine_stat(e,ENGINE_AS_BUILDS) &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES) && engine_preview_samples(e)==1 && load8(pixel(e,400,225)+2)>180,
                 "release reprojects the display history without reallocating");
    ray_frame(e);
    check_engine(engine_preview_samples(e)==2 && vk_get_u32(header+228)==2,
                 "release continues at the restored size");
    engine_interacting(e,1);engine_fit(e,800,450);ray_frame(e);
    check_engine(!engine_stat(e,ENGINE_DISPATCHES) && !engine_stat(e,ENGINE_UPLOAD_BYTES) &&
                 engine_preview_samples(e)==2 && engine_stat(e,ENGINE_RAY_WIDTH)==800,
                 "a held pointer keeps the previous image and sample count");
    engine_camera(e,2,1500,3000,0,0,0,4000000,10,20000);ray_frame(e);
    check_engine(engine_stat(e,ENGINE_RAY_WIDTH)==800,"a fast ray device starts the drag at full density");
    engine_timing(e,2000000);engine_timing(e,2000000);engine_timing(e,2000000);
    engine_camera(e,5,1500,3000,0,0,0,4000000,10,20000);ray_frame(e);
    check_engine(vk_get_u32(header+228)==1 && engine_stat(e,ENGINE_RAY_WIDTH)<800 &&
                 engine_stat(e,ENGINE_RESIDENT_BYTES)==resident,"drag uses the full-resolution history");
    let quick=0;
    while quick<12 {engine_timing(e,5000);quick=quick+1;}
    engine_camera(e,6,1500,3000,0,0,0,4000000,10,20000);ray_frame(e);
    check_engine(vk_get_u32(header+228)==1 && engine_stat(e,ENGINE_RAY_WIDTH)==800,
                 "fast motion restores density without waiting for release");
    engine_timing(e,2000000);engine_timing(e,2000000);engine_timing(e,2000000);
    engine_camera(e,7,1500,3000,0,0,0,4000000,10,20000);ray_frame(e);
    engine_tint(e,lamp,0x04ff08);engine_interacting(e,0);engine_fit(e,800,450);ray_frame(e);
    p=pixel(e,400,225);
    check_engine(!vk_get_u32(header+228) && engine_preview_samples(e)==1 && load8(p+1)>180 && load8(p+2)<40,
                 "editing the scene during release discards incompatible lighting");
    engine_close(e);return 1;
}
fn ray_device(window) {
    // Share the adapter with an application and another independent engine.
    let app=vk_ray_auto();check_engine(app,"--rays needs hardware Vulkan ray queries");
    let title=0;if window {title="Hardware preview test";}
    let a=engine_open(title,160,90,16,ENGINE_AUTO);check_engine(a,"create ray window");
    ray_shadows(a);
    if window {check_engine(engine_window(a) && engine_stat(a,ENGINE_PRESENT_BYTES)==160*90*4,"present a fresh traced frame");}
    if window && engine_backend(a)==ENGINE_GL {
        let surface=load64(load64(a+17168)+376);let d=load64(a+40);let bytes=160*90*4;
        let copy=engine_buffer(bytes);check_engine(surface && copy,"window display texture");
        render_gl(d,"glGetTextureImage",render_target_texture(surface),0,0x1908,0x1401,bytes,copy);
        check_engine(!(render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff) && en_equal(copy,engine_rgba(a),bytes),
                     "the GL presenter receives the complete Vulkan frame");
        engine_buffer_free(copy,bytes);
    }
    let b=engine_create(320,180,8,ENGINE_AUTO);check_engine(b,"create another ray scene");
    ray_slots(b);engine_close(b);
    ray_frame(a);check_engine(engine_preview_samples(a)==2,"second scene leaves first history intact");
    engine_close(a);check_engine(vk_device==app && vk_device_name(),"restore the caller's Vulkan device");
    vk_close();return ray_reflections();
}
