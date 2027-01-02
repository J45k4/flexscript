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
    let bytes=engine_buffer(4);vk_u32(bytes,0x80ffffff);
    let map=engine_texture(e,bytes,1,1);engine_buffer_free(bytes,4);
    let pane=engine_surface(e,0x8acfdc,42,map,75,280);
    check_engine(engine_set_material(e,node,pane) && en_ray_compatible(e) && en_ray_surfaces(e),
                 "scalar alpha allows ray tracing");
    check_engine(engine_set_material(e,node,engine_cutout(e,pane,-1)) && en_ray_compatible(e) &&
                 engine_flags(e,node,ENGINE_OVERLAY) && !en_ray_compatible(e),"texture alpha allows rays, overlays require raster");
    check_engine(engine_flags(e,node,0) && engine_set_material(e,node,engine_glass(e,0x8acfdc,1500,100,10)) &&
                 en_ray_compatible(e) && !en_ray_film_supported(e),"glass allows rays while software stays pinned");
    // Both tracers consume this same instance record. The raster fallback
    // keeps its own opacity, and a glass finish must never become a brush.
    let c=engine_buffer(896);let record=c+768;let n=en_node(e,node);
    store64(c+424,c+512);store64(c+432,c+704);
    en_ray_material(e,c,n,record,load64(n+40));
    check_engine(!vk_get_u32(record+28) && !load64(record+40) &&
                 render_load_f32(record+36,1000)==100 && render_load_f32(record+48,1000)==20 &&
                 render_load_f32(record+56,1000)==1500 && render_load_f32(record+60,1000)==10,
                 "closed glass packs a density, IOR and nominal thickness");
    let sheet=engine_plane(e,1200,1200,1,1);engine_set_mesh(e,node,sheet);
    en_ray_material(e,c,n,record,sheet);
    check_engine(!vk_get_u32(record+48) && render_load_f32(record+60,1000)==10,
                 "a planar sheet has no solid interior");
    // This pane has nonzero extent along all three axes. Its angle is
    // baked into the vertex positions instead of the instance transform.
    let v=engine_buffer(96);
    engine_vertex(v,0,-500,-600,-500,707,0,-707,0,0);
    engine_vertex(v,1,-500,600,-500,707,0,-707,0,1000);
    engine_vertex(v,2,500,600,500,707,0,-707,1000,1000);
    let sloped=engine_mesh(e,v,3);engine_buffer_free(v,96);
    check_engine(sloped && engine_set_mesh(e,node,sloped) && engine_tint(e,node,0x68b4cc),
                 "place a sloped glass sheet with instance tint");
    en_ray_material(e,c,n,record,sloped);
    check_engine(!vk_get_u32(record+48) && (vk_get_u32(record+4)&0xffffff)==0x68b4cc &&
                 render_load_f32(record+56,1000)==1500 && render_load_f32(record+60,1000)==10,
                 "a baked rotation and tint preserve the optical slab");
    engine_buffer_free(c,896);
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
fn ray_pane(e,mesh,material,x,z) {
    let id=engine_add(e,0,mesh,material);
    check_engine(id && engine_rotation(e,id,90000,0,0) && engine_position(e,id,x,0,z),"place a single sheet");
    return id;
}
fn ray_colour(p,r,g,b) {
    return render__abs(load8(p)-r)<=2 && render__abs(load8(p+1)-g)<=2 &&
           render__abs(load8(p+2)-b)<=2 && load8(p+3)==255;
}
// Unlit primary colours isolate linear coverage from stochastic lighting.
// The centre ray lies on the shared edge of the two triangles per sheet.
fn ray_alpha() {
    let e=engine_create(97,65,16,ENGINE_AUTO);check_engine(e,"create blended scene");
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,64,1000);engine_sun(e,1,1,1,0,0);
    engine_camera(e,0,0,5000,0,0,0,2000000,10,20000);engine_background(e,0);
    let mesh=engine_plane(e,4000,4000,1,1);
    let red=engine_surface(e,0xff0000,128,0,1000,0);
    let green=engine_surface(e,0x00ff00,128,0,1000,0);
    let front=ray_pane(e,mesh,red,0,1000);
    let back=ray_pane(e,mesh,engine_surface(e,0x0000ff,255,0,1000,0),0,0);
    let middle=ray_pane(e,mesh,green,0,500);
    ray_frame(e);
    // a=128/255. The linear channels are a, (1-a)*a, (1-a)^2 before tone mapping.
    check_engine(ray_colour(pixel(e,48,32),205,163,163) && engine_stat(e,ENGINE_AS_BUILDS)==2 &&
                 engine_pick(e,48,32)==front,"depth ordered blend on a mesh shared with an opaque instance");
    let photo=engine_buffer(97*65*4);
    check_engine(photo && en_ray_film_supported(e) && engine_expose(e,photo,8,0,0,0) &&
                 engine_photo_method(e)==ENGINE_PATH_TRACED && h_equal(engine_photo_method_name(e),"Vulkan path tracing") &&
                 ray_colour(photo+(32*97+48)*4,205,163,163),"Vulkan film blends the same layers");
    engine_buffer_free(photo,97*65*4);
    ray_settle(e);
    engine_position(e,middle,0,0,1500);ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),163,205,163) && engine_preview_samples(e)==1 &&
                 engine_stat(e,ENGINE_AS_BUILDS)==1 && engine_stat(e,ENGINE_TRANSFORMS)==1 &&
                 engine_stat(e,ENGINE_DISPATCHES)==6 && engine_stat(e,ENGINE_INSTANCE_BYTES)==64 &&
                 !engine_stat(e,ENGINE_PRESENT_BYTES) && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
                 "moving one pane reverses layer order without rebuilding the mesh");
    engine_flags(e,middle,ENGINE_HIDDEN);
    let bytes=engine_buffer(4);vk_u32(bytes,0x80ffffff);
    let tex=engine_texture(e,bytes,1,1);vk_u32(bytes,0x00ffffff);
    let zero=engine_texture(e,bytes,1,1);engine_buffer_free(bytes,4);
    let tint=engine_surface(e,0xff0000,128,tex,1000,0);
    engine_set_material(e,front,tint);ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),205,0,204),"mode zero ignores the texture alpha");
    engine_set_material(e,front,engine_cutout(e,tint,-1));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),164,0,222) && !engine_stat(e,ENGINE_AS_BUILDS) &&
                 engine_stat(e,ENGINE_INSTANCE_BYTES)==64 && !engine_stat(e,ENGINE_TEXTURE_BYTES),
                 "texture coverage multiplies scalar opacity with one material edit");
    engine_set_material(e,front,engine_cutout(e,engine_surface(e,0xff0000,255,zero,1000,0),-1));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),0,0,231) && engine_pick(e,48,32)==back,"a zero texel passes through");
    engine_set_material(e,front,engine_surface(e,0xff0000,0,0,1000,0));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),0,0,231),"a zero-opacity instance passes through");
    let ramp=engine_buffer(8);vk_u32(ramp,0x00ffffff);vk_u32(ramp+4,0xffffffff);
    let gradient=engine_texture(e,ramp,2,1);engine_buffer_free(ramp,8);
    let fade=engine_surface(e,0xff0000,255,gradient,1000,0);
    engine_set_material(e,front,engine_cutout(e,fade,-1));ray_frame(e);
    check_engine(ray_colour(pixel(e,25,32),0,0,231) && ray_colour(pixel(e,48,32),205,0,205) &&
                 ray_colour(pixel(e,71,32),231,0,0),"bilinear alpha spans transparent, half and solid texels");
    engine_set_material(e,front,engine_cutout(e,fade,128));ray_frame(e);
    check_engine(ray_colour(pixel(e,43,32),0,0,231) && ray_colour(pixel(e,53,32),231,0,0),
                 "returning to cutout mode restores binary coverage");
    engine_set_material(e,front,red);engine_flags(e,back,ENGINE_HIDDEN);ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),205,0,0),"blend over the clear colour");
    engine_flags(e,back,0);engine_flags(e,middle,0);
    engine_profile(e,ENGINE_ADAPTIVE,1000000);engine_interacting(e,1);
    engine_timing(e,2000000);engine_timing(e,2000000);engine_timing(e,2000000);
    check_engine(engine_fit(e,800,450),"fit the moving preview");ray_frame(e);
    check_engine(engine_stat(e,ENGINE_RAY_WIDTH)<800 && engine_stat(e,ENGINE_RAY_HEIGHT)<450 &&
                 ray_colour(pixel(e,400,225),163,205,163),"adaptive lighting keeps the full composite");
    engine_close(e);return 1;
}
// Even at the traversal budget, preserve light from a solid receiver.
// 64 sheets at opacity 1 leave (254/255)^64 of the blue channel.
fn ray_alpha_stack() {
    let e=engine_create(17,17,68,ENGINE_AUTO);check_engine(e,"create deep alpha stack");
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,64,1000);engine_sun(e,1,1,1,0,0);
    let mesh=engine_plane(e,4000,4000,1,1);let red=engine_surface(e,0xff0000,1,0,1000,0);
    let i=0;
    while i<64 {ray_pane(e,mesh,red,0,1000+i*10);i=i+1;}
    ray_pane(e,mesh,engine_surface(e,0x0000ff,255,0,1000,0),0,0);
    ray_frame(e);
    check_engine(ray_colour(pixel(e,8,8),155,0,223),"faint layers retain the remaining background energy");
    ray_pane(e,mesh,engine_surface(e,0x00ff00,254,0,1000,0),0,500);ray_frame(e);
    check_engine(ray_colour(pixel(e,8,8),155,0,223),"the traversal limit skips extra partial layers and finds the solid hit");
    engine_close(e);return 1;
}
// The camera sees the receiver directly. A diagonal sunlight ray to its
// centre crosses two black sheets, each at half coverage.
fn ray_alpha_shadows() {
    let e=engine_create(97,65,8,ENGINE_AUTO);check_engine(e,"create alpha shadows");
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,64,1000);
    engine_camera(e,0,0,5000,0,0,0,2000000,10,20000);
    engine_sun(e,-1,0,1,0,1000);engine_sun_colour(e,0xffffff);engine_sun_radius(e,0);
    ray_pane(e,engine_plane(e,4000,4000,1,1),engine_surface(e,0xffffff,255,0,0,0),0,0);
    let mesh=engine_plane(e,1200,1200,1,1);let pane=engine_surface(e,0,128,0,1000,0);
    let a=ray_pane(e,mesh,pane,-1000,1000);let b=ray_pane(e,mesh,pane,-1600,1600);
    ray_frame(e);let two=load8(pixel(e,48,32));
    engine_flags(e,b,ENGINE_NO_SHADOW);ray_frame(e);let one=load8(pixel(e,48,32));
    engine_flags(e,a,ENGINE_NO_SHADOW);ray_frame(e);let none=load8(pixel(e,48,32));
    check_engine(two>125 && two<150 && one>175 && one<190 && none>210 && none<225,
                 "partial shadows multiply transmission and respect the shadow mask");
    engine_flags(e,b,0);engine_set_material(e,b,engine_surface(e,0,255,0,1000,0));ray_frame(e);
    check_engine(!load8(pixel(e,48,32)),"an opaque sheet still blocks sunlight");
    // A finite shadow ray ends at the lamp between the two sheets.
    engine_sun(e,-1,0,1,0,0);
    check_engine(engine_emitter(e,0,-1300,0,1300,0xffffff,5000,0,200),"place a point lamp");
    ray_frame(e);let lamp=load8(pixel(e,48,32));
    engine_flags(e,a,0);ray_frame(e);let partial=load8(pixel(e,48,32));
    check_engine(lamp>180 && partial>120 && partial<lamp-25,"the nearer pane partially shadows the lamp");
    engine_flags(e,b,ENGINE_NO_SHADOW);ray_frame(e);
    check_engine(load8(pixel(e,48,32))==partial,"a blocker beyond the lamp has no effect after a partial hit");
    engine_set_material(e,a,engine_surface(e,0,0,0,1000,0));ray_frame(e);
    // A visible non-caster still changes nearby filter taps. A hidden
    // pane has the same camera coverage as a fully transparent one.
    let transparent=load8(pixel(e,48,32));engine_flags(e,a,ENGINE_HIDDEN);ray_frame(e);
    check_engine(transparent>partial+25 && transparent==load8(pixel(e,48,32)),
                 "zero coverage leaves lamp light unchanged");
    engine_close(e);return 1;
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
    engine_buffer_free(photo,96*64*4);
    let pane=ray_pane(e,engine_plane(e,900,900,1,1),engine_surface(e,0xff0000,128,0,1000,0),0,-2700);
    engine_position(e,pane,0,1350,-2700);ray_frame(e);
    // The mirror filter also gathers neighbouring rays at the panel edges.
    p=pixel(e,48,32);
    check_engine(!engine_visible(e,pane) && load8(p)>185 && load8(p+1)<15 &&
                 render__abs(load8(p)-load8(p+2))<12,
                 "a reflected ray blends an offscreen sheet over its emitter");
    engine_remove(e,pane);engine_flags(e,lamp,ENGINE_HIDDEN);ray_frame(e);p=pixel(e,48,32);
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
fn ray_deformation() {
    let e=engine_create(97,65,10,ENGINE_AUTO);check_engine(e,"create deforming scene");
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,64,1000);engine_sun(e,1,1,1,0,0);
    engine_camera(e,0,0,4000,0,0,0,2100000,10,10000);
    let narrow=en_mesh(e,engine_box(e,200,600,200));let wide=en_mesh(e,engine_box(e,1600,600,200));
    let mesh=engine_dynamic_mesh(e,load64(narrow),36);
    let red=engine_surface(e,0xff0000,255,0,1000,0);
    let left=engine_add(e,0,mesh,red);let right=engine_add(e,0,mesh,red);
    check_engine(left && right && engine_position(e,left,-550,0,0) && engine_position(e,right,1000,0,0) &&
        engine_add(e,0,engine_box(e,4000,2000,50),engine_surface(e,0x0000ff,255,0,1000,0)) &&
        en_ray_surfaces(e),"editable mesh and static background");
    ray_frame(e);
    check_engine(load8(pixel(e,48,32)+2)>180 && engine_stat(e,ENGINE_AS_BUILDS)==3,"narrow mesh misses the centre");
    let bytes=engine_stat(e,ENGINE_GPU_BYTES);
    check_engine(engine_update_mesh(e,mesh,load64(wide),36),"reshape both instances");
    ray_frame(e);
    check_engine(load8(pixel(e,48,32))>180 && engine_stat(e,ENGINE_AS_BUILDS)==2 &&
        engine_stat(e,ENGINE_GEOMETRY_BYTES)==1152 && !engine_stat(e,ENGINE_INSTANCE_BYTES) &&
        engine_stat(e,ENGINE_GPU_BYTES)==bytes,"one shared BLAS rebuilt without re-uploading other meshes");
    check_engine(engine_update_mesh(e,mesh,load64(wide),36),"unchanged mesh");
    ray_frame(e);
    check_engine(!engine_stat(e,ENGINE_AS_BUILDS) && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
        engine_preview_samples(e)==2,"identical content preserves accumulation");
    check_engine(engine_update_mesh(e,mesh,load64(narrow),36),"restore shared shape");
    ray_frame(e);
    check_engine(load8(pixel(e,48,32)+2)>180 && engine_stat(e,ENGINE_AS_BUILDS)==2 &&
        engine_stat(e,ENGINE_GPU_BYTES)==bytes,"retained build plans and memory are reusable");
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
    vk_close();ray_deformation();ray_alpha();ray_alpha_stack();ray_alpha_shadows();ray_glass();return ray_reflections();
}
