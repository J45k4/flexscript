// Sunroom, a retained daylight study. See kitchen/README.md for the cameras.
import "engine";
import "kitchen/scene.flex";
import "photo.flex";

fn ki_report(e,label) {
    h_print(2,h_cat3(label,"  ",engine_backend_name(e)));
    h_print(2,h_cat("  visible ",h_int(engine_stat(e,ENGINE_VISIBLE))));
    h_print(2,h_cat("  draws ",h_int(engine_stat(e,ENGINE_DRAW_CALLS))));
    h_print(2,h_cat("  transforms ",h_int(engine_stat(e,ENGINE_TRANSFORMS))));
    h_print(2,h_cat("  packed ",h_int(engine_stat(e,ENGINE_PACKED_BYTES))));
    h_print(2,h_cat("  uploaded ",h_int(engine_stat(e,ENGINE_UPLOAD_BYTES))));
    h_print(2,h_cat("  geometry ",h_int(engine_stat(e,ENGINE_GEOMETRY_BYTES))));
    h_print(2,h_cat("  GPU bytes ",h_int(engine_stat(e,ENGINE_GPU_BYTES))));
    h_print(2,h_cat("  frame us ",h_int(engine_stat(e,ENGINE_FRAME_US))));
    h_print(2,h_cat("  linear ",h_int(engine_stat(e,ENGINE_LINEAR_SAMPLES))));
    h_print(2,h_cat3("  exposure us ",h_int(engine_stat(e,ENGINE_EXPOSURE_US)),"\n"));return 1;
}
fn ki_check_updates(k) {
    let e=kitchen_engine(k);
    h_assert(engine_render(e),"first frame failed");ki_report(e,"first");
    h_assert(engine_render(e),"idle frame failed");ki_report(e,"idle");
    h_assert(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_DRAW_CALLS) &&
             !engine_stat(e,ENGINE_UPLOAD_BYTES),"idle frame repeated work");
    h_assert(kitchen_roll(k,8300) && engine_render(e),"lemon frame failed");ki_report(e,"lemon");
    h_assert(engine_stat(e,ENGINE_TRANSFORMS)==3 && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
             "expected just the lemon, its leaf and stem to move");
    return h_assert(kitchen_roll(k,0),"cannot restore lemon");
}
fn ki_live(k,view,zoom,hour,curtains,fill,output,samples,aperture,focus,softness) {
    let e=kitchen_engine(k);let dirty=1;let sample=0;
    h_print(2,"Sunroom   1-4 camera   Left/Right sun   C curtains   F fill   Wheel zoom   Click focus   P photo   Esc exit\n");
    while engine_running(e) {
        let ev=engine_poll(e);let photo=0;
        while ev {
            let kind=gui_event_kind(ev);let key=gui_event_code(ev);
            if kind==GUI_EXPOSE || kind==GUI_RESIZE || kind==GUI_RENDER_RESET {dirty=1;}
            if kind==GUI_KEY_DOWN {
                if key==GUI_KEY_LEFT || key==GUI_KEY_RIGHT {
                    hour=render__limit(hour+15-30*(key==GUI_KEY_LEFT),0,1000);dirty=1;
                }
                if !gui_event_repeat(ev) {
                    if key>=30 && key<=33 {view=key-30;focus=kitchen_focus(view);dirty=1;}
                    if key==6 {curtains=(curtains+1)%4;focus=kitchen_focus(view);dirty=1;}
                    if key==9 {fill=(fill+1)%3;dirty=1;}
                    if key==19 {photo=1;}
                }
            }
            if kind==GUI_WHEEL {
                zoom=render__limit(zoom+gui_event_dy(ev)*60,650,2500);dirty=1;
            }
            if kind==GUI_MOUSE_DOWN && !dirty {
                let w=engine_window(e);
                let d=engine_focus_at(e,gui_event_x(ev)*engine_width(e)/en_max(1,gui_width(w)),
                    gui_event_y(ev)*engine_height(e)/en_max(1,gui_height(w)));
                if d {focus=d;dirty=1;h_print(2,h_cat3("Focus ",h_int(d)," mm\n"));}
            }
            ev=engine_poll(e);
        }
        if !engine_running(e) {return 1;}
        if dirty {
            if !kitchen_window(k,curtains,fill) || !kitchen_light(e,hour) ||
               !kitchen_camera(e,view,zoom) || !engine_render(e) {return 0;}
            dirty=0;sample=0;
        }
        if photo {
            if samples==1 {
                if !engine_capture(e,output) {return 0;}
                h_print(2,h_cat3("Saved ",output,"\n"));
            }else {sample=1;}
        }
        if sample {
            if !render_photo_step(e,output,sample-1,samples,aperture,focus,softness) {return 0;}
            if sample==samples {sample=0;}else {sample=sample+1;}
        }else {gui_wait(250);}
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let w=h_number(b_option(argc,argv,"--width","1280"));
    let h=h_number(b_option(argc,argv,"--height",h_int(w*5/8)));
    let samples=h_number(b_option(argc,argv,"--samples","8"));
    let view=h_number(b_option(argc,argv,"--view","0"));
    let curtains=h_number(b_option(argc,argv,"--curtains","2"));
    let fill=h_number(b_option(argc,argv,"--fill","1"));
    let focus=h_number(b_option(argc,argv,"--focus",h_int(kitchen_focus(view))));
    let aperture=h_number(b_option(argc,argv,"--aperture","14"));
    let softness=h_number(b_option(argc,argv,"--softness","6"));
    let hour=h_number(b_option(argc,argv,"--sun",h_int(KITCHEN_SUN)));
    let size=h_number(b_option(argc,argv,"--shadow","2048"));
    let zoom=h_number(b_option(argc,argv,"--zoom","1000"));
    let indirect=h_number(b_option(argc,argv,"--indirect",h_int(KITCHEN_RADIUS)));
    let strength=h_number(b_option(argc,argv,"--occlusion",h_int(KITCHEN_OCCLUSION)));
    let bounce=h_number(b_option(argc,argv,"--bounce",h_int(KITCHEN_BOUNCE)));
    let exposure=h_number(b_option(argc,argv,"--exposure",h_int(KITCHEN_EXPOSURE)));
    let haze=h_number(b_option(argc,argv,"--haze",h_int(KITCHEN_HAZE)));
    let scatter=h_number(b_option(argc,argv,"--forward",h_int(KITCHEN_FORWARD)));
    let output=b_option(argc,argv,"--capture","build/kitchen/sunroom.png");
    let backend=ENGINE_AUTO;let stats=0;let title=0;let i=1;
    while i<argc {
        if h_equal(load64(argv+i*8),"--software") {backend=ENGINE_SOFTWARE;}
        if h_equal(load64(argv+i*8),"--stats") {stats=1;}
        if h_equal(load64(argv+i*8),"--live") {title="Sunroom";}
        i=i+1;
    }
    h_assert(view<=3 && curtains<=3 && fill<=2 && hour<=1000 && zoom>=500 && zoom<=3000,"invalid scene settings");
    h_assert(samples>=1 && samples<=256 && softness<=500 && aperture<=10000,"invalid photo settings");
    let e=engine_open(title,w,h,4096,backend);h_assert(e,"cannot create engine");
    engine_profile(e,ENGINE_FULL,16667);
    let k=kitchen_build(e);h_assert(k,"cannot build kitchen");
    h_assert(kitchen_window(k,curtains,fill),"invalid window settings");
    h_assert(kitchen_camera(e,view,zoom) && kitchen_light(e,hour),"camera or sun failed");
    h_assert(engine_effects(e,ENGINE_SHADOW|ENGINE_POST|ENGINE_OCCLUSION,size,exposure),"invalid size or exposure");
    h_assert(engine_haze(e,haze,scatter),"invalid haze settings");
    h_assert(engine_indirect(e,indirect,strength,bounce),"invalid indirect settings");
    if stats {ki_check_updates(k);}
    h_mkdir(h_dir(output));
    if title {
        h_assert(ki_live(k,view,zoom,hour,curtains,fill,output,samples,aperture,focus,softness),"window rendering failed");
    }else {
        h_assert(engine_photo(e,output,samples,aperture,focus,softness),"exposure failed");ki_report(e,"image");
    }
    kitchen_dispose(k);engine_close(e);return 0;
}
