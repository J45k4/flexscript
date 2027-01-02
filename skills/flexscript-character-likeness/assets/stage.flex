// Retained turntable shared by the standalone photo tool and Wasm viewer.
import "engine";
import "human";
import "likeness.flex";

global LOOK_SHEET=0;
global LOOK_BODY=1;
global LOOK_PORTRAIT=2;
global LOOK_CROP=3;
global LOOK_CAST=4;
global LOOK_TRAVEL=5;

// 0 e, 8 bytes, 16 count, 24 current mode, 32 floor, 40 active, 48 view,
// 56 action, 64..159 records, 160..255 front skins, 256..351 rear skins,
// 352..543 contact shadows, 544 shared shadow material, 552 ground mesh,
// 560..583 center X, Y and visible height in thousandths of a sheet pixel.
global look_bytes=584;

// The in-place pose and the stage path use one clock. A lap consists of
// two straight sections and two half circles, each two strides long.
fn look_period(view,action) {
    if view==LOOK_TRAVEL {
        if action!=HUMAN_WALK && action!=HUMAN_JOG {return 0;}
        return 8*human_period(action);
    }
    return human_period(action);
}

fn look_registration(s,field) {
    if !s || field<0 || field>2 {return 0;}
    return load64(s+560+field*8);
}
fn look_skin(s,i,back) {
    if !s || i<0 || i>=load64(s+16) || (back!=0 && back!=1) {return 0;}
    return load64(s+160+i*8+back*96);
}
fn look_free(s) {
    if !s {return 0;}
    let i=0;
    while i<24 {
        likeness_free(load64(s+160+i*8));
        if load64(s+352+i*8) {engine_remove(load64(s),load64(s+352+i*8));}
        i=i+1;
    }
    if load64(s+32) {engine_remove(load64(s),load64(s+32));}
    return engine_buffer_free(s,look_bytes);
}
fn look_open(e,data,bytes) {
    if !e {return 0;}
    let n=likeness_validate(data,bytes);if !n {return 0;}
    let s=engine_buffer(look_bytes);if !s {return 0;}
    render__view_zero(s,look_bytes);store64(s,e);store64(s+8,data);store64(s+16,n);store64(s+24,-1);
    let i=0;let a=data+32;
    while i<n {store64(s+64+i*8,a);i=i+1;a=a+lk_u32(a);}
    return s;
}
fn look_light(s,mode) {
    let e=load64(s);if mode==load64(s+24) {return 1;}
    if mode==LIKENESS_REFERENCE {
        if load64(s+32) && !engine_flags(e,load64(s+32),ENGINE_HIDDEN) {return 0;}
        if !engine_effects(e,0,0,1000) || !engine_background(e,lk_u32(load64(s+8)+28)) ||
           !engine_sun(e,0,1,1,0,0) {return 0;}
    }else {
        if !load64(s+32) {
            let floor=engine_add(e,0,engine_backdrop(e,4200,2950),engine_pbr(e,0xccc6be,0,925,0,0,0));
            if !floor || !engine_position(e,floor,0,-2,0) {return 0;}
            store64(s+32,floor);
        }
        let ambient=416;let exposure=818;let strength=404;
        if mode==LIKENESS_CLAY {ambient=143;exposure=773;strength=584;}
        if !engine_flags(e,load64(s+32),ENGINE_NO_SHADOW) ||
           !engine_effects(e,ENGINE_POST|ENGINE_SHADOW,1024,exposure) ||
           !engine_background(e,0xe9e5e0) || !engine_sun(e,-1100,1070,1410,ambient,strength) ||
           !engine_sun_colour(e,0xfff4e8) || !engine_sun_radius(e,265) ||
           !engine_softbox(e,0,-1820,2810,1830,0,1250,0,1770,1630,0,0xffefdf,5050,330) ||
           !engine_softbox(e,1,1480,2110,-1470,0,1350,0,1260,1850,0,0xe1ecff,4510,590) ||
           !engine_softbox(e,2,1720,1980,1690,0,1430,0,1750,1870,0,0xf5f8ff,4800,194) ||
           !engine_softbox(e,3,155,190,2240,0,1380,0,2040,1420,0,0xfff2e7,4300,112) {return 0;}
    }
    store64(s+24,mode);return 1;
}
// A shallow contact ellipse grounds an orthographic reference. Studio
// and clay views receive actual scene shadows on the curved backdrop.
fn look_ground(s,slot,show,x,y,z) {
    let e=load64(s);let q=s+352+slot*8;let id=load64(q);
    if !show || load64(s+24)!=LIKENESS_REFERENCE {
        return !id || engine_flags(e,id,ENGINE_HIDDEN);
    }
    if !load64(s+544) {
        let rgba=engine_buffer(256*128*4);if !rgba {return 0;}
        let i=0;
        while i<256*128 {
            let dx=render__abs(i%256-128);let dy=i/256-64;
            let t=en_max(0,1000-dx*dx/16-dy*dy/4);
            let spot=en_max(0,1000-(dx-43)*(dx-43)*2-(dy-20)*(dy-20)*2);
            let a=53*t*t/1000000+83*spot*spot/1000000;
            store8(rgba+i*4,74);store8(rgba+i*4+1,60);store8(rgba+i*4+2,46);
            store8(rgba+i*4+3,a);i=i+1;
        }
        let tex=engine_texture(e,rgba,256,128);engine_buffer_free(rgba,256*128*4);
        let mat=engine_cutout(e,engine_surface(e,0xffffff,255,tex,1000,0),-1);
        let ground=engine_plane(e,924,746,1,1);
        if !mat || !ground {return 0;}
        store64(s+544,mat);store64(s+552,ground);
    }
    if !id {
        id=engine_add(e,0,load64(s+552),load64(s+544));if !id {return 0;}
        store64(q,id);
    }
    return engine_flags(e,id,ENGINE_NO_SHADOW|ENGINE_NO_COLLISION) &&
        engine_rotation(e,id,6100,0,0) && engine_position(e,id,x,y+27,z-206);
}
fn look_mm(x) {if x<0 {return (x-500)/1000;}return (x+500)/1000;}
fn look_pose(s,index,back,show,ux,uy,turn,action,ms,gaze,travel) {
    let e=load64(s);let skin=look_skin(s,index,back);
    if !show {
        if !look_ground(s,index+back*12,0,0,0,0) {return 0;}
        if !skin {return 1;}
        return engine_flags(e,human_root(likeness_person(skin)),ENGINE_HIDDEN);
    }
    if !skin {
        let design=0;
        if back {design=likeness_person(look_skin(s,index,0));}
        skin=lk_attach(e,load64(s+64+index*8),design);
        if !skin {return 0;}
        store64(s+160+index*8+back*96,skin);
    }
    let p=likeness_person(skin);
    let uz=0;
    if travel {
        // Keep the planted foot fixed on each straight. Travel exactly
        // two strides along each arc, facing the tangent throughout.
        let period=human_period(action);
        let stride=human_stride_mm(p,action)*1000;
        let radius=stride*636620/1000000;
        let t=ms%(period*4);let heading=90000;
        let u=stride*(t-period)/period;let v=radius;
        if t>=2*period {
            let a=(t-2*period)*90000/period;
            u=stride+radius*fixed3_sin(a)/1000000;
            v=radius*fixed3_cos(a)/1000000;heading=heading+a;
        }
        if ms%(period*8)>=period*4 {u= -u;v= -v;heading=heading+180000;}
        let c=fixed3_cos(turn);let d=fixed3_sin(turn);
        ux=(u*c+v*d)/1000000;uz=(v*c-u*d)/1000000;
        turn=turn+heading;
    }
    let x=look_mm(ux);let y=look_mm(uy);let z=look_mm(uz);
    if !look_ground(s,index+back*12,1,x,y,z) {return 0;}
    if !engine_flags(e,human_root(p),0) || !human_place(p,x,y,z,180000-turn-back*180000) ||
       !engine_submm_offset(e,human_root(p),ux-x*1000,uy-y*1000,uz-z*1000) ||
       !human_look(p,gaze,0) || !likeness_mode(skin,load64(s+24)) {return 0;}
    if human_action(p)!=action && !human_play(p,action) {return 0;}
    return human_sample(p,ms) && likeness_sync(skin);
}
// Orthographic in the registered view, perspective for independent lighting.
fn look_frame(s,index,view,mode,turn,pitch,zoom,action,ms,gaze) {
    if !s || index<0 || index>=load64(s+16) || view<0 || view>LOOK_TRAVEL || mode<0 || mode>2 ||
       (view==LOOK_TRAVEL && !look_period(view,action)) ||
       action<0 || action>HUMAN_WAVE || ms<0 || ms>1000000000000 || gaze< -75000 || gaze>75000 ||
       pitch< -65000 || pitch>65000 || zoom<300 || zoom>4000 || !look_light(s,mode) {return 0;}
    let e=load64(s);let data=load64(s+8);let w=engine_width(e);let h=engine_height(e);
    let unit=lk_u32(data+24);let sy=lk_u32(data+20);let sx=lk_u32(data+16);
    let hero=load64(s+64+index*8);let height=lk_u32(hero+16);
    let half=height*56/100;let wide=height*24/100;let cx=0;let cy=height/2;let cz=0;
    let spacing=838;
    if action==HUMAN_WAVE || action==HUMAN_JOG {wide=height*39/100;spacing=1240;half=height*64/100;cy=height*54/100;}
    if view==LOOK_CROP {half=height*311/1000;cy=height*757/1000;wide=half*735/1000;}
    if view==LOOK_PORTRAIT {
        half=lk_u32(hero+72)*unit*76/100000;wide=half*92/100;
        cy=(lk_u32(hero+52)-lk_u32(hero+68))*unit/1000;
        let off=(lk_u32(hero+64)-lk_u32(hero+48))*unit/1000;
        cx=off*fixed3_cos(turn)/1000000;cz= -off*fixed3_sin(turn)/1000000;
    }
    if view==LOOK_SHEET {
        half=(sy*unit+1000)/2000;wide=(sx*unit+1000)/2000;
        cy=((2*lk_u32(hero+52)-sy)*unit+1000)/2000;
    }
    if view==LOOK_CAST {
        wide=spacing*load64(s+16)/2+72;half=0;let k=0;
        while k<load64(s+16) {half=en_max(half,lk_u32(load64(s+64+k*8)+16)*56/100);k=k+1;}
        cy=half*9/10;
        if action>=HUMAN_WALK {wide=wide+135;half=half+76;}
    }
    let i=0;
    while i<load64(s+16) {
        let a=load64(s+64+i*8);let x=0;let y=0;
        if view==LOOK_SHEET {
            x=(2*lk_u32(a+48)-sx)*unit/2;y=cy*1000-(2*lk_u32(a+52)-sy)*unit/2;
        }
        if view==LOOK_CAST {x=(2*i+1-load64(s+16))*spacing*500;}
        let visible=view==LOOK_CAST || view==LOOK_SHEET || i==index;
        let time=ms;
        if view==LOOK_CAST && (action==HUMAN_WALK || action==HUMAN_JOG) {
            time=(ms+human_period(action)*(i*3%8)/8)%human_period(action);
        }
        if !look_pose(s,i,0,visible,x,y,turn,action,time,gaze,view==LOOK_TRAVEL) {return 0;}
        if !look_pose(s,i,1,view==LOOK_SHEET && lk_u32(a+60)!=0,
            (2*lk_u32(a+56)-sx)*unit/2,cy*1000-(2*lk_u32(a+60)-sy)*unit/2,turn,action,ms,gaze,0) {return 0;}
        i=i+1;
    }
    if view==LOOK_TRAVEL {
        let stride=human_stride_mm(likeness_person(look_skin(s,index,0)),action);
        let radius=stride*636620/1000000;
        let depth=radius+stride*render__abs(fixed3_sin(turn))/1000000;
        wide=wide+radius+stride*render__abs(fixed3_cos(turn))/1000000;
        half=half+depth*render__abs(fixed3_sin(pitch))/1000000;
        if mode!=LIKENESS_REFERENCE {half=half+depth/5;}
    }
    half=en_max(1,en_max(half,wide*h/w)*1000/zoom);
    store64(s+40,index);store64(s+48,view);store64(s+56,action);
    if mode==LIKENESS_REFERENCE {
        // The optional comparison layer uses the same camera as the rig.
        // No source image is bound to the engine or included in a capture.
        let px=lk_u32(hero+48)*1000+cx*1000000/unit;
        let py=lk_u32(hero+52)*1000-cy*1000000/unit;
        if view==LOOK_SHEET {px=sx*500;py=sy*500;}
        store64(s+560,px);store64(s+568,py);store64(s+576,half*2000000/unit);
        let dz=fixed3_cos(pitch)*7/1000;let dy=fixed3_sin(pitch)*7/1000;
        return engine_ortho(e,cx,cy+dy,cz+dz,0,-dy,-dz,half,32000);
    }
    let dist=en_max(760,half*5);
    return engine_orbit_camera(e,cx,cy,cz,0,pitch,dist,dist*1000000/half,8,48000);
}
