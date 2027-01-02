// A fitting room shared by the desktop and browser examples. Only input,
// presentation and the file picker live outside this Flexscript scene.
import "engine";
import "human";

global ATELIER_BODY=0;
global ATELIER_FACE=1;
global ATELIER_CAST=2;
global ATELIER_SHEET=3;
global ATELIER_PAIR=4;
// Four independent designs and one linked rear view. The extra rig is
// constructed only for a turnaround and never owns a separate profile.
fn atelier_slot(s,i) {return load64(s+96+i*8);}
fn atelier_engine(s) {return load64(s);}
fn atelier_person(s) {return atelier_slot(s,load64(s+32));}
fn atelier_shape(p,height,shoulders,hips,legs,arms,muscle,fat,chest) {
    return human_height(p,height) && human_shoulders(p,shoulders) && human_hips(p,hips) &&
        human_set(p,HUMAN_LEGS,legs) && human_set(p,HUMAN_ARMS,arms) && human_muscle(p,muscle) &&
        human_body_fat(p,fat) && human_set(p,HUMAN_CHEST,chest);
}
fn atelier_face(p,jaw,cheeks,eyes,nose,smile,skin,hair,colour,iris,beard,frames) {
    return human_set(p,HUMAN_JAW,jaw) && human_set(p,HUMAN_CHEEKS,cheeks) && human_set(p,HUMAN_EYES,eyes) &&
        human_set(p,HUMAN_NOSE,nose) && human_set(p,HUMAN_SMILE,smile) && human_set(p,HUMAN_SKIN,skin) &&
        human_hair(p,hair) && human_set(p,HUMAN_HAIR_COLOUR,colour) && human_set(p,HUMAN_IRIS,iris) &&
        human_set(p,HUMAN_BEARD,beard) && human_set(p,HUMAN_GLASSES,frames);
}
fn atelier_features(p,width,opening,brow,nose,mouth) {
    return human_set(p,HUMAN_FACE_WIDTH,width) && human_set(p,HUMAN_EYE_OPENING,opening) &&
        human_set(p,HUMAN_BROW_ANGLE,brow) && human_set(p,HUMAN_NOSE_WIDTH,nose) &&
        human_set(p,HUMAN_MOUTH_WIDTH,mouth);
}
fn atelier_dress(p,top,bottom,shoes,cloth,trousers,leather,trim) {
    return human_wear(p,top) && human_wear(p,bottom) && human_wear(p,shoes) &&
        human_set(p,HUMAN_TOP_COLOUR,cloth) && human_set(p,HUMAN_BOTTOM_COLOUR,trousers) &&
        human_set(p,HUMAN_SHOE_COLOUR,leather) && human_set(p,HUMAN_ACCENT,trim);
}
// A look is a group of ordinary wardrobe edits. The build, face and
// current pose are independent, so each piece can be exchanged afterwards.
fn atelier_outfit(p,i) {
    if !p || i<0 || i>=4 {return 0;}
    human_clear_accessories(p);
    if i==0 {
        return atelier_dress(p,HUMAN_FLIGHT,HUMAN_CARGO,HUMAN_HIGH_TOPS,0x354f59,0x42434b,0x342f2d,0xf3ddba) &&
            human_set(p,HUMAN_HAT,HUMAN_CAP) && human_set(p,HUMAN_BAG,HUMAN_SLING) &&
            human_set(p,HUMAN_GLOVES,1) && human_set(p,HUMAN_WATCH,1) && human_set(p,HUMAN_PRINT,HUMAN_SUNSET);
    }
    if i==1 {
        return atelier_dress(p,HUMAN_FIELD_SHIRT,HUMAN_WORKWEAR,HUMAN_BOOTS,0x9b442f,0x433832,0x352923,0xd7c6a9) &&
            human_set(p,HUMAN_VEST,HUMAN_UTILITY_VEST) && human_set(p,HUMAN_WATCH,1) &&
            human_set(p,HUMAN_GEAR_COLOUR,0x373231);
    }
    if i==2 {
        return atelier_dress(p,HUMAN_UNIFORM,HUMAN_CARGO,HUMAN_BOOTS,0x28324c,0x30374a,0x232226,0xe29d3f) &&
            human_set(p,HUMAN_WATCH,1) && human_set(p,HUMAN_BELT,HUMAN_DUTY_BELT) &&
            human_set(p,HUMAN_GEAR_COLOUR,0x211e22);
    }
    return atelier_dress(p,HUMAN_OVERSHIRT,HUMAN_LINEN,HUMAN_HIGH_TOPS,0xc58a44,0xd7c6ab,0x403833,0x476976) &&
        human_set(p,HUMAN_BAG,HUMAN_TOTE) && human_set(p,HUMAN_JEWELLERY,1) &&
        human_set(p,HUMAN_BASE_COLOUR,0xffefd2) && human_set(p,HUMAN_BELT,HUMAN_LEATHER_BELT);
}
fn atelier_reset(s) {
    let i=load64(s+32);let p=atelier_person(s);
    if !atelier_outfit(p,i) {return 0;}
    if i==0 {
        return atelier_shape(p,1810,374,311,528,1000,453,156,206) &&
            atelier_face(p,640,327,415,564,667,0xc98964,HUMAN_HAIR_TOUSLED,0x271b15,0x59402a,HUMAN_STUBBLE,0) &&
            atelier_features(p,278,403,566,462,608) &&
            human_set(p,HUMAN_AGE,274);
    }
    if i==1 {
        return atelier_shape(p,1840,411,344,519,985,713,246,190) &&
            atelier_face(p,905,316,540,764,437,0xc8825c,HUMAN_HAIR_TOUSLED,0x302318,0x475548,HUMAN_STUBBLE,0) &&
            atelier_features(p,664,477,593,862,700) &&
            human_set(p,HUMAN_AGE,813);
    }
    if i==2 {
        return atelier_shape(p,1730,332,321,542,985,330,162,610) &&
            atelier_face(p,315,559,449,454,589,0xc5825a,HUMAN_HAIR_BUN,0x291e1a,0x483022,0,0) &&
            atelier_features(p,185,535,564,493,514) &&
            human_set(p,HUMAN_AGE,207);
    }
    return atelier_shape(p,1660,311,329,540,966,218,194,531) &&
        atelier_face(p,362,706,536,239,843,0xe6a681,HUMAN_HAIR_KNOT,0x673c28,0x774627,0,0) &&
        atelier_features(p,392,658,377,269,339) &&
        human_set(p,HUMAN_AGE,143);
}
fn atelier_select(s,i) {
    if !s || i<0 || i>=4 {return 0;}
    store64(s+32,i);return atelier_person(s);
}
fn atelier_light(s,mode) {
    if !s || mode<0 || mode>2 {return 0;}
    let e=atelier_engine(s);let bg=0xefe9e1;let warm=0xfff6ea;let key=0xfff1dd;let fill=0xe0e9ff;
    let rim=0xffe6ca;let x= -1290;let ambient=436;let sun=342;
    if mode==1 {
        bg=0x323346;key=0xffd4bd;fill=0xb3caff;rim=0x79ceff;
        warm=0xeed6ff;x=730;ambient=205;sun=345;
    }
    if mode==2 {
        bg=0xd4a182;warm=0xffbc75;key=0xffe6cc;fill=0xffced6;rim=0xff9060;
        x= -1300;ambient=300;sun=880;
    }
    store64(s+88,mode);
    if !mode {
        // A broad, low reflector keeps the eye sockets and the underside
        // of a cap readable even when the preview has no diffuse bounce.
        return engine_background(e,bg) && engine_tint(e,load64(s+80),bg) &&
            engine_sun(e,x,1080,1670,ambient,sun) && engine_sun_colour(e,warm) && engine_sun_radius(e,415) &&
            engine_softbox(e,0,-1840,3040,1580,0,1240,0,1570,1290,0,key,5300,221) &&
            engine_softbox(e,1,1320,2450,-1260,0,1360,0,1390,1700,0,rim,4750,840) &&
            engine_softbox(e,2,2000,2120,1580,0,1280,0,1680,1710,0,fill,4350,130) &&
            engine_softbox(e,3,169,-180,1790,0,1390,0,2510,1790,0,0xffefea,4620,226);
    }
    return engine_background(e,bg) && engine_tint(e,load64(s+80),bg) &&
        engine_sun(e,x,880,640,ambient,sun) && engine_sun_colour(e,warm) && engine_sun_radius(e,140) &&
        engine_softbox(e,0,-1330,2450,1950,0,1260,0,1650,1800,0,key,4850,630) &&
        engine_softbox(e,1,1220,2200,-1450,0,1260,0,1250,1600,0,rim,3320,1850) &&
        engine_softbox(e,2,1510,1720,1810,0,1210,0,1260,1340,0,fill,4070,680) &&
        engine_softbox(e,3,0,95,1620,0,1560,0,2330,1180,0,warm,4360,108);
}
fn atelier_stage(s) {
    let e=atelier_engine(s);
    let sweep=engine_backdrop(e,5200,2030);
    let bg=engine_add(e,0,sweep,engine_pbr(e,0xffffff,0,990,0,278,0));
    if !bg || !engine_position(e,bg,0,-1,0) || !engine_flags(e,bg,ENGINE_NO_SHADOW) {return 0;}
    store64(s+80,bg);
    return engine_effects(e,ENGINE_POST|ENGINE_SHADOW,1024,1015) &&
        engine_indirect(e,66,280,230) && atelier_light(s,0);
}
fn atelier_view(s,view,turn,pitch,zoom) {
    if !s || view<0 || view>ATELIER_PAIR || pitch< -12000 || pitch>48000 || zoom<600 || zoom>2200 {return 0;}
    store64(s+40,view);store64(s+48,turn%360000);store64(s+56,pitch);store64(s+64,zoom);
    return 1;
}
fn atelier_action(s,action,fade) {
    if !s || action<0 || action>HUMAN_WAVE || fade<0 || fade>1000 {return 0;}
    let i=0;
    while i<5 {
        if !human_fade(atelier_slot(s,i),action,fade) {return 0;}
        i=i+1;
    }
    store64(s+72,action);return 1;
}
// Reuse each profile and rig while changing outfits and framing. A solo
// session pays the construction cost for a second person only on demand.
fn atelier_frame(s,ms) {
    if !s || ms<0 || ms>1000000000000 {return 0;}
    let e=atelier_engine(s);let view=load64(s+40);let i=0;
    let p=atelier_person(s);let height=human_get(p,HUMAN_HEIGHT);
    let action=load64(s+72);let pitch=load64(s+56);
    // Reserve room for a raised hand or a running stride. Keep the
    // distance fixed throughout each clip so the camera never pumps.
    let width=game_max(470,human_radius(p)+175);
    if action==HUMAN_JOG {width=game_max(width,height*37/100);}
    if action==HUMAN_WAVE {width=game_max(width,height*38/100);}
    let spacing=798;let extra=0;
    if action==HUMAN_WAVE {spacing=1030;extra=240;}
    if action==HUMAN_JOG {spacing=1060;extra=214;}
    if view==ATELIER_CAST {height=0;width=spacing*2+59+extra/2;}
    if view==ATELIER_SHEET {height=0;width=5*spacing/2+47+extra;}
    if view==ATELIER_PAIR {spacing=game_max(spacing+extra,width*2-116);width=spacing/2+width;}
    while i<5 {
        let actor=atelier_slot(s,i);
        let visible=actor==p || (view==ATELIER_CAST && i<4) || view==ATELIER_SHEET || (view==ATELIER_PAIR && i==4);
        if visible {
            let x=0;let yaw=180000-load64(s+48);
            if view==ATELIER_CAST {x=(i*2-3)*spacing/2;}
            if view==ATELIER_SHEET {
                x=(i-1)*spacing;
                if !i {x= -2*spacing-extra;}
                if i==4 {x= -spacing;}
            }
            if view==ATELIER_PAIR {x= -spacing/2;if i==4 {x=spacing/2;}}
            if i==4 {
                let subject=p;if view==ATELIER_SHEET {subject=atelier_slot(s,0);}
                if !human_copy(actor,subject) {return 0;}
                yaw=yaw+180000;
            }
            height=game_max(height,human_get(actor,HUMAN_HEIGHT));
            if !human_place(actor,x,0,0,yaw) {return 0;}
            if !human_root(actor) {
                if !human_attach(actor,e) {return 0;}
                let target=engine_group(e,human_bone(actor,HUMAN_HEAD));
                if !target || !engine_position(e,target,0,81,0) {return 0;}
                store64(s+136+i*8,target);
            }
            if !human_sample(actor,ms) {return 0;}
        }
        if human_root(actor) && !engine_flags(e,human_root(actor),ENGINE_HIDDEN*(!visible)) {return 0;}
        i=i+1;
    }
    let y=height/2+14;let half=height*59/100;
    if view==ATELIER_CAST || view==ATELIER_SHEET {half=height*577/1000;}
    if view==ATELIER_FACE {half=254*height/1750;width=167;}
    half=game_max(half,width*engine_height(e)/engine_width(e));
    let focal=6250000;if view>=ATELIER_CAST {focal=9100000;}
    let distance=half*focal/1000/load64(s+64);
    if view==ATELIER_FACE {
        return engine_track(e,load64(s+136+load64(s+32)*8),0,pitch,distance,focal,10,48000);
    }
    return engine_orbit_camera(e,0,y,0,0,pitch,distance,focal,10,48000);
}
fn atelier_free(s) {
    if s {
        let e=atelier_engine(s);let i=0;
        while i<5 {human_free(atelier_slot(s,i));i=i+1;}
        engine_buffer_free(s,176);engine_close(e);
    }
    return 0;
}
fn atelier_scene(e) {
    if !e {return 0;}
    let s=engine_buffer(176);
    if !s {engine_close(e);return 0;}
    store64(s,e);let i=0;
    while i<5 {
        store64(s+96+i*8,human_create());
        if !atelier_slot(s,i) || (i<4 && (!atelier_select(s,i) || !atelier_reset(s))) {return atelier_free(s);}
        i=i+1;
    }
    if !atelier_select(s,0) || !atelier_stage(s) || !atelier_view(s,0,-8500,1100,1000) ||
       !atelier_action(s,HUMAN_IDLE,0) {return atelier_free(s);}
    return s;
}
fn atelier_create(w,h) {return atelier_scene(engine_create(w,h,1152,ENGINE_AUTO));}
