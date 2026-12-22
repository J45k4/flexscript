// Device-free tests. Both the native program and its Wasm exports return
// the number of the first failed group, or zero on success.
import "../../libs/game.flex";
import "../../libs/game/fracture-mesh.flex";
import "../../libs/game/spatial.flex";
import "../../libs/game/web.flex";
import "../../libs/render/geometry.flex";
import "../../libs/render/sun.flex";

fn check_time() {
    if game_clock(0,1) || game_clock(60,0) {return 1;}
    let c=game_clock(60,4);
    if game_advance(c,155) || game_advance(c,16555) || game_clock_alpha(c)!=984000 {return 2;}
    if game_advance(c,16822)!=1 || game_clock_alpha(c)!=20 {return 3;}
    if game_advance(c,1016822)!=4 || game_clock_alpha(c)!=20 {return 4;}
    if game_advance(c,0) || game_clock_alpha(c) {return 5;}
    let t=1;let ticks=0;
    while t<=10000 {ticks=ticks+game_advance(c,t*1000);t=t+1;}
    if ticks!=600 || game_clock_alpha(c) {return 6;}
    if game_frame_start(100,99,5)!=100 || game_frame_start(100,103,5)!=103 || game_frame_start(100,120,5)!=100 {return 7;}
    if game_frame_cap(0,-1,-1,60,1)!=63 || game_vsync_wanted(1,-1) || game_tick_span(60,60)!=1000000 {return 8;}
    let input=game_input();
    game_input_sample(input,17);game_input_sample(input,1);
    if game_input_held(input)!=1 || game_input_pressed(input)!=17 || game_input_pressed(input) {return 9;}
    game_input_sample(input,1);if game_input_pressed(input) {return 10;}
    game_input_sample(input,8);game_input_clear(input);
    if game_input_held(input) || game_input_pressed(input) || game_move_key(26)!=1 {return 11;}
    return 0;
}
fn check_character() {
    let s=game_solids(3);let p=game_character(0,8,0,100,500);
    if !game_solid(s,-5000,-20,-5000,5000,0,5000) {return 12;}
    game_solid(s,300,0,-300,310,1000,300);
    game_solid(s,-300,600,-300,300,610,300);
    if game_solid(s,0,0,0,1,1,1) {return 13;}
    game_walk(p,s,0,0,0,8);
    if !game_grounded(p) || game_y(p)!=0 {return 14;}
    game_walk(p,s,2400,20,900,8);
    if game_x(p)!=200 || game_y(p)!=100 || game_z(p)!=20 || game_grounded(p) {return 15;}
    game_walk(p,s,0,0,900,8);
    if game_y(p)!=92 || game_sweep(p,s,48,-1) {return 16;}
    game_sweep(p,s,8,-5000);
    if game_y(p) || !game_grounded(p) {return 17;}
    return 0;
}
fn check_snapshot() {
    if game_authority_batch(1,8,4) || game_authority_batch(0,8,4)!=4 {return 18;}
    let src=alloc(72);let dest=alloc(24);
    store64(src,42);store64(src+16,42);store64(src+32,77);store64(src+48,200);store64(src+56,42);
    if game_snapshot_bytes(2,3)!=72 || game_snapshot_payload(src,71,2,3,42) {return 19;}
    let payload=game_snapshot_payload(src,72,2,3,42);
    if payload!=src+32 || game_copy_snapshot(dest,payload,3)!=3 || load64(dest+16)!=200 {return 20;}
    store64(src+16,41);if game_snapshot_payload(src,72,2,3,42) {return 21;}
    store64(src+16,42);store64(src+56,0);
    if game_snapshot_payload(src,72,2,3,42) || game_snapshot_bytes(1,-1) {return 22;}
    return 0;
}
fn check_batch() {
    let scene=game_scene(12);
    if !game_box(scene,-1,0,1,1,2,3,0x78123456) || game_count(scene)!=36 {return 23;}
    let v=game_vertices(scene);
    if load8(v)!=255 || load8(v+1)!=255 || load8(v+12)!=18 || load8(v+15)!=120 {return 24;}
    game_triangle(scene,0,0,0,1,0,0,0,1,0,0);
    if game_scene_ok(scene) || game_count(scene)!=36 {return 25;}
    game_scene_reset(scene);game_triangle(scene,0,0,0,1,0,0,0,1,0,0);game_scene_mark(scene);
    game_triangle(scene,32768,0,0,1,0,0,0,1,0,0);if game_scene_ok(scene) {return 26;}
    game_scene_reset(scene);if game_count(scene)!=3 || !game_scene_ok(scene) {return 27;}
    return 0;
}
fn check_pages() {
    if !gp_config(2) || gp_ticket(-1) || gp_admit(-1,1)!= -1 || gp_admit(0,129)!= -1 {return 28;}
    gp_begin();
    if gp_admit(0,1)!=0 || gp_admit(32,1)!=1 || gp_admit(3,1)!= -1 {return 29;}
    let a=gp_ticket(0);let b=gp_ticket(1);
    if !gp_complete(0,a) || !gp_retain(0,a) || gp_ready(0)!=0 {return 30;}
    gp_begin();
    if gp_admit(4,1)!=1 || gp_complete(1,b) || gp_cancel(1,b) || gp_ready(0)!=0 {return 31;}
    if !gp_release(0,a) || gp_admit(64,1)!=0 || gp_retain(0,a) {return 32;}
    gp_forget_group(0,32);if gp_stat(2)!=1 || gp_find(4)!= -1 {return 33;}
    let records=alloc(4097*128);let i=0;
    while i<4097 {store64(records+i*128,i*30);i=i+1;}
    if !mp_index(records,4097) || mp_pages!=9 {return 34;}
    let seen=alloc(4097);i=0;
    while i<4097 {
        let id=load64(mp_ids+i*8);
        if id<0 || id>=4097 || load8(seen+id) || !load64(mp_owner+id*8) {return 35;}
        store8(seen+id,1);i=i+1;
    }
    return 0;
}
fn check_geometry() {
    let p=alloc(72);store64(p,1000000);store64(p+32,1000000);store64(p+64,-1000000);
    if !bt_build(p,1,2,3) || load64(bt_stage+96)!=3 || load64(bt_stage+136)!= -1000000 {return 36;}
    store64(p+64,0);if bt_build(p,1,2,3) {return 37;}
    let a=mro_axis(500000123,0,500000001);
    if !a || load64(a)+load64(a+8)+load64(a+24)!=122 {return 38;}
    if hg_project_at(100,2000,800)!=40000 {return 39;}
    let errors=alloc(24);store64(errors+8,300);store64(errors+16,900);
    if hg_level(errors,299)!=0 || hg_level(errors,300)!=1 || hg_level(errors,900)!=2 {return 40;}
    let soup=alloc(80);store64(soup+24,500);store64(soup+56,500);store64(soup+72,0xff8822);
    if mcb_build(soup,1)!=1 || mcb_output_count!=1 || load64(mcb_output+72)!=0xff8822 {return 41;}
    let tree=alloc(128);let k=0;
    while k<9 {store64(tree+k*8,load64(mcb_meta+144+k*8));k=k+1;}
    store64(tree+72,-1);store64(tree+80,-1);store64(tree+88,-1);store64(tree+112,1);store64(tree+120,1);
    if !hg_validate_tree(mcb_meta,tree,1,1,1,1,128) {return 42;}
    store64(tree+88,0);if hg_validate_tree(mcb_meta,tree,1,1,1,1,128) {return 43;}
    if sp_cascades(0)!=3 || sp_cascades(1)!=1 {return 44;}
    return 0;
}
fn check_audio() {
    if as_audio_init(48000)!=48000 || as_step(24000)!=2147483648 || as_sin(1073741824)<32760 {return 45;}
    if as_mix_channel(10000,5000,0,1000,500,0,1000)!=8750 || as_limit(50000)>=32000 {return 46;}
    let p=alloc(4);as_stereo_s16(p,-1,256);
    if load8(p)!=255 || load8(p+1)!=255 || load8(p+2)!=0 || load8(p+3)!=1 {return 47;}
    return 0;
}
fn check_fracture() {
    if fracture_grid(0,1,1) || fracture_grid(256,256,256) {return 48;}
    let g=fracture_grid(4,4,1);
    if fracture_at(g,4,1,0) || fracture_at(g,0,-1,0) {return 49;}
    let p=fracture_at(g,0,0,0);
    fracture_set(p,1,20);
    let i=0;
    while i<4 {fracture_set(fracture_at(g,i,1,0),1,30);i=i+1;}
    if fracture_solve(g) || load8(fracture_at(g,3,1,0)+3)!=10 {return 50;}
    if fracture_damage(p,25) || fracture_solve(g)!=1 {return 51;}
    if !fracture_damage(p,75) || fracture_damage(p,1) || fracture_solve(g)!=4 {return 52;}
    fracture_set(p,1,35);fracture_set(fracture_at(g,1,1,0),3,255);
    if fracture_solve(g)!=2 {return 53;}
    // Two stacked blocks share a reserve. Damage never counts twice
    // just because a single explosion touched both halves of a post.
    let m=fracture_member(2,120,18);
    if fracture_member(0,1,0) || fracture_member(1,0,0) || fracture_member(1,1,-1) ||
        fracture_weaken(m,90,0) || !fracture_attach(m,p) || fracture_attach(m,p) ||
        !fracture_attach(m,fracture_at(g,0,1,0)) || fracture_attach(m,fracture_at(g,1,1,0)) {return 125;}
    if fracture_weaken(m,50,5)!=50 || fracture_reserve_left(m)!=70 || fracture_deadline(m)!= -1 ||
        fracture_weaken(m,100,10)!=70 || fracture_deadline(m)!=28 || fracture_weaken(m,10,26) ||
        fracture_release(m,27) || fracture_solve(g)!=2 || !load8(p+3) {return 126;}
    if fracture_release(m,28)!=2 || fracture_release(m,29) || fracture_solve(g)!=3 || load8(p+1) {return 127;}
    fracture_rearm(m);
    if fracture_member_site(m,0) || fracture_reserve_left(m)!=120 || fracture_deadline(m)!= -1 {return 128;}
    return 0;
}
fn check_replay() {
    let c=game_clock(60,4);
    if game_clock_set_alpha(c,1234567)!=999999 || game_clock_set_alpha(c,-5)!=0 {return 56;}
    if game_advance_scaled(c,0,1000) || game_clock_alpha(c) {return 57;}
    if game_advance_scaled(c,16667,250) || game_clock_alpha(c)!=249960 {return 58;}
    if game_advance_scaled(c,33334,250) || game_clock_alpha(c)!=499920 {return 59;}
    if game_advance_scaled(c,50001,0) || game_clock_alpha(c)!=499920 {return 60;}
    if game_advance_scaled(c,66668,250) || game_clock_alpha(c)!=749880 {return 61;}
    if game_advance_scaled(c,83335,250) || game_advance_scaled(c,100002,250)!=1 || game_clock_alpha(c)!=249800 {return 62;}
    if game_advance_scaled(c,133336,4000)!=4 {return 63;}
    let hdr=alloc(16);store64(hdr,777);store8(hdr+8,42);store8(hdr+9,99);store8(hdr+10,123);
    let r=game_replay_recorder(0x12345,60,hdr,11,64);
    if !r || !game_replay_ok(r) {return 64;}
    let payload=alloc(128);
    let i=0;
    while i<24 {
        let sz=100;
        let fl=0;
        let chk=0;
        if i==0 {sz=0;fl=GAME_REPLAY_EVENT;}
        else if i==5 {sz=11;fl=GAME_REPLAY_CHECK|GAME_REPLAY_EVENT;chk=9001;}
        else if i%6==0 {fl=GAME_REPLAY_CHECK;chk=1000+i;}
        store64(payload,i*13+7);
        if sz>8 {store8(payload+sz-1,i+1);}
        if game_replay_write(r,payload,sz,fl,chk)!=i+1 {return 65;}
        i=i+1;
    }
    if game_replay_recorded(r)!=24 || !game_replay_ok(r) {return 66;}
    let buf=game_replay_bytes(r);let len=game_replay_size(r);
    if game_replay_open(buf,len,0x99999) {return 67;}
    if game_replay_open(buf,len-4,0x12345) {return 68;}
    let saved=load64(buf);store64(buf,0);
    if game_replay_open(buf,len,0x12345) {store64(buf,saved);return 69;}
    store64(buf,saved);
    let p=game_replay_open(buf,len,0x12345);
    if !p || game_replay_protocol(p)!=0x12345 || game_replay_hz(p)!=60 ||
        game_replay_header_bytes(p)!=11 || game_replay_ticks(p)!=24 ||
        game_replay_final_checksum(p)!=1018 {return 70;}
    let hp=game_replay_header(p);
    if load64(hp)!=777 || load8(hp+10)!=123 {return 71;}
    if game_replay_tick_bytes(p,0)!=0 || game_replay_tick_data(p,0) ||
        game_replay_tick_flags(p,0)!=GAME_REPLAY_EVENT {return 72;}
    if game_replay_tick_bytes(p,5)!=11 || !game_replay_tick_has_check(p,5) ||
        game_replay_tick_checksum(p,5)!=9001 || load64(game_replay_tick_data(p,5))!=72 ||
        load8(game_replay_tick_data(p,5)+10)!=6 {return 73;}
    if game_replay_tick_bytes(p,24)!= -1 || game_replay_tick_has_check(p,1) ||
        load64(game_replay_tick_data(p,18))!=241 || game_replay_tick_checksum(p,18)!=1018 {return 74;}
    if game_replay_speed_value(0)!=100 || game_replay_speed_value(3)!=1000 ||
        game_replay_speed_value(6)!=8000 || game_replay_speed_value(99)!=8000 {return 75;}
    game_replay_set_speed(p,2);
    if game_replay_speed_milli(p)!=500 {return 76;}
    if game_replay_advance(p,0) || game_replay_advance(p,40000)!=1 || game_replay_commit(p)!=1 {return 77;}
    if game_replay_toggle_pause(p)!=1 || !game_replay_paused(p) {return 78;}
    if game_replay_advance(p,200000) {return 79;}
    if game_replay_step(p,2)!=2 || game_replay_advance(p,220000)!=2 {return 80;}
    game_replay_commit(p);game_replay_commit(p);
    if game_replay_cursor(p)!=3 || game_replay_alpha(p) {return 81;}
    if game_replay_seek_plan(p,3)!=0 || game_replay_seek_plan(p,1)!=1 || game_replay_seek_plan(p,10)!=2 {return 82;}
    game_replay_set_cursor(p,24);
    game_replay_set_paused(p,0);
    if game_replay_advance(p,300000) || game_replay_alpha(p) {return 83;}
    let cam=game_freecam(0,1000,0,0,0,10000);
    if !cam || game_freecam_fx(cam) || game_freecam_fy(cam) || game_freecam_fz(cam)!= -1000000 {return 84;}
    game_freecam_look(cam,-90000,120000);
    if game_freecam_yaw(cam)!=270000 || game_freecam_pitch(cam)!=85000 {return 85;}
    game_freecam_set(cam,0,2000,0,0,0);
    game_freecam_move(cam,0,1,0,1000);
    if game_freecam_move(cam,100000,1|8,1,1000)!=1 {return 86;}
    if game_x(cam)!=1000 || game_y(cam)!=3000 || game_z(cam)!= -1000 {return 87;}
    let tgt=alloc(24);game_freecam_target(cam,tgt,5000);
    if game_x(tgt)!=1000 || game_y(tgt)!=3000 || game_z(tgt)!= -6000 {return 88;}
    return 0;
}
fn main() {
    let n=check_time();if n {return n;}
    n=check_character();if n {return n;}
    n=check_snapshot();if n {return n;}
    n=check_batch();if n {return n;}
    n=check_pages();if n {return n;}
    n=check_geometry();if n {return n;}
    n=check_audio();if n {return n;}
    n=check_fracture();if n {return n;}
    n=check_volume();if n {return n;}
    n=check_spatial();if n {return n;}
    let v=game_view();
    if !game_ortho(v,0,0,0,0,0,-1000000,400,300,800) {return 54;}
    if game_ortho(v,0,0,0,0,0,0,400,300,800) {return 55;}
    n=check_replay();if n {return n;}
    if !game_ortho(v,0,5000,0,0,-1000000,0,400,300,800) {return 89;}
    let xyd=alloc(24);let ro=alloc(24);let rd=alloc(24);
    if !game_perspective(v,0,1000,5000,0,0,0,801,601,1900000,50,50000) {return 90;}
    if !game_project(v,200,100,-500,xyd) {return 91;}
    if !game_unproject_ray(v,load64(xyd),load64(xyd+8),ro,rd) {return 92;}
    if !render_view_in_frustum(v,0,0,0,100) || render_view_in_frustum(v,0,0,10000,100) {return 93;}
    let orb=game_orbit();
    if !orb || render_orbit_up_axis(orb)!=RENDER_UP_Y {return 94;}
    render_orbit_standard_view(orb,0);
    let snap=alloc(render_orbit_state_bytes());
    render_orbit_save(orb,snap);
    render_orbit_begin(orb,v,RENDER_DRAG_ORBIT,400,300,0,801,601);
    if !render_orbit_move(orb,v,480,320,801,601) {return 95;}
    render_orbit_end(orb);
    if !render_orbit_zoom_wheel(orb,v,1,450,320,801,601,1) {return 96;}
    render_orbit_load(orb,snap);
    if render_orbit_zoom(orb)!=280 {return 97;}
    let cf=alloc(48);
    if render_view_cube_pick(render_orbit_basis(orb),RENDER_UP_Y,48,48,96,cf)!=0 {return 98;}
    return 0;
}

