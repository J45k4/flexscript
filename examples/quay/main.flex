// Laituri 09 — solo practice and direct multiplayer in a cargo terminal.
import "engine";
import "network.flex";
import "hud.flex";
import "fields.flex";
import "crew.flex";
import "weapons.flex";
import "camera.flex";

global q_eye=0;
global q_impact=0;
global q_full=0;
global q_exit=0;
global q_capture=0;
global q_left=0;
global q_right_key=0;
global q_front=0;
global q_back=0;
global q_low=0;
global q_live_scene=0;
global q_solo_ammo=0;
global q_use=0;
global q_fire=0;
global q_focus_aim=0;
global q_fps=0;
global q_fps_since=0;
global q_frames=0;
global q_fps_on=1;
global q_net_active=0;
global q_blend_dt=16;

fn q_build(e) {
    q_live_scene=e;q_wall_count=0;
    if engine_backend(e)==ENGINE_SOFTWARE {engine_fit(e,1280,720);}
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,2048,1000);
    engine_profile(e,ENGINE_FULL,16667);
    h_assert(quay_field(e,q_live_field),"arena construction failed");
    if !q_small_map {h_assert(quay_objectives(e),"objective construction failed");}
    q_grid_init();
    h_assert(quay_crew(e),"crew construction failed");
    q_eye=engine_group(e,0);
    h_assert(q_eye && quay_guns(e,q_eye),"weapon construction failed");
    h_assert(qt_build(e),"tracer construction failed");
    q_impact=engine_add(e,0,engine_sphere(e,46,8),engine_pbr(e,0xffbb39,0,800,0,4600,0));
    return q_impact!=0;
}
fn q_world(e) {
    if !q_alloc() || !qn_init() {return 0;}
    q_ammo=alloc(32);q_solo_ammo=q_ammo;qn_local_ammo=q_ammo;
    if q_ammo<=0 || !q_build(e) {return 0;}
    q_round();q_mode=0;return 1;
}
fn q_arena(field) {
    if q_live_field==field {return 1;}
    q_live_field=field;
    engine_close(q_live_scene);
    let e=engine_create(1280,720,4096,ENGINE_AUTO);
    h_assert(e && q_build(e),"could not change map");
    return 1;
}
fn q_preview(field) {
    if q_live_field!=field {
        q_arena(field);q_ammo=q_solo_ammo;q_round();q_mode=0;
    }
    return 1;
}
fn q_remote(e,k) {
    // In first person omit the watched body, showing our fallen body instead.
    let eye=qn_me;if q_watch>=0 {eye=q_watch;}
    let i=qn_other(eye,k);let p=qn_slot(i);
    let death=0;if qn_respawn(i) {death=render__limit(1+(3000-qn_respawn(i))*2,1,1000);}
    let x=load64(p+40);let z=load64(p+56);let jump=load64(p+192);
    if !qn_host {
        let dx=x-load64(p+376);let dz=z-load64(p+384);
        if load64(p+392) && dx*dx+dz*dz<1500000 {
            let mix=en_min(q_blend_dt*30,1000);
            x=x-dx*(1000-mix)/1000;z=z-dz*(1000-mix)/1000;
        }
        en_vec(p+376,x,z,qn_present(i));
    }
    return quay_remote(e,k,qn_present(i),x,z,-load64(p+64),load64(p+72),load64(p+200),
        en_min(1000,load64(p+152)*4),load64(p+120)>0,death,load64(p+184),
        jump*(670-jump)/205,load64(p+88),qn_color(i));
}
fn q_draw_traces(e) {
    let eye=0;
    if q_duel {eye=qn_me;}
    if q_watch>=0 {eye=q_watch;}
    let i=0;let posed=0;
    while i<6 {
        let muzzle=0;
        if load64(qt_record(i)+8) {
            // Read the animated muzzle after recoil, strafing and crouching.
            if !posed {if !en_world(e) {return 0;}posed=1;}
            let id=qg_flame;
            if i!=eye {id=quay_remote_muzzle(i-(i>eye));}
            muzzle=engine_world_position(e,id);
            if !muzzle {return 0;}
        }
        if !qt_pose(e,i,i==eye,muzzle,q_view_x,q_view_y,q_view_z) {return 0;}
        i=i+1;
    }
    return 1;
}
fn q_view(e) {
    if !q_camera_view(e,q_eye,q_blend_dt) {return 0;}
    if q_spark {
        engine_position(e,q_impact,q_sx,q_sy,q_sz);
        engine_scale(e,q_impact,100+q_spark*11);
    }
    engine_flags(e,q_impact,ENGINE_NO_SHADOW|((!q_spark)*ENGINE_HIDDEN));
    let objective=0;if q_duel {objective=qn_game;}
    if !q_small_map && !quay_objective_pose(e,objective,qn_bomb_site,q_time) {return 0;}
    let i=0;
    while i<5 {
        let b=q_foes+i*96;
        if q_duel {
            if !q_remote(e,i) {return 0;}
        }else if q_small_map && i>0 {
            quay_remote(e,i,0,0,0,0,0,0,0,0,0,0,0,0,0);
        }else if !quay_bot_pose(e,i,load64(b),load64(b+8),load64(b+24),load64(b+32),
           load64(b+40),load64(b+48)>0,load64(b+56)) {return 0;}
        i=i+1;
    }
    return q_draw_traces(e);
}
// Draw the scene offscreen, then composite the interface at a fixed
// logical size so window resizing never changes the aiming point.
fn q_draw(e) {
    if !q_view(e) || !engine_render(e) {return 0;}
    let w=engine_width(e);let h=engine_height(e);let p=engine_rgba(e);
    if !p || !gui_clear(q_window,0x05101b) || !gui_pixels(q_window,p,w,h,w*4,w*h*4) {return 0;}
    q_hud();
    if q_fps_on && q_mode==1 && q_fps {
        q_rect_at(584,664,112,30,q_ink,185);
        q_right(q_small,q_numstr(q_fps),637,670,q_teal);q_text(q_small,"FPS",646,670,q_paper);
    }
    if q_capture {
        let data=engine_buffer(1280*720*4);
        let ok=gui_read_pixels(q_window,data,1280*4,1280*720*4) && comp_png(q_capture,data,1280,720);
        engine_buffer_free(data,1280*720*4);q_capture=0;
        if !ok {return 0;}
    }
    return gui_present(q_window);
}
fn q_stop_controls() {
    q_trigger=0;q_tap=0;q_aiming=0;
    q_left=0;q_right_key=0;q_front=0;q_back=0;q_low=0;q_use=0;q_fire=0;q_focus_aim=0;
    qn_actions=0;qn_pending=0;qn_held=0;return 1;
}
fn q_release() {
    gui_relative_mouse(q_window,0);qn_tab=0;return q_stop_controls();
}
fn qn_leave() {
    q_release();q_camera_reset();qn_ui_reset();qn_clear();qn_game=0;q_net_active=0;
    q_wins=0;q_losses=0;
    q_arena(q_chosen_field(q_solo_mode));q_ammo=q_solo_ammo;q_round();q_mode=0;return 1;
}
fn qn_setup() {qn_leave();qn_phase=1;return 1;}
fn q_start() {
    if !qn_phase && !q_mode {q_preview(q_chosen_field(q_solo_mode));}
    if !qn_phase && !q_mode && q_solo_mode>=0 {
        return qn_practice(q_solo_mode,q_solo_team);
    }
    if !gui_relative_mouse(q_window,1) {return 0;}
    if q_mode==2 {q_mode=1;}else {q_round();}
    return 1;
}
fn q_key(key,down,repeat) {
    if repeat {return 0;}
    if !down {
        if key==4 {q_left=0;}if key==7 {q_right_key=0;}
        if key==26 {q_front=0;}if key==22 {q_back=0;}
        if key==224 || key==6 {q_low=0;}
        if key==8 {q_use=0;}if key==43 {qn_tab=0;}
        return 0;
    }
    if key==41 {
        if q_mode==1 {q_mode=2;q_release();}
        else if qn_phase==4 {q_start();}
        else if qn_phase {qn_leave();}
        else {q_exit=1;}
    }else if key==68 {q_full=!q_full;gui_fullscreen(q_window,q_full);}
    else if key==60 {q_fps_on=!q_fps_on;}
    else if key==16 {qs_muted=!qs_muted;}
    else if qn_phase && qn_phase!=4 {return 0;}
    else if q_duel && q_dead() {
        if q_mode==2 && (key==40 || key==44) {q_start();}
        if q_mode==1 && key==43 {qn_tab=1;}
    }
    else if key==30 || key==31 {if q_duel {qn_weapon=key-30;}else {q_select(key-30);}}
    else if key==20 {if q_duel {qn_weapon=1-qn_weapon;}else {q_select(1-q_weapon);}}
    else if q_mode!=1 {
        if key==40 || key==44 {q_start();}
    }else {
        if key==4 {q_left=1;}if key==7 {q_right_key=1;}
        if key==26 {q_front=1;}if key==22 {q_back=1;}
        if key==224 || key==6 {q_low=1;}
        if key==8 {q_use=1;}if key==43 {qn_tab=1;}
        if key==21 {if q_duel {qn_actions=qn_actions|2;}else {q_reload();}}
        if key==44 && !q_jump && !q_low {if q_duel {qn_actions=qn_actions|1;}else {q_jump=1;}}
    }
    return 1;
}
fn q_input(ev) {
    let kind=gui_event_kind(ev);
    if kind==GUI_QUIT {q_exit=1;return 1;}
    if gui_event_window(ev)!=q_window {return 0;}
    if kind==GUI_CLOSE {q_exit=1;}
    if kind==GUI_FOCUS && !gui_event_code(ev) && q_mode==1 {q_mode=2;q_release();}
    if kind==GUI_MOUSE_MOVE || kind==GUI_MOUSE_DOWN {q_mx=gui_event_x(ev);q_my=gui_event_y(ev);}
    if (q_mode!=1 || qn_phase) && qn_ui_event(ev) {return 1;}
    if kind==GUI_KEY_DOWN || kind==GUI_KEY_UP {
        q_key(gui_event_code(ev),kind==GUI_KEY_DOWN,gui_event_repeat(ev));
    }
    if q_duel && q_dead() {
        if q_mode==1 && kind==GUI_MOUSE_DOWN && gui_event_button(ev)==1 {q_watch_next();}
        return 1;
    }
    if kind==GUI_WHEEL && gui_event_dy(ev) {if q_duel {qn_weapon=1-qn_weapon;}else {q_select(1-q_weapon);}}
    if q_mode==1 {
        if kind==GUI_MOUSE_MOVE {q_look(gui_event_dx(ev),gui_event_dy(ev));}
        if kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_UP {
            let down=kind==GUI_MOUSE_DOWN;
            if gui_event_button(ev)==1 {
                if q_duel {q_fire=down;if down {qn_actions=qn_actions|4;}}
                else {q_trigger=down;if down {q_tap=1;}}
            }
            if gui_event_button(ev)==3 {q_aiming=down;q_focus_aim=down;}
        }
    }
    return 1;
}
fn q_online(now,dt) {
    // Age the previous frame before installing newly received shots.
    if qn_phase==4 && !qn_host {qt_tick(dt);}
    if !qn_offline && qn_phase>=2 {qn_receive(now);}
    if qn_phase==1 && !qnu_join {q_preview(q_chosen_field(qn_game));}
    if qn_phase==3 && !q_net_active {q_preview(qn_field);}
    if qn_phase==4 {
        if !q_net_active {
            q_arena(qn_field);q_duel=1;q_net_active=1;qn_ready=0;q_spark=0;
            q_release();q_mode=2;
            if gui_focused(q_window) {q_start();}
        }
        qn_held=q_left+2*q_right_key+4*q_back+8*q_front+16*q_low+32*q_fire+64*q_focus_aim+128*q_use;
        if q_mode!=1 || q_dead() {q_stop_controls();}
        if !qn_offline || q_mode==1 {qn_local_step(now,dt);}
        else if !qn_ready {qn_local_step(now,0);}
    }else if qn_phase>=2 && !qn_host {qn_send_input(now);}
    if !qn_offline && qn_phase>=3 && qn_host {qn_broadcast(now);}
    if q_net_active && qn_phase!=4 {
        q_release();q_net_active=0;q_mode=0;q_duel=0;qn_ready=0;
        q_ammo=q_solo_ammo;q_round();q_mode=0;
    }
    return 1;
}
fn q_run(e) {
    let ev=gui_event();let last=en_clock(e);let carry=0;
    q_fps_since=last;
    while !q_exit {
        while gui_poll(ev) {q_input(ev);}
        if q_exit {return 1;}
        let now=en_clock(q_live_scene);
        carry=carry+render__limit(now-last,0,160000);last=now;
        let dt=carry/1000;carry=carry%1000;q_blend_dt=dt;
        if qn_phase {q_online(now/1000,dt);}
        else if !q_mode {q_preview(q_chosen_field(q_solo_mode));}
        else if q_mode==1 || q_mode==3 {
            while dt>0 {
                let step=en_min(16,dt);let active=q_mode==1;
                q_tick(step,q_right_key-q_left,q_front-q_back,q_low);
                if active && q_mode==3 {q_release();}
                dt=dt-step;
            }
        }
        if q_dead() {q_stop_controls();}
        q_camera_tick(q_blend_dt);qs_mix();
        if !q_draw(q_live_scene) {return 0;}
        let end=en_clock(q_live_scene);
        if q_mode!=1 {q_frames=0;q_fps_since=end;q_fps=0;}
        else {
            q_frames=q_frames+1;
            if end-q_fps_since>=500000 {
                q_fps=(1000000*q_frames+(end-q_fps_since)/2)/(end-q_fps_since);
                q_fps_since=end;q_frames=0;
            }
        }
        let wait=8;if q_mode!=1 && (qn_phase!=4 || qn_offline) {wait=28;}
        wait=wait-(end-now)/1000;if wait>0 {gui_wait(wait);}
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);let menu=0;let aim=0;let mute=0;let bench=0;
    let i=1;
    while i<argc {
        let a=load64(argv+i*8);
        if h_equal(a,"--capture") && i+1<argc {i=i+1;q_capture=load64(argv+i*8);}
        if h_equal(a,"--menu") {menu=1;}
        if h_equal(a,"--field") && i+1<argc {
            i=i+1;q_live_field=render__limit(h_number(load64(argv+i*8)),0,4);
            if q_live_field>=3 {q_aim_choice=q_live_field;q_solo_mode=3;}
            else {q_field_choice=q_live_field;}
        }
        if h_equal(a,"--m4") {q_weapon=1;}
        if h_equal(a,"--aim") {aim=1;}
        if h_equal(a,"--mute") {mute=1;}
        if h_equal(a,"--benchmark") {bench=1;}
        i=i+1;
    }
    let test=q_capture || bench;
    let e=engine_create(1280,720,4096,ENGINE_AUTO);h_assert(e,"renderer initialization");
    if engine_backend(e)==ENGINE_SOFTWARE {engine_fit(e,1280,720);}
    h_assert(q_world(e),"scene initialization");
    let w=gui_open("Laituri 09",1280,720,GUI_HIDDEN|GUI_RESIZABLE);
    h_assert(w && gui_canvas_open(w,0),"SDL window");
    h_assert(q_hud_open(w) && qn_ui_init(),"SDL2_ttf fonts");
    if test {
        if !menu {q_mode=1;}q_aim=aim*1000;
        h_assert(q_draw(e),"capture");h_print(1,engine_backend_name(e));h_print(1,"\n");
        if bench {
            let t=gui_ticks();i=0;
            while i<60 {
                q_look(1,0);q_tick(16,0,0,0);h_assert(q_draw(e),"live frame");i=i+1;
            }
            h_print(1,h_cat3("60 frames in ",h_int(gui_ticks()-t)," ms\n"));
        }
    }else {
        qs_muted=mute;qs_open();
        h_assert(q_draw(e),"first frame");gui_show(w,1);
        let ok=q_run(e);q_release();qs_close();h_assert(ok,"drawing failed");
    }
    qnet_stop();q_hud_close();gui_close(w);engine_close(q_live_scene);gui_quit();return 0;
}
