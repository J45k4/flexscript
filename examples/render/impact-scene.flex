// Impact, a small retained destruction scene shared by native and Wasm.
// The application chooses the shape, blast timing, materials and sounds.
import "engine";
import "engine/destruction.flex";

fn impact_engine(scene){return load64(scene);}
fn impact_arena(scene){return load64(scene+8);}
fn impact_hits(scene){return load64(scene+48);}
fn impact_time(scene){return destruction_tick(impact_arena(scene));}
fn impact_count(scene){return destruction_count(load64(scene+16));}
fn impact_rest(scene){return destruction_resting(impact_arena(scene));}
fn impact_audio(scene){return load64(scene+80);}
fn impact_part(e,mesh,mat,x,y,z){
    let node=engine_add(e,0,mesh,mat);if !node {return 0;}
    return engine_position(e,node,x,y,z);
}
fn impact_bay(e){
    let wall=engine_pbr(e,0x213341,350,490,0,0,0);
    let dark=engine_pbr(e,0x152731,610,530,0,0,0);
    let stripe=engine_material(e,0xf09135);
    let white=engine_surface(e,0xc0eaff,255,0,2200,250);
    let amber=engine_surface(e,0xff6d22,255,0,3500,200);
    let rib=engine_box(e,225,12900,490);
    let slab=engine_box(e,2250,13600,800);
    let bar=engine_box(e,110,7400,80);
    let light=engine_box(e,1600,55,60);
    let stud=engine_box(e,145,35,410);
    let rail=engine_box(e,25000,480,540);
    let i= -5;
    while i<=5 {
        let x=i*2280;
        if !impact_part(e,slab,wall,x,5900,-10800) || !impact_part(e,rib,dark,x-1140,6100,-10350) ||
           !impact_part(e,light,amber,x,620,-10300) {return 0;}
        if i%2 && !impact_part(e,bar,white,x,5600,-10300) {return 0;}
        i=i+1;
    }
    if !impact_part(e,rail,dark,0,1450,-10250) || !impact_part(e,rail,dark,0,9700,-10250) {return 0;}
    let side=engine_box(e,600,11000,26000);let bench=engine_box(e,550,680,13000);
    let floor=engine_box(e,12800,200,6000);let walk=engine_box(e,7000,200,24800);
    let post=engine_box(e,150,1850,150);let lens=engine_box(e,151,145,151);
    let sign= -1;
    while sign<=1 {
        if !impact_part(e,side,wall,sign*12400,5400,0) || !impact_part(e,bench,dark,sign*9350,340,0) ||
           !impact_part(e,floor,dark,0,-100,sign*9400) || !impact_part(e,walk,dark,sign*9900,-100,0) {return 0;}
        i= -7;
        while i<=7 {
            if !impact_part(e,stud,stripe,sign*6700,18,i*800) {return 0;}
            if i%6==0 {
                if !impact_part(e,post,dark,sign*7500,925,i*800) || !impact_part(e,lens,amber,sign*7500,1780,i*800) {return 0;}
            }
            i=i+1;
        }
        sign=sign+2;
    }
    return 1;
}
// Two short procedural effects. Send these to the same point-source
// mixer as any recorded clip. The host can discard or play the PCM.
fn impact_clip(frames,seed){
    let pcm=alloc(frames*2);let i=0;let low=0;let deep=0;
    while i<frames {
        seed=(seed*1664525+1013904223)&4294967295;
        let noise=(seed>>16)-32768;
        low=low+(noise-low)/7;deep=deep+(low-deep)/28;
        let value=deep*5+low/2;
        if i<frames/9 {value=value+noise/3;}
        let decay=(frames-i)*1000/frames;
        game_short(pcm+i*2,game_clamp(value*decay*decay/1000000,-32768,32767));i=i+1;
    }
    return sa_clip(pcm,frames,24000,-1);
}
fn impact_view(scene,angle,elevation){
    let radius=13600*fixed3_cos(elevation)/1000000;
    let x=radius*fixed3_sin(angle)/1000000;let z=radius*fixed3_cos(angle)/1000000;
    let y=2700+13600*fixed3_sin(elevation)/1000000;
    sa_listener(load64(scene+56),x,y,z,-angle);
    return engine_camera(impact_engine(scene),x,y,z,0,2700,0,2330000,100,65000);
}
fn impact_sync(scene){
    let e=impact_engine(scene);let arena=impact_arena(scene);let g=destruction_surface(arena);
    let i=0;
    while i<impact_count(scene){
        if !engine_update_fragment(e,load64(scene+128+i*8),arena,i) {return 0;}
        i=i+1;
    }
    if destruction_ground_version(g)!=load64(scene+88) || destruction_wave_version(g)!=load64(scene+96) {
        i=0;
        while i<4 {
            if !engine_update_ground_tile(e,load64(scene+384+i*8),g,i%2,i/2) {return 0;}
            i=i+1;
        }
        store64(scene+88,destruction_ground_version(g));store64(scene+96,destruction_wave_version(g));
    }
    let flash=game_max(0,20-impact_time(scene));if !impact_time(scene) {flash=0;}
    return engine_emitter(e,2,0,700,0,0xff7c28,10500,800,flash*flash*38);
}
fn impact_reset(scene){
    let arena=impact_arena(scene);let d=load64(scene+16);
    // Reset the adaptive resolution as well as the physical state.
    engine_profile(impact_engine(scene),ENGINE_ADAPTIVE,16667);
    destruction_ground_reset(destruction_surface(arena));destruction_reset(arena);
    store64(scene+48,0);sa_reset(load64(scene+56));
    if destruction_spawn_all(arena,d,0,600,0,48000)!=0 {return 0;}
    return impact_sync(scene);
}
fn impact_create(w,h){
    let e=engine_create(w,h,192,ENGINE_AUTO);if !e {return 0;}
    let scene=gr_zero(alloc(416),416);let g=destruction_ground(64,-6400,-6400);
    let arena=destruction_world(32,1024,g);let d=destruction_create(32);
    game_vector(scene,e,arena,d);
    let pit=destruction_pit(2350,1480);store64(scene+24,pit);game_vector(scene+104,0,220,0);
    let m=sa_create(24000,16);sa_propagation(m,343000,128);sa_range(m,4500,60000);
    store64(scene+56,m);store64(scene+64,impact_clip(16000,1447));store64(scene+72,impact_clip(5200,2437));
    store64(scene+80,alloc(1600));
    // Revolve a faceted spindle, then fracture it before the first frame.
    let profile=alloc(9*8);
    game_vector(profile,0,1060,1250);game_vector(profile+24,1300,1300,1300);
    game_vector(profile+48,1250,1060,0);
    if !destruction_begin_profile(d,profile,9,5600,12,30,30,726) ||
       destruction_prepare(d,512)!=1 || destruction_spawn_all(arena,d,0,600,0,48000)!=0 {engine_close(e);return 0;}
    engine_background(e,0x182833);engine_sun(e,-820,1120,440,180,1590);
    engine_sun_colour(e,0xffecd4);engine_sun_radius(e,48);
    engine_effects(e,ENGINE_POST|ENGINE_SHADOW,1024,920);engine_haze(e,21,200);
    engine_softbox(e,0,-3800,6500,2300,0,1500,0,3000,5000,0,0xffb180,12600,970);
    engine_softbox(e,1,4200,6800,-5000,0,1800,0,2400,5000,0,0x87ceff,14000,1780);
    let mat=engine_pbr(e,0x8097a4,510,490,170,0,0);
    let deck=engine_pbr(e,0x333434,220,650,0,0,0);
    let i=0;
    while i<4 {
        let node=engine_ground_tile(e,g,i%2,i/2,deck);if !node {engine_close(e);return 0;}
        store64(scene+384+i*8,node);i=i+1;
    }
    if !impact_bay(e) {engine_close(e);return 0;}
    i=0;
    while i<impact_count(scene){
        let node=engine_add_fragment(e,arena,i,mat);if !node {engine_close(e);return 0;}
        store64(scene+128+i*8,node);i=i+1;
    }
    if !impact_view(scene,18000,14700) {engine_close(e);return 0;}
    return scene;
}
fn impact_step(scene){
    let arena=impact_arena(scene);let t=impact_time(scene);let m=load64(scene+56);
    let g=destruction_surface(arena);let pit=load64(scene+24);
    if !t {
        destruction_excavate(pit,g,0,0);destruction_kick(g,0,0,3500,4600);
        destruction_blast(arena,0,220,0,9000,9200000);
        sa_emit_at(m,load64(scene+64),scene+104,1350,700,6);
    }else if t<destruction_pit_ticks() {destruction_excavate_step(pit,t);}
    if !destruction_step(arena) {return 0;}
    let i=0;let best=0;
    while i<destruction_events(arena) {
        let hit=destruction_event(arena,i);
        if !best || destruction_impact_energy(hit)>destruction_impact_energy(best) {best=hit;}
        i=i+1;
    }
    store64(scene+48,impact_hits(scene)+i);
    if best {
        let energy=destruction_impact_strength(best);
        sa_emit_at(m,load64(scene+72),best,energy/2,1090-energy/4,3);
    }
    sa_mix(m,impact_audio(scene),400);return 1;
}