// Compare every sample to the emitted collision boxes. No overlap, no
// phantom walls. The same code runs on native CPUs and WebAssembly.
fn check_volume() {
    let g=fracture_grid(2,2,1);let f=fracture_shapes(g,1);
    let c=fracture_at(g,0,0,0);let q=fracture_at(g,0,1,0);
    fracture_set(c,1,10);fracture_set(q,2,20);
    let b=fracture_brush();
    if fracture_shapes(g,5) || fracture_stroke(b,0,0,0,0,0,0,-1,50,5,0) {return 100;}
    fracture_stroke(b,-80,0,500,130,450,500,270,173,39,771239);
    let n=fracture_cut(f,c,b,-500,0,0,500,450,1000);
    let m=fracture_shape(f,c);
    if n<50 || n>160 || !m || fracture_remaining(m)!=512-n {return 101;}
    let impact=fracture_origin(b);
    let px=game_x(impact);let py=game_y(impact);let pz=game_z(impact);
    if fracture_cut(f,c,b,-500,0,0,500,450,1000) || fracture_solve_shapes(f) {return 102;}
    if fracture_cut(f,q,b,-500,0,0,500,450,1000)!= -1 || fracture_shape(f,q) {return 103;}
    if px!=game_x(impact) || py!=game_y(impact) || pz!=game_z(impact) ||
        px< -500 || px>=500 || py<=0 || py>=450 || pz<=0 || pz>=1000 {return 124;}
    let tmp=alloc(64);let s=game_solids(256);
    if !fracture_solids(s,m,tmp,-500,0,0,500,450,1000) || load64(s)<4 || load64(s)>80 ||
        fracture_box_count(m,tmp)!=load64(s) {return 104;}
    let i=0;let holes=0;
    while i<512 {
        let x=i%8;let y=i/64;let z=i/8%8;
        let a=x*125-438;let h=(2*y+1)*450/16;let d=z*125+62;
        let count=0;let j=0;
        while j<load64(s) {
            let box=s+16+j*48;
            if game_overlap(a,a,box,0) && game_overlap(h,h,box,8) && game_overlap(d,d,box,16) {count=count+1;}
            j=j+1;
        }
        if count!=fracture_filled(m,x,y,z) || count==fracture_inside(b,a,h,d) {return 105;}
        if !count {holes=holes+1;}
        i=i+1;
    }
    let small=game_solids(2);
    let scene=game_scene(3072);let work=fracture_mesher();
    if !fracture_mesh(scene,work,m,-500,0,0,500,450,1000,1,1,2,3) || game_count(scene)<300 || game_count(scene)>fracture_triangles(m)*3 || fracture_triangles(m)>=768 {return 111;}
    let over=game_scene(1);
    if fracture_mesh(over,work,m,-500,0,0,500,450,1000,1,1,2,3) || game_scene_ok(over) {return 112;}
    if holes!=n || fracture_solids(small,m,tmp,-500,0,0,500,450,1000) || load64(small) {return 106;}
    if !fracture_forget(f,c) || fracture_shape(f,c) || fracture_forget(f,c) {return 107;}
    // Shear the foot of a narrow, tall post. The cap falls off even
    // though its coarse neighbour and most of its volume still exist.
    fracture_stroke(b,0,1000,0,0,1000,0,160,160,0,0);
    if fracture_cut(f,q,b,-50,1000,-50,50,2000,50)!=64 || fracture_solve_shapes(f)!=1 {return 108;}
    fracture_reset(f);
    if fracture_shape(f,q) || fracture_solve_shapes(f) || fracture_cut(f,c,b,-50,0,-50,50,1000,50)!=64 {return 109;}
    if fracture_solve_shapes(f)!=1 {return 110;}
    fracture_reset(f);
    // A narrow post sliced through its middle cannot leave a hovering
    // cap or continue to carry the block above it.
    fracture_stroke(b,0,500,0,0,500,0,160,160,0,0);
    if fracture_cut(f,c,b,-50,0,-50,50,1000,50)!=128 || fracture_prune(f,c,tmp)!=192 ||
        fracture_remaining(fracture_shape(f,c))!=192 || fracture_solve_shapes(f)!=1 {return 123;}
    fracture_reset(f);
    // A ground scoop is open to the sky even for a buried impact.
    fracture_stroke(b,0,-580,0,0,-580,0,260,260,0,1);
    n=fracture_excavate(f,c,b,-500,-1000,-500,500,0,500);m=fracture_shape(f,c);
    if !n || fracture_height(m,0,0)!=8 || fracture_height(m,4,4)!=1 ||
        fracture_box_count(m,tmp)>64 || fracture_face(m,3)== -1 || fracture_face(m,2)!= -1 {return 113;}
    let v=alloc(96);let clip=fracture_clipper();
    game_vector(v,-15,2,0);game_vector(v+24,0,2,15);
    game_vector(v+48,15,2,0);game_vector(v+72,0,2,-15);
    store64(scene,0);
    if !fracture_patch(scene,clip,v,v+24,v+48,v+72,8,-10,-10,10,10,13) || game_count(scene)!=18 {return 114;}
    if !fracture_patch(scene,clip,v,v+24,v+48,v+72,8,18,18,30,30,15) || game_count(scene)!=18 {return 115;}
    return 0;
}

