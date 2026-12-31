import "room.flex";
import "daylight.flex";
import "breakfast.flex";
import "furniture.flex";
import "leaves.flex";

// The native and browser hosts start with the same daylight and camera.
global KITCHEN_SUN=867;
global KITCHEN_EXPOSURE=1220;
global KITCHEN_HAZE=54;
global KITCHEN_FORWARD=575;
global KITCHEN_RADIUS=825;
global KITCHEN_OCCLUSION=1480;
global KITCHEN_BOUNCE=348;

// Scene context contains the engine, loose lemon and four pairs of
// curtain groups. The cloth meshes stay resident between edits.
fn kitchen_engine(k) {return load64(k);}
fn kitchen_roll(k,angle) {
    // Roll the loose lemon, including its stem and leaf, in local space.
    return k && engine_rotation(kitchen_engine(k),load64(k+8),0,angle,92000);
}
fn kitchen_window(k,curtains,fill) {
    if !k || curtains<0 || curtains>3 || fill<0 || fill>2 {return 0;}
    let e=kitchen_engine(k);
    let i=0;
    while i<8 {
        let flags=ENGINE_HIDDEN;if i/2==curtains {flags=0;}
        if !engine_flags(e,load64(k+16+i*8),flags) {return 0;}
        i=i+1;
    }
    // Vary the power of the cool window and adjoining room against two
    // warm reflections from the oak and the sill. Keep the sun, exposure
    // and surface colours fixed so the three settings are comparable.
    let sky=270;let room=134;let oak=16;let sill=43;
    if !fill {sky=360;room=186;oak=0;sill=0;}
    if fill==2 {sky=146;room=66;oak=40;sill=103;}
    // Vary the incoming daylight with the open area of the window.
    // The renderer handles occlusion of both the sun and the panels.
    let light=100;
    if !curtains {light=52;}else if curtains==1 {light=74;}else if curtains==3 {light=107;}
    return engine_softbox(e,0,-2560,1840,1860,0,1620,1860,2350,1480,0,0x9bc2ff,6300,sky*light/100) &&
        engine_softbox(e,1,100,1050,1300,100,2700,900,2600,1250,0,0xffcb97,3900,oak*light/100) &&
        engine_softbox(e,2,1950,2180,3700,-400,1210,680,2220,1910,0,0xa5ccff,6300,room) &&
        engine_softbox(e,3,-1550,1330,2570,300,2610,170,1400,950,0,0xffcf95,5480,sill*light/100);
}
fn kitchen_light(e,hour) {
    // Sweep from the backsplash, across the table and towards the viewer.
    if hour<0 || hour>1000 {return 0;}
    let z=575-hour;let height=304+fixed3_sin(hour*123)/5850;
    return engine_sun_colour(e,0xff0000+((170+hour*32/1000)<<8)+88+hour*52/1000) &&
        engine_sun(e,-1000,height,z,302,3950);
}
fn kitchen_camera(e,shot,zoom) {
    return kitchen_slide(e,shot,zoom,0,0);
}
// Start in the open aisle. The close-up cameras can sit inside furniture.
fn kitchen_walk(e) {
    let f=engine_fps_create(e);
    if !f || !kitchen_camera(e,0,1000) || !engine_fps_from_view(f) ||
       !engine_fps_body(f,190,1800,1680) || !engine_fps_speed(f,1850) ||
       !engine_fps_collision(f,1) || !kitchen_walk_lens(f,1000) {return 0;}
    return f;
}
fn kitchen_walk_lens(f,zoom) {
    return zoom>=500 && zoom<=3000 && engine_fps_lens(f,1450*zoom,30,35000);
}
// Move the eye and target together, parallel to the floor. This keeps
// the direction and focal length of each of the four compositions.
fn kitchen_slide(e,shot,zoom,side,advance) {
    return kitchen_frame(e,shot,zoom,side,advance,0,0);
}
// A drag tilts the lens in place. Keep the bounded dolly of each shot
// separate from Walk, which needs a clear starting position for collisions.
fn kitchen_frame(e,shot,zoom,side,advance,pan,tilt) {
    if shot<0 || shot>3 || zoom<500 || zoom>3000 {return 0;}
    let focal=2490;let x=1470;let y=1680;let z=4940;let u= -770;let v=1310;let w=1290;
    if shot==1 {x=220;y=1490;z=3830;u= -1970;v=1470;w=1690;focal=2430;}
    if shot==2 {x=815;y=1330;z=3410;u= -117;v=985;w=1940;focal=3430;}
    if shot==3 {x= -870;y=1500;z=3770;u= -180;v=1340;w=510;focal=2740;}
    let dx=u-x;let dz=w-z;let length=fixed3_root(dx*dx+dz*dz);
    let a=(dx*advance-dz*side)/length;let b=(dz*advance+dx*side)/length;
    if pan || tilt {
        let f=engine_fps_create(e);
        let yaw=fixed3_atan2_mdeg(dx,-dz)+pan%360000;
        let pitch=fixed3_atan2_mdeg(v-y,length)+game_clamp(tilt,-75000,75000);
        return f && engine_fps_position(f,x+a,y,z+b) &&
            engine_fps_lens(f,focal*zoom,50,35000) && engine_fps_angles(f,yaw,pitch);
    }
    return engine_camera(e,x+a,y,z+b,u+a,v,w+b,focal*zoom,50,35000);
}
fn kitchen_focus(shot) {
    if shot==1 {return 3120;}
    if shot==2 {return 1690;}
    if shot==3 {return 3210;}
    return 3880;
}
fn kitchen_build(e) {
    let k=engine_buffer(80);if !k {return 0;}
    ki_failed=0;store64(k,e);
    engine_limits(e,340,0,536870912,60);
    engine_effects(e,ENGINE_OCCLUSION|ENGINE_POST|ENGINE_SHADOW,2048,KITCHEN_EXPOSURE);
    engine_background(e,0xfffffb);
    engine_indirect(e,KITCHEN_RADIUS,KITCHEN_OCCLUSION,KITCHEN_BOUNCE);
    engine_haze(e,KITCHEN_HAZE,KITCHEN_FORWARD);
    engine_sun_radius(e,6);
    ki_materials(e);
    ki_room(e);
    if !ki_probe(e) || !ki_garden(e) {ki_failed=1;}
    let i=0;
    while i<4 {
        let drawn=1000;if !i {drawn=0;}if i==1 {drawn=405;}if i==3 {drawn=1370;}
        store64(k+16+i*16,ki_curtain(e,1,drawn));
        store64(k+24+i*16,ki_curtain(e,-1,drawn));
        i=i+1;
    }
    ki_shelves(e);ki_boards(e);ki_utensils(e);ki_kettle(e);ki_pendant(e,50,2070);
    let table=ki_table(e);let lemon=ki_breakfast(e,table);
    store64(k+8,lemon);ki_plants(e,table,lemon);
    ki_chair(e,875,2735,15500);
    if ki_failed || !kitchen_window(k,2,1) || !kitchen_light(e,KITCHEN_SUN) ||
        !kitchen_camera(e,0,1000) {return engine_buffer_free(k,80);}
    return k;
}
fn kitchen_dispose(k) {return engine_buffer_free(k,80);}
