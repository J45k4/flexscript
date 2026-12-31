// Sunroom, a retained daylight study. See kitchen/README.md for the cameras.
import "engine";
import "kitchen/scene.flex";
import "photo.flex";

fn ki_report(e,label) {
    if engine_photo_method(e)==ENGINE_PATH_TRACED {
        h_print(2,h_cat3(label,"  ",engine_photo_method_name(e)));
        h_print(2,h_cat("  instances ",h_int(engine_stat(e,ENGINE_INSTANCES))));
        h_print(2,h_cat("  triangles ",h_int(engine_stat(e,ENGINE_TRIANGLES))));
        h_print(2,h_cat("  camera paths ",h_int(engine_width(e)*engine_height(e)*engine_stat(e,ENGINE_SAMPLES))));
        h_print(2,h_cat("  bounce limit ",h_int(engine_photo_bounces(e))));
        h_print(2,h_cat("  tiles ",h_int(engine_photo_tiles(e))));
    }else {
        h_print(2,h_cat3(label,"  ",engine_backend_name(e)));
        if engine_photo_method(e)==ENGINE_RASTERIZED {
            h_print(2,h_cat3("  raster (",engine_photo_reason_name(e),")"));
        }else {
            h_print(2,h_cat("  ",engine_preview_method_name(e)));
            h_print(2,h_cat("  samples ",h_int(engine_preview_samples(e))));
            if engine_preview_reason(e) {h_print(2,h_cat3(" (",engine_preview_reason_name(e),")"));}
        }
        h_print(2,h_cat("  visible ",h_int(engine_stat(e,ENGINE_VISIBLE))));
        h_print(2,h_cat("  draws ",h_int(engine_stat(e,ENGINE_DRAW_CALLS))));
        h_print(2,h_cat("  dispatches ",h_int(engine_stat(e,ENGINE_DISPATCHES))));
        h_print(2,h_cat("  AS builds ",h_int(engine_stat(e,ENGINE_AS_BUILDS))));
        h_print(2,h_cat("  present bytes ",h_int(engine_stat(e,ENGINE_PRESENT_BYTES))));
    }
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
    while engine_refining(e) {h_assert(engine_render(e),"refinement failed");}
    h_assert(engine_render(e),"idle frame failed");ki_report(e,"idle");
    h_assert(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_DRAW_CALLS) &&
             !engine_stat(e,ENGINE_UPLOAD_BYTES) && !engine_stat(e,ENGINE_DISPATCHES) &&
             !engine_stat(e,ENGINE_AS_BUILDS),"idle frame repeated work");
    h_assert(kitchen_roll(k,8300) && engine_render(e),"lemon frame failed");ki_report(e,"lemon");
    h_assert(engine_stat(e,ENGINE_TRANSFORMS)==3 && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
             "expected just the lemon, its leaf and stem to move");
    return h_assert(kitchen_roll(k,0),"cannot restore lemon");
}
fn ki_live(k,view,zoom,hour,curtains,fill,output,samples,aperture,focus,softness) {
    let e=kitchen_engine(k);let dirty=1;let sample=0;let count=0;
    let side=0;let advance=0;let last=gui_ticks();let moving=0;
    let fps=0;let walk_zoom=1000;let pan=0;let tilt=0;
    let drag=0;let px=0;let py=0;
    h_print(2,"Sunroom   1-4 camera   Drag to turn   Tab walk and mouse look   WASD move   Left/Right sun   C curtains   F fill   Wheel zoom   Click focus   P photo   Esc exit\n");
    while engine_running(e) {
        let w0=engine_width(e);let h0=engine_height(e);
        let ev=engine_poll(e);let photo=0;let turned=0;
        while ev {
            let kind=gui_event_kind(ev);let key=gui_event_code(ev);
            if kind==GUI_EXPOSE || kind==GUI_RESIZE || kind==GUI_RENDER_RESET {dirty=1;}
            if kind==GUI_KEY_DOWN {
                if key==GUI_KEY_LEFT || key==GUI_KEY_RIGHT {
                    hour=render__limit(hour+15-30*(key==GUI_KEY_LEFT),0,1000);dirty=1;
                }
                if !gui_event_repeat(ev) {
                    if key==43 {
                        drag=0;
                        if fps {engine_fps_controls(fps,0);fps=0;focus=kitchen_focus(view);}
                        else {
                            fps=kitchen_walk(e);if !fps || !engine_fps_controls(fps,1) {return 0;}
                            walk_zoom=1000;focus=0;
                        }
                        dirty=1;
                    }
                    if key>=30 && key<=33 {
                        if fps {engine_fps_controls(fps,0);fps=0;}
                        pan=0;tilt=0;drag=0;
                        view=key-30;focus=kitchen_focus(view);side=0;advance=0;dirty=1;
                    }
                    if key==6 {curtains=(curtains+1)%4;focus=kitchen_focus(view);dirty=1;}
                    if key==9 {fill=(fill+1)%3;dirty=1;}
                    if key==19 {photo=1;}
                }
            }
            if kind==GUI_WHEEL {
                if fps {walk_zoom=render__limit(walk_zoom+gui_event_dy(ev)*60,650,2500);}
                else {zoom=render__limit(zoom+gui_event_dy(ev)*60,650,2500);}
                dirty=1;
            }
            if kind==GUI_FOCUS && !key {drag=0;}
            if kind==GUI_MOUSE_DOWN && gui_event_button(ev)==1 && !fps {
                drag=1;px=gui_event_x(ev);py=gui_event_y(ev);
            }
            if kind==GUI_MOUSE_MOVE && drag {
                let mx=gui_event_x(ev)-px;let my=gui_event_y(ev)-py;
                if drag==2 || game_abs(mx)+game_abs(my)>3 {
                    drag=2;px=gui_event_x(ev);py=gui_event_y(ev);
                    pan=(pan+120*mx)%360000;tilt=render__limit(tilt-120*my,-75000,75000);
                    focus=0;dirty=1;turned=1;
                }
            }
            if kind==GUI_MOUSE_UP && gui_event_button(ev)==1 && drag==1 && !dirty {
                let w=engine_window(e);
                let d=engine_focus_at(e,gui_event_x(ev)*engine_width(e)/en_max(1,gui_width(w)),
                    gui_event_y(ev)*engine_height(e)/en_max(1,gui_height(w)));
                if d {focus=d;dirty=1;h_print(2,h_cat3("Focus ",h_int(d)," mm\n"));}
            }
            if kind==GUI_MOUSE_UP && gui_event_button(ev)==1 {drag=0;}
            ev=engine_poll(e);
        }
        if !engine_running(e) {return 1;}
        if w0!=engine_width(e) || h0!=engine_height(e) {dirty=1;}
        let window=engine_window(e);let dx=gui_key(window,7)-gui_key(window,4);
        let dz=gui_key(window,26)-gui_key(window,22);let now=gui_ticks();
        let step=render__limit(now-last,1,32);last=now;
        let active=0;
        if fps {
            if !engine_fps_sample(fps) {return 0;}
            active=engine_fps_moving(fps);
            if active {focus=0;dirty=1;}
        }else {
            if dx && dz {step=en_max(1,step*707/1000);}
            let sx=render__limit(side+dx*step,-900,900);
            let sz=render__limit(advance+dz*step,-450,900);
            active=turned || sx!=side || sz!=advance;
            if active {side=sx;advance=sz;dirty=1;}
        }
        if active!=moving {engine_interacting(e,active);moving=active;dirty=1;}
        if dirty {
            if !kitchen_window(k,curtains,fill) || !kitchen_light(e,hour) ||
               (fps && !kitchen_walk_lens(fps,walk_zoom)) ||
               (!fps && !kitchen_frame(e,view,zoom,side,advance,pan,tilt)) || !engine_render(e) {return 0;}
            dirty=0;sample=0;
        }else if !sample && engine_refining(e) {
            if !engine_render(e) {return 0;}
        }
        if photo {
            count=samples;if !count {count=engine_photo_samples(e);}
            if count==1 {
                if !engine_capture(e,output) {return 0;}
                h_print(2,h_cat3("Saved ",output,"\n"));
            }else {sample=1;}
        }
        if sample {
            if !render_photo_step(e,output,sample-1,count,aperture,focus,softness) {return 0;}
            if sample==count {sample=0;}else {sample=sample+1;}
        }else if !moving && !engine_refining(e) {gui_wait(250);}
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let w=h_number(b_option(argc,argv,"--width","1280"));
    let h=h_number(b_option(argc,argv,"--height",h_int(w*5/8)));
    let samples=h_number(b_option(argc,argv,"--samples","0"));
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
    h_assert(samples>=0 && samples<=256 && softness<=500 && aperture<=10000,"invalid photo settings");
    let e=engine_open(title,w,h,4096,backend);h_assert(e,"cannot create engine");
    if !title {engine_profile(e,ENGINE_FULL,16667);}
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
