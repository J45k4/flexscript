// The same assertions run as native code and in an import-free Wasm VM.
import "../../libs/game/spatial-audio.flex";
import "../../libs/game/controller.flex";

fn energy(p,n,side) {
    let a=0;let i=0;
    while i<n {a=a+as_abs(sa_s16(p+i*4+side));i=i+1;}
    return a;
}
fn equal_samples(a,b,n) {
    let i=0;
    while i<n*4 {if load8(a+i)!=load8(b+i) {return 0;}i=i+1;}
    return 1;
}
fn tone(size,period,loop) {
    let p=alloc(size*2);let i=0;
    while i<size {
        let v=8000;if i%period>=period/2 {v= -8000;}
        store8(p+i*2,v);store8(p+i*2+1,v>>8);
        i=i+1;
    }
    return sa_clip(p,size,24000,loop);
}
fn check_spatial(m,c,out) {
    let id=sa_play(m,c,2000,0,0,800,1000,1);
    if !id || sa_mix(m,out,512)!=512 {return 1;}
    if energy(out,512,2)<3*energy(out,512,0) || sa_s16(out) || !sa_s16(out+2) {return 2;}
    sa_listener(m,0,0,0,180000);
    sa_mix(m,out,512);
    if energy(out+1024,256,0)<3*energy(out+1024,256,2) {return 3;}
    sa_listener(m,0,0,0,0);
    if !sa_update(m,id,0,0,-2000,800,1000) {return 4;}
    sa_mix(m,out,1024);
    let near=energy(out+2048,512,0);
    if near<2000000 || as_abs(near-energy(out+2048,512,2))>2048 {return 5;}
    sa_update(m,id,0,14000,-2000,800,1000);sa_mix(m,out,1024);
    let far=energy(out+2048,512,0);
    if !far || far*3>=near {return 6;}
    if sa_play(m,c,0,0,40000,1000,1000,1) || sa_active(m)!=1 {return 7;}
    sa_update(m,id,0,0,-2000,800,1000);sa_occlude(m,id,1000);sa_mix(m,out,1024);
    if !energy(out+2048,512,0) || energy(out+2048,512,0)*5>=near {return 8;}
    sa_occlude(m,id,0);sa_mix(m,out,1024);
    if energy(out+2048,512,0)<near*9/10 {return 9;}
    sa_update(m,id,0,0,2000,800,1000);sa_mix(m,out,1024);
    if energy(out+2048,512,0)>=near*9/10 {return 10;}
    return 0;
}
fn check_voices(m,c,out) {
    sa_reset(m);
    let a=sa_play(m,c,-1000,0,0,600,1000,3);
    let b=sa_play(m,c,1000,0,0,600,1000,1);
    if !a || !b || a==b || sa_active(m)!=2 {return 11;}
    if sa_play(m,c,0,0,-100,1000,1000,0) || sa_play(m,c,10000,0,0,300,1000,1) {return 12;}
    sa_mix(m,out,512);
    if !energy(out,512,0) || energy(out,512,0)!=energy(out,512,2) {return 13;}
    let d=sa_play(m,c,0,0,-500,1000,1000,2);
    if !d || sa_voice(m,b) || sa_stop(m,b,0) || sa_update(m,b,0,0,0,1,1) || sa_occlude(m,b,20) {return 14;}
    if !sa_voice(m,a) || !sa_voice(m,d) || sa_active(m)!=2 {return 15;}
    if !sa_stop(m,a,10) || !sa_stop(m,d,0) || sa_active(m)!=1 {return 16;}
    sa_mix(m,out,239);if !sa_voice(m,a) {return 17;}
    sa_mix(m,out,1);if sa_active(m) {return 18;}
    let e=sa_play(m,c,100,0,0,1000,1000,1);
    sa_reset(m);if !sa_play(m,c,100,0,0,1000,1000,1) || sa_voice(m,e) {return 19;}
    return 0;
}
fn check_clips(m,out) {
    let c=tone(241,18,-1);
    sa_reset(m);sa_room(m,450,620);
    let id=sa_play(m,c,0,0,0,1000,2000,1);
    sa_mix(m,out,90);if !sa_voice(m,id) {return 20;}
    sa_mix(m,out,140);if sa_active(m) {return 21;}
    sa_mix(m,out,480);if energy(out,480,0) || energy(out,480,2) {return 22;}
    sa_mix(m,out,500);if !energy(out,500,0) || !energy(out,500,2) {return 23;}
    sa_reset(m);sa_mix(m,out,2048);
    if energy(out,2048,0) || energy(out,2048,2) {return 24;}
    as_stereo_s16(out,-1200,2054);sa_mix_over(m,out,1);
    if sa_s16(out)!= -1200 || sa_s16(out+2)!=2054 {return 25;}
    // An attack and a one-sample loop, including multiple wraps per step.
    c=tone(2,2,1);id=sa_play(m,c,0,0,0,1000,3900,2);
    sa_mix(m,out,360);
    if !sa_voice(m,id) || sa_s16(out+1400)> -7900 || sa_s16(out)<=0 {return 26;}
    return 0;
}
fn check_stream(c,out) {
    let a=sa_create(48000,4);let b=sa_create(48000,4);let other=alloc(8192);
    let old=as_rng;
    if sa_random(a,1000)!=sa_random(b,1000) || as_rng!=old {return 27;}
    sa_room(a,255,620);sa_room(b,255,620);
    let i=0;while i<4 {
        sa_play(a,c,1000,200,-545,4000,875,5);
        sa_play(b,c,1000,200,-545,4000,875,5);
        i=i+1;
    }
    sa_mix(a,out,2048);
    sa_mix(b,other,13);sa_mix(b,other+52,850);sa_mix(b,other+3452,1185);
    if !equal_samples(out,other,2048) {return 28;}
    i=0;
    while i<4096 {if as_abs(sa_s16(out+i*2))>32000 {return 29;}i=i+1;}
    return 0;
}
fn check_motion(m,c,out) {
    sa_reset(m);sa_listener(m,0,500,0,0);sa_room(m,0,0);
    if sa_doppler(m,0,500,0,0,0,1)!=1000 || sa_doppler(m,1000,500,0,0,0,17000)!=1000 ||
        sa_doppler(m,1000,500,0,34300,0,0)!=909 || sa_doppler(m,1000,500,0,-34300,0,0)!=1111 {return 40;}
    let id=sa_play(m,c,0,500,-6000,1000,1000,2);
    sa_mix(m,out,1024);let far=energy(out+2048,512,0);
    sa_radius(m,id,5000);sa_mix(m,out,1024);
    let wide=energy(out+2048,512,0);
    if wide<far*18/10 {return 41;}
    sa_duck(m,3,200);sa_mix(m,out,1024);
    if energy(out+2048,512,0)>wide/4 {return 42;}
    sa_duck(m,2,200);sa_mix(m,out,1024);
    if energy(out+2048,512,0)<wide*9/10 {return 43;}
    return 0;
}
fn check_wav() {
    // RIFF with an odd-length, padded JUNK chunk before the format.
    let p=alloc(64);
    store64(p,0x0000003246464952);store64(p+8,0x4b4e554a45564157);
    store64(p+16,1);store64(p+22,0x0000001020746d66);
    store64(p+30,0x00005dc000010001);store64(p+38,0x001000020000bb80);
    store64(p+46,0x0000000461746164);store64(p+54,0x80007fff);
    let c=sa_wav(p,58,-1);
    if !c || load64(c+8)!=2 || load64(c+16)!=24000 ||
        sa_s16(load64(c))!=32767 || sa_s16(load64(c)+2)!= -32768 {return 31;}
    if sa_wav(p,57,-1) || sa_wav(p,58,2) {return 32;}
    store8(p+32,2);if sa_wav(p,58,0) {return 33;}
    store8(p+32,1);store8(p+50,255);if sa_wav(p,58,0) {return 34;}
    return 0;
}
fn check_cover(m,c) {
    sa_reset(m);sa_listener(m,0,500,0,0);
    let walls=game_solids(4);
    game_solid(walls,-500,0, -3100,500,1000, -3000);
    game_solid(walls,-500,0, -1100,500,1000, -1000);
    let id=sa_play(m,c,0,500, -4000,400,1000,2);
    if sa_blocker(m,id,walls,50)!=2 {return 35;}
    sa_update(m,id,0,500, -1020,400,1000);
    if sa_blocker(m,id,walls,50) || !sa_blocker(m,id,walls,0) {return 36;}
    sa_update(m,id,0,3500, -4000,400,1000);
    if sa_blocker(m,id,walls,0) {return 37;}
    sa_listener(m,0,500, -4000,0);
    sa_update(m,id,0,500,0,400,1000);
    if sa_blocker(m,id,walls,50)!=1 {return 38;}
    store64(walls,0);if sa_blocker(m,id,walls,50) {return 39;}
    return 0;
}
fn check_waves(c,out) {
    // At the default 343 m/s, 17.15 m takes exactly 1200 frames at 24 kHz.
    let m=sa_create(24000,1);let p=game_vector(alloc(24),0,0,-17150);
    let source=sa_emitter(m,c,p,900,1000,3);
    if !source || !sa_emit(source) || sa_pending(m)!=1 || sa_active(m) {return 44;}
    game_vector(p,3430,0,0);
    sa_mix(m,out,1200);
    if energy(out,1200,0) || energy(out,1200,2) || sa_emitter_voice(source) {return 45;}
    sa_mix(m,out,1);
    let id=sa_emitter_voice(source);
    if !id || game_z(sa_voice(m,id))!= -17150 || sa_pending(m) || !sa_s16(out) {return 46;}
    // New emissions sample the moved source. Stop travels as well.
    if !sa_emit(source) {return 47;}
    sa_mix(m,out,240);
    if game_x(sa_voice(m,id)) {return 48;}
    sa_mix(m,out,1);
    if sa_emitter_voice(source)!=id || game_x(sa_voice(m,id))!=3430 {return 49;}
    if !sa_emit_stop(source,0) {return 50;}
    sa_mix(m,out,240);if !sa_voice(m,id) {return 51;}
    sa_mix(m,out,1);if sa_voice(m,id) {return 52;}

    // A later nearby impact can precede the muzzle wave. In-flight sounds
    // use no voice slots. Temporary contact positions may be reused at once.
    m=sa_create(24000,1);
    if sa_propagation(m,0,2) || sa_propagation(m,48000,0) || !sa_propagation(m,48000,2) {return 53;}
    if sa_sound_speed(m)!=48000 || sa_doppler(m,1000,0,0,4800,0,0)!=909 {return 70;}
    let short=tone(40,8,-1);
    game_vector(p,-2400,0,0);
    if !sa_emit_at(m,short,p,900,1000,1) || sa_emit_at(m,c,p,900,1000,1) {return 54;}
    sa_mix(m,out,100);
    game_vector(p,600,0,0);
    if !sa_emit_at(m,short,p,900,1000,1) || sa_emit_at(m,short,p,900,1000,1) {return 55;}
    game_vector(p,0,0,0);
    sa_mix(m,out,1101);
    if energy(out,300,2) || !sa_s16(out+1202) || sa_s16(out+1200) {return 56;}
    if !sa_s16(out+4400) || sa_s16(out+4402) || sa_pending(m) {return 57;}

    // Listener movement can intercept a wave early or postpone arrival.
    sa_reset(m);game_vector(p,0,0,-2400);
    source=sa_emitter(m,c,p,900,1000,3);
    sa_emit(source);sa_mix(m,out,100);
    sa_listener(m,0,0,-1800,0);sa_mix(m,out,200);
    if sa_active(m) || energy(out,200,0) {return 58;}
    sa_mix(m,out,1);if !sa_active(m) {return 59;}
    sa_emit(source);sa_reset(m);
    if sa_pending(m) || sa_emitter_voice(source) {return 60;}
    sa_emit(source);sa_mix(m,out,100);
    sa_listener(m,0,0,0,0);sa_mix(m,out,1100);
    if sa_active(m) || energy(out,1100,0) {return 61;}
    sa_mix(m,out,1);if !sa_active(m) {return 62;}
    // A newer, closer stop must suppress an older delayed loop start.
    // Conversely, an old stop must never cut off a new burst.
    sa_reset(m);sa_emit(source);sa_mix(m,out,8);
    game_vector(p,0,0,0);sa_emit_stop(source,0);sa_mix(m,out,1300);
    if sa_active(m) || sa_pending(m) {return 71;}
    game_vector(p,0,0,-2400);sa_emit_stop(source,0);
    game_vector(p,0,0,0);sa_emit(source);sa_mix(m,out,1300);
    if !sa_emitter_voice(source) || sa_pending(m) {return 72;}
    return 0;
}
fn check_emitters(c,out) {
    let a=sa_create(48000,2);let b=sa_create(48000,2);let other=alloc(8192);
    let p=game_vector(alloc(24), -450,600,0);
    sa_propagation(a,48000,4);sa_propagation(b,48000,4);
    let x=sa_emitter(a,c,p,950,840,4);let y=sa_emitter(b,c,p,950,840,4);
    sa_emit_for(x,10,2);sa_emit_for(y,10,2);
    sa_mix(a,out,300);sa_mix(b,other,300);
    sa_emit_for(x,10,2);sa_emit_for(y,10,2);
    // Arrivals at 750 and 1050. Renew the same loop and retire at 1626.
    sa_mix(a,out+1200,1748);
    sa_mix(b,other+1200,450);
    if sa_active(b) || energy(other,750,0) {return 63;}
    sa_mix(b,other+3000,300);let id=sa_emitter_voice(y);
    sa_mix(b,other+4200,575);
    if !id || id!=sa_emitter_voice(y) || sa_active(b)!=1 {return 64;}
    sa_mix(b,other+6500,423);
    if !equal_samples(out,other,2048) || sa_active(a) || sa_active(b) {return 65;}
    if sa_pending(a) || sa_pending(b) || !energy(out+3000,800,0) {return 66;}
    // A local voice stays immediate. Mixing over a bed preserves it up
    // to the exact arrival sample, including after a reset.
    sa_reset(a);sa_emit(x);
    if !sa_play(a,c,0,0,0,100,1000,5) {return 67;}
    sa_mix(a,out,1);if !sa_s16(out) || sa_emitter_voice(x) {return 68;}
    sa_reset(a);sa_emit(x);sa_zero(out,8192);
    as_stereo_s16(out+2996,123,456);
    sa_mix_over(a,out,1024);
    if sa_s16(out+2996)!=123 || sa_s16(out+2998)!=456 || !sa_s16(out+3000) {return 69;}
    return 0;
}
fn main() {
    let m=sa_create(24000,2);let out=alloc(8192);
    if !m || sa_create(7000,2) || sa_create(24000,0) || sa_create(24000,129) ||
        sa_clip(0,1,24000,0) || sa_clip(out,0,24000,0) || sa_clip(out,2,24000,2) ||
        sa_range(m,0,1) || sa_range(m,4,4) || sa_mix(m,out,-1) {return 30;}
    let c=tone(160,8,0);
    let r=check_spatial(m,c,out);if r {return r;}
    r=check_voices(m,c,out);if r {return r;}
    r=check_clips(m,out);if r {return r;}
    r=check_motion(m,c,out);if r {return r;}
    r=check_wav();if r {return r;}
    r=check_cover(m,c);if r {return r;}
    r=check_waves(c,out);if r {return r;}
    r=check_emitters(c,out);if r {return r;}
    return check_stream(c,out);
}