fn check_spatial() {
    let list=game_solids(201);
    if game_spatial(list,0,100,10) || game_spatial(list,32,0,10) {return 116;}
    let index=game_spatial(list,12,1001,200);
    let tiny=game_spatial(list,12,1001,1);
    game_solid(list,-8000,-500,-7500,8000,0,7500);
    let i=1;
    while i<200 {
        let x=i*3191%15437-7500;let z=i*1921%14767-7000;
        game_solid(list,x,0,z,x+100+i%7*150,1000,z+702);
        i=i+1;
    }
    game_spatial_build(index);game_spatial_build(tiny);
    let seen=alloc(1600);let q=0;
    while q<140 {
        let x=q*991%16251-8313;let z=q*971%13770-6800;
        let region=game_region(index,x,z,x+862,z+638);
        if region==list {return 117;}
        i=0;
        while i<200 {store64(seen+i*8,0);i=i+1;}
        i=0;
        while i<load64(region) {
            let id=game_region_id(index,region,i);
            if id<0 || id>=200 || load64(seen+id*8) {return 118;}
            store64(seen+id*8,1);
            let j=0;
            while j<48 {
                if load64(region+16+48*i+j)!=load64(list+16+48*id+j) {return 119;}
                j=j+8;
            }
            i=i+1;
        }
        i=0;
        while i<200 {
            let p=list+16+48*i;
            if (game_x(p)<=x+862 && game_z(p)<=z+638 && load64(p+24)>=x && load64(p+40)>=z)!=load64(seen+i*8) {return 120;}
            i=i+1;
        }
        if load64(region)>1 && game_region(tiny,x,z,x+862,z+638)!=list {return 121;}
        q=q+1;
    }
    game_solid(list,0,0,0,20,20,20);
    if game_region(index,0,0,20,20)!=list {return 122;}
    return 0;
}
