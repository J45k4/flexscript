// Unlit targets separate optical transport from the lighting model. The
// preview and film display curves turn one unit of linear light into 231.
fn glass_scene(w,h) {
    let e=engine_create(w,h,16,ENGINE_AUTO);
    check_engine(e && engine_effects(e,ENGINE_SHADOW|ENGINE_POST,64,1000) &&
                 engine_sun(e,1,1,1,0,0) && engine_background(e,0) &&
                 engine_camera(e,0,0,5000,0,0,0,2000000,10,20000),"glass camera");
    return e;
}
fn glass_film(e) {
    let photo=engine_buffer(engine_width(e)*engine_height(e)*4);
    check_engine(photo && en_ray_film_supported(e) && engine_expose(e,photo,8,0,0,0) &&
                 engine_photo_method(e)==ENGINE_PATH_TRACED &&
                 h_equal(engine_photo_method_name(e),"Vulkan path tracing"),"glass keeps the Vulkan film");
    return photo;
}
fn glass_layers() {
    let e=glass_scene(97,65);let mesh=engine_plane(e,8000,8000,1,1);
    let tint=engine_glass(e,0x80ffc0,1000,0,100);
    let front=ray_pane(e,mesh,tint,0,2000);
    let back=ray_pane(e,mesh,engine_surface(e,0xffffff,255,0,1000,0),0,0);
    ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),154,231,208) && engine_pick(e,48,32)==front,
                 "one 100 mm pane transmits its linear tint");
    let middle=ray_pane(e,mesh,tint,0,1000);ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),60,231,172),"a second pane squares the transmission");
    let photo=glass_film(e);
    check_engine(ray_colour(photo+(32*97+48)*4,60,231,172),"film accumulates both panes");
    engine_buffer_free(photo,97*65*4);
    engine_set_material(e,middle,engine_glass(e,0xffffff,1000,0,10));
    engine_set_material(e,front,engine_glass(e,0x80ffc0,1000,0,200));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),60,231,172) && !engine_stat(e,ENGINE_AS_BUILDS) &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES),"doubling thickness matches two index-matched panes");
    engine_set_material(e,front,tint);
    engine_set_material(e,middle,engine_surface(e,0xff0000,128,0,1000,0));
    engine_set_material(e,back,engine_surface(e,0x0000ff,255,0,1000,0));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),106,0,168),"glass filters both alpha and the surface behind it");
    engine_flags(e,middle,ENGINE_HIDDEN);
    // F = ((1.5-1)/(1.5+1))^2 = .04. Both faces and the internal
    // reflections give 2F/(1+F) = 1/13 of the red target behind the eye.
    let red=ray_pane(e,engine_plane(e,4000,4000,1,1),engine_surface(e,0xff0000,255,0,1000,0),0,11500);
    engine_set_material(e,front,engine_glass(e,0xffffff,1500,0,10));ray_frame(e);
    check_engine(!engine_visible(e,red) && ray_colour(pixel(e,48,32),84,0,229),
                 "Fresnel reflection sees geometry behind the eye");
    // Frosting spreads the finite red reflection beyond its original
    // footprint, while the much larger blue target stays in transmission.
    engine_set_material(e,front,engine_glass(e,0xffffff,1500,750,10));ray_frame(e);
    photo=glass_film(e);let sample=photo+(32*97+48)*4;
    check_engine(load8(sample)<55 && load8(sample+2)>210,"rough glass spreads a small reflection");
    engine_buffer_free(photo,97*65*4);
    engine_set_material(e,front,engine_glass(e,0xffffff,2000,0,10));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),147,0,224) && engine_stat(e,ENGINE_INSTANCE_BYTES)==64 &&
                 !engine_stat(e,ENGINE_AS_BUILDS),"higher index raises the reflected share without a rebuild");
    ray_settle(e);
    engine_position(e,front,100,0,2000);ray_frame(e);
    check_engine(engine_preview_samples(e)==1 && engine_stat(e,ENGINE_AS_BUILDS)==1 &&
                 engine_stat(e,ENGINE_TRANSFORMS)==1 && engine_stat(e,ENGINE_INSTANCE_BYTES)==64 &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES) && !engine_stat(e,ENGINE_PRESENT_BYTES) &&
                 engine_stat(e,ENGINE_RAY_WIDTH)==97 && engine_stat(e,ENGINE_RAY_HEIGHT)==65 &&
                 ray_colour(pixel(e,48,32),147,0,224),"moving a pane only updates its transform and top level");
    engine_close(e);return 1;
}
fn glass_edge(e) {
    // At a 129 px focal length and 5 m from the wall the split at
    // x=2.25 m projects to pixel 186. With 2 m of glass and n=1.5,
    // 3 tan(i) + 2 tan(asin(sin(i)/1.5)) = 2.25 puts it at 196.46.
    let x=178;
    while x<208 && load8(pixel(e,x,64)+2)>load8(pixel(e,x,64)) {x=x+1;}
    return x;
}
fn glass_snell() {
    let e=glass_scene(257,129);let mesh=engine_plane(e,12000,12000,1,1);
    let pane=ray_pane(e,mesh,engine_glass(e,0xffffff,1000,0,2000),0,3000);
    ray_pane(e,mesh,engine_surface(e,0x0000ff,255,0,1000,0),-3750,0);
    ray_pane(e,mesh,engine_surface(e,0xff0000,255,0,1000,0),8250,0);
    ray_frame(e);
    check_engine(render__abs(glass_edge(e)-187)<=1,"equal indices leave the background in place");
    let clear=engine_glass(e,0xffffff,1500,0,2000);
    engine_set_material(e,pane,clear);ray_frame(e);
    check_engine(render__abs(glass_edge(e)-197)<=1,"Snell displacement through a parallel sheet");
    // Rays across this frosted pixel land on two different objects.
    // They describe one rough transmission lobe, even on the first frame.
    engine_set_material(e,pane,engine_glass(e,0xffffff,1500,650,2000));ray_frame(e);
    let frosted=pixel(e,196,64);
    check_engine(load8(frosted)>155 && load8(frosted+2)>155 && !load8(frosted+1) &&
                 load8(pixel(e,184,64))<load8(pixel(e,208,64)),
                 "frosted transmission smooths the split while preserving its direction");
    engine_flags(e,pane,ENGINE_HIDDEN);
    let box=engine_add(e,0,engine_box(e,12000,12000,2000),clear);engine_position(e,box,0,0,2000);
    ray_frame(e);
    check_engine(render__abs(glass_edge(e)-197)<=1,"two solid interfaces recover the same exit direction");
    let inner=engine_add(e,0,engine_box(e,9000,9000,1500),clear);engine_position(e,inner,0,0,2000);
    ray_frame(e);
    check_engine(render__abs(glass_edge(e)-197)<=1,"nested equal-index boundaries preserve the outer medium");
    let photo=glass_film(e);
    check_engine(load8(photo+(64*257+192)*4+2)>210 && load8(photo+(64*257+201)*4)>210,
                 "film resolves the refracted edge");
    engine_buffer_free(photo,257*129*4);
    // The cavity replaces the middle 1.5 m, leaving 0.5 m at n=1.5.
    // Each exit must restore the enclosing material before the next bend.
    engine_set_material(e,inner,engine_glass(e,0xffffff,1000,0,1500));ray_frame(e);
    check_engine(render__abs(glass_edge(e)-189)<=1,"a nested air cavity reduces displacement");
    engine_set_material(e,inner,engine_glass(e,0xffffff,2000,0,1500));ray_frame(e);
    check_engine(render__abs(glass_edge(e)-201)<=1,"a denser inclusion increases displacement");
    engine_close(e);return 1;
}
fn glass_internal() {
    // From inside the box the first boundary has sin(i)=4/5. Its
    // critical index is 1.25. Only the internally reflected ray sees red.
    let e=glass_scene(97,65);
    engine_camera(e,0,0,0,4000,0,-3000,4000000,10,20000);
    let shell=engine_add(e,0,engine_box(e,10000,5000,2000),engine_glass(e,0xffffff,1200,0,5));
    ray_pane(e,engine_plane(e,18000,6000,1,1),engine_surface(e,0x0000ff,255,0,1000,0),0,-1300);
    ray_pane(e,engine_plane(e,1800,1800,1,1),engine_surface(e,0xff0000,255,0,1000,0),2667,0);
    ray_frame(e);
    check_engine(load8(pixel(e,48,32)+2)>220 && load8(pixel(e,48,32))>40,
                 "subcritical incidence both reflects and transmits");
    engine_set_material(e,shell,engine_glass(e,0xffffff,1300,0,5));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),231,0,0),"supercritical incidence reflects all light internally");
    let photo=glass_film(e);
    check_engine(ray_colour(photo+(32*97+48)*4,231,0,0),"film keeps totally reflected rays in the medium");
    engine_buffer_free(photo,97*65*4);
    engine_close(e);return 1;
}
fn glass_solid() {
    let e=glass_scene(97,65);let mesh=engine_plane(e,12000,12000,1,1);
    let white=ray_pane(e,mesh,engine_surface(e,0xffffff,255,0,1000,0),0,0);
    // Biasing the origin by even 0.16 mm would lose 16% of this path.
    let solid=engine_add(e,0,engine_box(e,5000,5000,1),engine_glass(e,0x80ffc0,1500,0,100));
    engine_position(e,solid,0,0,2000);ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),148,229,204),"a 1 mm solid retains the full optical thickness");
    engine_set_mesh(e,solid,engine_box(e,5000,5000,1000));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),148,229,204),"the declared thickness normalizes the central chord");
    // A longer chord absorbs more than a shorter one through the same
    // sphere. At unit IOR this measurement is independent of Fresnel.
    let ball=engine_sphere(e,1000,96);
    engine_set_mesh(e,solid,ball);engine_position(e,solid,0,0,1500);
    engine_set_material(e,solid,engine_glass(e,0x80ffc0,1000,0,100));ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),154,231,208) && load8(pixel(e,64,32))>185,
                 "absorption follows actual distance in a curved solid");
    engine_remove(e,white);
    ray_pane(e,mesh,engine_surface(e,0x0000ff,255,0,1000,0),-6000,-5000);
    ray_pane(e,mesh,engine_surface(e,0xff0000,255,0,1000,0),6000,-5000);
    engine_set_material(e,solid,engine_glass(e,0xffffff,1500,0,100));ray_frame(e);
    check_engine(load8(pixel(e,39,32))>215 && load8(pixel(e,57,32)+2)>215 &&
                 load8(pixel(e,24,32)+2)>220 && load8(pixel(e,72,32))>220,
                 "the ball lens inverts the split target inside its silhouette");
    engine_close(e);return 1;
}
fn glass_shadows() {
    let e=glass_scene(97,65);
    engine_sun(e,-1,0,1,0,1000);engine_sun_colour(e,0xffffff);engine_sun_radius(e,0);
    ray_pane(e,engine_plane(e,6000,6000,1,1),engine_surface(e,0xffffff,255,0,0,0),0,0);
    let mesh=engine_plane(e,1200,1200,1,1);
    let tint=engine_glass(e,0x40ff80,1500,0,100);
    let front=ray_pane(e,mesh,tint,-1000,1000);
    let other=ray_pane(e,mesh,tint,-1600,1600);
    ray_frame(e);
    let p=pixel(e,48,32);let blue=load8(p+2);
    check_engine(load8(p)<20 && load8(p+1)>190 && blue<65,"two panes multiply coloured sunlight");
    engine_flags(e,other,ENGINE_NO_SHADOW);ray_frame(e);p=pixel(e,48,32);
    check_engine(load8(p)<60 && load8(p+1)>200 && load8(p+2)>blue+45,
                 "a non-casting glass sheet leaves the first shadow in place");
    engine_profile(e,ENGINE_ADAPTIVE,1000000);engine_interacting(e,1);
    engine_timing(e,2000000);engine_timing(e,2000000);engine_timing(e,2000000);
    check_engine(engine_fit(e,800,450),"fit the moving glass preview");ray_frame(e);p=pixel(e,400,225);
    check_engine(engine_stat(e,ENGINE_RAY_WIDTH)<800 && engine_stat(e,ENGINE_RAY_HEIGHT)<450 &&
                 load8(p)<60 && load8(p+1)>200 && load8(p+2)>100,
                 "reduced lighting grid keeps the coloured shadow at display resolution");
    engine_interacting(e,0);engine_resize(e,97,65);
    // At 45 degrees the direct segment in a closed box traverses
    // sqrt(2) times its nominal thickness. The sheet uses the bent path.
    engine_rotation(e,front,0,0,0);engine_set_mesh(e,front,engine_box(e,1200,1200,200));
    ray_frame(e);p=pixel(e,48,32);
    check_engine(load8(p)<30 && load8(p+1)>200 && load8(p+2)>60 && load8(p+2)<95,
                 "a solid absorbs along the diagonal shadow segment");
    engine_set_mesh(e,front,mesh);engine_rotation(e,front,90000,0,0);
    // The light lies between the two sheets. Move it beyond the blocker
    // without changing the direction of the shadow ray.
    engine_sun(e,-1,0,1,0,0);engine_flags(e,other,0);
    engine_set_material(e,other,engine_surface(e,0,255,0,1000,0));
    engine_emitter(e,0,-1300,0,1300,0xffffff,5000,0,200);
    ray_frame(e);p=pixel(e,48,32);
    check_engine(load8(p+1)>170 && load8(p)<50 && render__abs(load8(p+2)-74)<8,
                 "the point light ends a tinted shadow before a solid blocker");
    engine_emitter(e,0,-1900,0,1900,0xffffff,5000,0,200);
    ray_frame(e);
    check_engine(ray_colour(pixel(e,48,32),0,0,0),"a blocker between glass and lamp still stops light");
    engine_close(e);return 1;
}
fn ray_glass() {glass_layers();glass_snell();glass_internal();glass_solid();return glass_shadows();}
