// flexscript examples/render/orrery.flex --capture meridian.png
import "orrery-scene.flex";
import "photo.flex";

fn or_stat(e,name,field) {
    h_print(2,name);h_print(2,h_int(engine_stat(e,field)));return 0;
}
fn or_stats(e) {
    if engine_photo_method(e)==ENGINE_PATH_TRACED && engine_stat(e,ENGINE_SAMPLES) {
        h_print(2,engine_photo_method_name(e));
        or_stat(e,"  instances ",ENGINE_INSTANCES);or_stat(e,"  triangles ",ENGINE_TRIANGLES);
    }else {
        h_print(2,engine_backend_name(e));
        if engine_stat(e,ENGINE_SAMPLES) && engine_photo_method(e)==ENGINE_RASTERIZED {
            h_print(2,h_cat3("  raster (",engine_photo_reason_name(e),")"));
        }else {
            h_print(2,h_cat("  ",engine_preview_method_name(e)));
            or_stat(e,"  dispatches ",ENGINE_DISPATCHES);
        }
        or_stat(e,"  visible ",ENGINE_VISIBLE);or_stat(e,"  draws ",ENGINE_DRAW_CALLS);
    }
    or_stat(e,"  transforms ",ENGINE_TRANSFORMS);or_stat(e,"  uploaded B ",ENGINE_UPLOAD_BYTES);
    or_stat(e,"  geometry B ",ENGINE_GEOMETRY_BYTES);or_stat(e,"  GPU B ",ENGINE_GPU_BYTES);
    or_stat(e,"  plan us ",ENGINE_PLAN_US);or_stat(e,"  frame us ",ENGINE_FRAME_US);
    if engine_stat(e,ENGINE_SAMPLES) {
        or_stat(e,"  samples ",ENGINE_SAMPLES);or_stat(e,"  linear ",ENGINE_LINEAR_SAMPLES);
        or_stat(e,"  exposure us ",ENGINE_EXPOSURE_US);
    }
    h_print(2,"\n");return 0;
}
// Supply the actual mechanism and camera at each instant of the shutter.
// The engine integrates the lit scene, including the moving reflections.
fn or_motion(e,buffer,samples,aperture,focus,softness,shutter,time,tour,shot) {
    let i=0;
    while i<samples {
        let t=(time+8000+engine_shutter_offset(i,samples,shutter))%8000;
        if !orrery_pose(e,t) || !orrery_view(e,shot,t*tour,-1,0,0,1000) ||
           !engine_shutter_sample(e,buffer,i,samples,aperture,focus,softness) {return 0;}
        i=i+1;
    }
    return 1;
}
fn or_live(e,offset,tour,lighting,shot,output) {
    let start=gui_ticks();let time=offset;let paused=0;let dirty=1;
    let down=0;let moved=0;let px=0;let py=0;
    let inspect= -1;let yaw=0;let pitch=0;let zoom=1000;
    let want=0;let focus=0;let sample=0;let count=0;
    while engine_running(e) {
        let w=engine_width(e);let h=engine_height(e);
        let event=engine_poll(e);
        while event {
            let kind=gui_event_kind(event);let key=gui_event_code(event);
            if kind==GUI_EXPOSE || kind==GUI_RESIZE {dirty=1;}
            if kind==GUI_MOUSE_DOWN {down=1;moved=0;px=gui_event_x(event);py=gui_event_y(event);}
            let click=kind==GUI_MOUSE_UP && down && !moved;
            let window=engine_window(e);
            let point=click && (gui_key(window,225) || gui_key(window,229));
            if point || (kind==GUI_KEY_DOWN && key==19 && !gui_event_repeat(event)) {
                paused=1;engine_profile(e,ENGINE_FULL,16667);dirty=1;want=1+point;
            }else if click ||
               (kind==GUI_KEY_DOWN && key==44 && !gui_event_repeat(event)) {
                if paused {start=gui_ticks()-time+offset;}
                paused=!paused;dirty=1;
                let profile=ENGINE_ADAPTIVE;if paused {profile=ENGINE_FULL;}
                engine_profile(e,profile,16667);
            }
            if kind==GUI_MOUSE_UP || (kind==GUI_FOCUS && !key) {
                if down && moved {
                    engine_interacting(e,0);
                    if paused {engine_profile(e,ENGINE_FULL,16667);}
                    dirty=1;
                }
                down=0;
            }
            let dx=0;let dy=0;let dz=0;
            if kind==GUI_MOUSE_MOVE && down {
                dx=gui_event_x(event)-px;dy=gui_event_y(event)-py;
                if moved || dx*dx+dy*dy>9 {
                    if !moved {
                        if paused {engine_profile(e,ENGINE_ADAPTIVE,16667);}
                        engine_interacting(e,1);
                    }
                    moved=1;px=gui_event_x(event);py=gui_event_y(event);
                }
                else {dx=0;dy=0;}
            }
            if kind==GUI_WHEEL {dz=gui_event_dy(event)*80;}
            if kind==GUI_KEY_DOWN {
                if key==GUI_KEY_LEFT {dx=25;}if key==GUI_KEY_RIGHT {dx= -25;}
                if key==GUI_KEY_UP_ARROW {dy=25;}if key==GUI_KEY_DOWN_ARROW {dy= -25;}
                if key==15 && !gui_event_repeat(event) {lighting=(lighting+1)%3;orrery_light(e,lighting);dirty=1;}
                if key==21 || (key==25 && !gui_event_repeat(event)) {
                    if key==21 {shot=0;}else {shot=(shot+1)%4;}
                    inspect= -1;yaw=0;pitch=0;zoom=1000;dirty=1;
                }
            }
            if dx || dy || dz {
                if inspect<0 {inspect=0;if tour {inspect=time;}}
                yaw=render__limit(yaw-dx*155,-60000,60000);
                pitch=render__limit(pitch+dy*155,-15000,60000);
                zoom=render__limit(zoom+dz,800,2300);dirty=1;
            }
            event=engine_poll(e);
        }
        if !engine_running(e) {return 1;}
        if !paused {time=offset+gui_ticks()-start;dirty=1;}
        if dirty || w!=engine_width(e) || h!=engine_height(e) {
            orrery_pose(e,time);
            if !orrery_view(e,shot,time*tour,inspect,yaw,pitch,zoom) || !engine_render(e) {return 0;}
            dirty=0;sample=0;
        }else if !sample && engine_refining(e) {
            if !engine_render(e) {return 0;}
        }
        if want && paused {
            focus=orrery_focus(shot);
            if want==2 {
                let window=engine_window(e);
                focus=engine_focus_at(e,px*engine_width(e)/en_max(1,gui_width(window)),
                                        py*engine_height(e)/en_max(1,gui_height(window)));
            }
            if focus {
                count=engine_photo_samples(e);
                if count>1 {sample=1;}
                else if !engine_capture(e,output) {h_print(2,"Photo failed\n");}
            }else {h_print(2,"Choose a visible surface to focus\n");}
        }
        want=0;
        if sample {
            let pupil=58;if shot {pupil=19;}
            if !render_photo_step(e,output,sample-1,count,pupil,focus,85) {
                h_print(2,"Photo failed\n");dirty=1;sample=0;
            }else if sample==count {sample=0;}
            else {sample=sample+1;}
        }
        if paused && !sample && !dirty && !engine_refining(e) {gui_wait(250);}
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let width=h_number(b_option(argc,argv,"--width","1280"));
    let height=h_number(b_option(argc,argv,"--height",h_int(width*5/8)));
    let output=b_option(argc,argv,"--capture","meridian.png");
    let frames=h_number(b_option(argc,argv,"--frames","1"));
    let offset=h_number(b_option(argc,argv,"--time","0"));
    let step=h_number(b_option(argc,argv,"--step","40"));
    let samples=h_number(b_option(argc,argv,"--samples","0"));
    let shutter=h_number(b_option(argc,argv,"--shutter","0"));
    let shot=h_number(b_option(argc,argv,"--view","0"));
    let pupil="58";let target=h_int(orrery_focus(shot));
    if shot {pupil="19";}
    let aperture=h_number(b_option(argc,argv,"--aperture",pupil));
    let focus=h_number(b_option(argc,argv,"--focus",target));
    let softness=h_number(b_option(argc,argv,"--softness","85"));
    let lighting=h_number(b_option(argc,argv,"--light","0"));
    let title=0;let backend=ENGINE_AUTO;let raw=0;let tour=0;let i=1;
    while i<argc {
        let arg=load64(argv+i*8);
        if h_equal(arg,"--live") {title="Meridian  /  Flexscript";}
        if h_equal(arg,"--software") {backend=ENGINE_SOFTWARE;}
        if h_equal(arg,"--raw") {raw=1;}
        if h_equal(arg,"--tour") {tour=1;}
        i=i+1;
    }
    h_assert(frames>0 && samples<=256 && lighting<=2 && shot<=3 && shutter<=1000 &&
        !(shutter && samples==1) && !(title && (raw || samples>1 || shutter)),"invalid frame or sampling options");
    let e=engine_open(title,width,height,2048,backend);h_assert(e,"cannot open the renderer");
    h_assert(orrery_scene(e) && orrery_light(e,lighting),"cannot build the orrery");
    if title {
        let ok=or_live(e,offset,tour,lighting,shot,output);
        engine_close(e);h_assert(ok,"live rendering failed");return 0;
    }
    engine_profile(e,ENGINE_FULL,16667);
    if !samples && shutter {samples=12;}
    if !samples && (raw || frames>1) {samples=1;}
    let buffer=0;let bytes=width*height*4;
    if (raw || shutter) && samples>1 {buffer=engine_buffer(bytes);h_assert(buffer,"frame buffer allocation failed");}
    i=0;
    while i<frames {
        let time=offset+i*step;
        orrery_pose(e,time);h_assert(orrery_view(e,shot,time*tour,-1,0,0,1000),"camera failed");
        if shutter {h_assert(or_motion(e,buffer,samples,aperture,focus,softness,shutter,time,tour,shot),"moving exposure failed");}
        else if buffer {h_assert(engine_expose(e,buffer,samples,aperture,focus,softness),"exposure failed");}
        else if !raw && i==frames-1 && samples!=1 {
            h_assert(engine_photo(e,output,samples,aperture,focus,softness),"exposure failed");
        }else {h_assert(engine_render(e),"render failed");}
        if !i || i==frames-1 {or_stats(e);}
        if raw {
            let p=buffer;if !p {p=engine_rgba(e);}
            h_assert(p && h_write(1,p,bytes)==bytes,"frame stream failed");
        }
        i=i+1;
    }
    if !raw && samples==1 {h_assert(engine_capture(e,output),"capture failed");}
    if !raw && shutter {h_assert(comp_png(output,buffer,width,height),"photo write failed");}
    if buffer {engine_buffer_free(buffer,bytes);}
    engine_close(e);return 0;
}
