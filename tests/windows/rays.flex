import "engine";

// Offscreen AUTO must work even on a Windows runner without SDL or Vulkan.
// --rays promotes the hardware path from optional to required.
fn sheet(e,mesh,colour,alpha,z) {
    let node=engine_add(e,0,mesh,engine_surface(e,colour,alpha,0,1000,0));
    h_assert(node && engine_rotation(e,node,90000,0,0) && engine_position(e,node,0,0,z),"place sheet");
    return node;
}
fn blended(p) {
    return render__abs(load8(p)-205)<=2 && load8(p+1)<=2 &&
           render__abs(load8(p+2)-204)<=2 && load8(p+3)==255;
}
fn main(argc,argv) {
    h_assert(argc==1 || (argc==2 && h_equal(load64(argv+8),"--rays")),"usage: rays.exe [--rays]");
    let e=engine_create(97,65,8,ENGINE_AUTO);
    h_assert(e,"offscreen Windows device");
    engine_profile(e,ENGINE_FULL,16667);
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,64,1000);
    engine_sun(e,1,1,1,0,0);engine_background(e,0);
    engine_camera(e,0,0,5000,0,0,0,2000000,10,20000);
    let mesh=engine_plane(e,4000,4000,1,1);
    let front=sheet(e,mesh,0xff0000,128,1000);
    sheet(e,mesh,0x0000ff,255,0);
    h_assert(engine_render(e) && engine_pick(e,48,32)==front,"retained preview");
    let rays=engine_preview_method(e)==ENGINE_RAY_TRACED;
    let p=engine_rgba(e);let center=(32*97+48)*4;
    h_assert(p && load8(p+center) && load8(p+center+2),"visible foreground and background");
    if rays {
        h_assert(!engine_preview_reason(e) && engine_stat(e,ENGINE_DISPATCHES)>0 &&
                 engine_stat(e,ENGINE_AS_BUILDS)==2 && !engine_stat(e,ENGINE_DRAW_CALLS) &&
                 blended(p+center),"Vulkan ray query and shared mesh");
    }else {
        h_assert(argc==1,h_cat("Vulkan rays required, got ",engine_preview_reason_name(e)));
        h_assert(engine_preview_method(e)==ENGINE_RASTERIZED && engine_preview_reason(e)==ENGINE_RAY_NO_DEVICE &&
                 !engine_stat(e,ENGINE_DISPATCHES) && !engine_stat(e,ENGINE_AS_BUILDS),"no ray device fallback");
    }
    let photo=engine_buffer(97*65*4);
    h_assert(photo && engine_expose(e,photo,ENGINE_AUTO,0,0,0),"automatic photo");
    if rays {
        h_assert(engine_photo_method(e)==ENGINE_PATH_TRACED && blended(photo+center),"Vulkan path traced photo");
    }else {
        h_assert(engine_photo_method(e)==ENGINE_RASTERIZED,"raster photo without Vulkan");
    }
    // Red can reach the eye only by reflection. Blue is transmitted.
    let red=sheet(e,mesh,0xff0000,255,10000);
    h_assert(engine_set_material(e,front,engine_glass(e,0xffffff,1500,0,10)) &&
             engine_render(e) && !engine_visible(e,red),"offscreen reflection target");
    // A sampled raster exposure invalidates the interactive framebuffer.
    // Read its method and pixels before taking the photograph.
    let preview=engine_preview_method(e);p=engine_rgba(e);
    h_assert(p && load8(p+center+2)>0,"glass preview");
    if rays {
        h_assert(preview==ENGINE_RAY_TRACED && render__abs(load8(p+center)-84)<6 &&
                 load8(p+center+2)>220,"dielectric preview Fresnel split");
    }else {h_assert(preview==ENGINE_RASTERIZED,"glass keeps the raster preview");}
    h_assert(engine_expose(e,photo,ENGINE_AUTO,0,0,0),"automatic glass photo");
    if rays {
        h_assert(engine_photo_method(e)==ENGINE_PATH_TRACED &&
                 render__abs(load8(photo+center)-84)<4 && load8(photo+center+2)>220,"dielectric Fresnel split");
    }else {
        h_assert(engine_photo_method(e)==ENGINE_RASTERIZED,"glass keeps the raster photo");
    }
    engine_buffer_free(photo,97*65*4);engine_close(e);gui_quit();
    h_print(1,"Windows automatic rendering passed\n");return 0;
}
