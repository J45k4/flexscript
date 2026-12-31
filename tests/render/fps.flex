fn fps_xyz(p,x,y,z) {return p && game_x(p)==x && game_y(p)==y && game_z(p)==z;}
fn first_person(backend) {
    let e=fixture(96,80,8,backend);let f=engine_fps_create(e);
    let player=engine_group(e,0);let head=engine_group(e,player);
    let marker=engine_add(e,0,engine_box(e,400,400,400),engine_material(e,0xff9638));
    check_engine(f && f==engine_fps_create(e) && !engine_fps_create(0) &&
                 !engine_fps_subject(f) && !engine_fps_offset(f,0,0,0) &&
                 fps_xyz(engine_fps_eye(f),0,0,5000) && !engine_fps_yaw(f) && !engine_fps_pitch(f),
                 "controller borrows the current view");
    engine_position(e,player,4200,100,800);engine_position(e,head,0,750,0);
    engine_position(e,marker,4200,1700,-1800);engine_scale(e,player,2000);
    check_engine(engine_fps_attach(f,head,50) && !engine_fps_attach(f,999,0) &&
                 !engine_fps_attach(f,player,100000001) && !engine_fps_position(f,1,2,3) &&
                 engine_subject(e)==head && engine_fps_subject(f)==head &&
                 engine_fps_lens(f,1500000,15,25000) && !engine_fps_lens(f,0,5,500) &&
                 !engine_fps_lens(f,1500000,30,30),"valid mount survives rejected inputs");
    let image=engine_buffer(96*80*4);
    check_engine(engine_expose(e,image,3,7,0,4) && engine_fps_subject(f)==head &&
                 fps_xyz(engine_fps_eye(f),4200,1700,800) && load8(image+4*(96*40+48))>60,
                 "first shutter follows a scaled head and restores attachment");
    engine_buffer_free(image,96*80*4);
    frame(e);check_engine(engine_pick(e,48,40)==marker,"camera sees from the mounted eye");
    engine_rotation(e,player,0,300,0);frame(e);
    check_engine(engine_pick(e,48,40)==marker && game_abs(game_x(engine_fps_forward(f))+5236)<10 &&
                 game_abs(game_y(render_view_up(e+1024))-1000000)<3,
                 "subdegree parent rotations tolerate fixed-point up-axis rounding");
    engine_rotation(e,player,0,90000,0);
    engine_position(e,marker,1800,1700,800);frame(e);
    check_engine(fps_xyz(engine_fps_forward(f),-1000000,0,0) && engine_pick(e,48,40)==marker &&
                 engine_stat(e,ENGINE_TRANSFORMS)==3,"turn a parent before visibility without frame lag");
    let scene_stamp=load64(e+17176);
    check_engine(engine_fps_look(f,90000,0) && engine_fps_attach(f,head,50) &&
                 engine_fps_step(f,1,100000) && engine_fps_yaw(f)==90000,"mouse look is local and the game owns motion");
    frame(e);
    check_engine(fps_xyz(engine_fps_forward(f),0,0,-1000000) && fps_xyz(engine_fps_eye(f),4200,1700,800) &&
                 !engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
                 scene_stamp==load64(e+17176),"look alone preserves geometry and lighting history");
    let colliders=engine_collision_solids(e);
    engine_position(e,player,4210,100,800);frame(e);
    check_engine(fps_xyz(engine_fps_eye(f),4210,1700,800) && engine_stat(e,ENGINE_TRANSFORMS)==2 &&
                 load64(e+17360) && engine_collision_solids(e)==colliders && scene_stamp==load64(e+17176),
                 "a moving camera rig keeps the same scene lighting and solid boxes");
    engine_position(e,player,4200,100,800);frame(e);
    engine_fps_angles(f,90000,0);engine_fps_attach(f,head,50);frame(e);
    check_engine(!engine_stat(e,ENGINE_DRAW_CALLS) && !engine_stat(e,ENGINE_TESTED),"identical first-person view idles");
    engine_rotation(e,player,0,0,90000);engine_fps_offset(f,30,40,-10);engine_fps_angles(f,0,0);frame(e);
    check_engine(fps_xyz(engine_fps_eye(f),2620,160,780) && fps_xyz(render_view_up(e+1024),-1000000,0,0),
                 "head offsets and camera roll inherit the full parent frame");
    check_engine(engine_fps_attach(f,player,0) && engine_fps_sensitivity(f,100) &&
                 engine_fps_mouse(f,3600,-1200) && engine_fps_pitch(f)==89000 && !engine_fps_yaw(f),
                 "switch mounts, wrap yaw and clamp pitch");
    frame(e);check_engine(game_x(engine_fps_forward(f))< -999000,"pitch follows the local up axis");
    engine_rotation(e,player,0,0,0);engine_fps_angles(f,0,0);frame(e);
    check_engine(engine_fps_attach(f,0,0) && !engine_subject(e) && engine_fps_step(f,1,100000) &&
                 fps_xyz(engine_fps_eye(f),4200,100,450),"detach walks from the last world eye");
    engine_fps_attach(f,head,0);frame(e);
    check_engine(engine_track(e,marker,0,0,1500,1700000,5,20000) && !engine_fps_subject(f) &&
                 engine_subject(e)==marker,"orbit takes over the same tracking slot");
    frame(e);check_engine(engine_pick(e,48,40)==marker,"orbit still resolves");
    engine_fps_attach(f,head,0);engine_camera(e,300,0,0,400,0,0,1700000,5,20000);
    check_engine(!engine_subject(e) && engine_fps_yaw(f)==90000 && engine_fps_step(f,1,100000) &&
                 fps_xyz(engine_fps_eye(f),650,0,0),"manual camera handoff resets local walking axes");
    engine_fps_attach(f,head,100000000);
    check_engine(!engine_render(e) && engine_frame_invalid(e) && engine_fps_subject(f)==head &&
                 engine_fps_offset(f,0,0,0),"reject out-of-world mounted eye without losing the handle");
    frame(e);check_engine(!engine_frame_invalid(e) && engine_remove(e,player) && !engine_subject(e),
                          "recover a mount and release it on ancestor deletion");
    let other=engine_group(e,0);engine_position(e,other,900,0,0);frame(e);
    check_engine(other!=head && !engine_fps_attach(f,head,0) && !engine_fps_subject(f) &&
                 fps_xyz(engine_fps_eye(f),4200,1600,800),"recycled nodes cannot capture a deleted mount");
    let feet=game_character(200,20,900,180,1850);
    check_engine(engine_fps_player(f,feet,1630) && game_place(feet,1,2,3) &&
                 fps_xyz(engine_fps_eye(f),200,1650,900),"game-owned character pose is sampled by value");
    engine_close(e);return 1;
}

fn fps_walking() {
    let e=fixture(96,80,10,ENGINE_SOFTWARE);let f=engine_fps_create(e);
    let g=engine_group(e,0);let mat=engine_material(e,0xa5ccdc);
    let wall=engine_add(e,g,engine_box(e,4000,2200,10),mat);
    engine_position(e,wall,0,1100,0);engine_position(e,g,0,0,500);
    let floor=engine_add(e,0,engine_box(e,4000,20,4000),mat);
    engine_position(e,floor,0,-10,0);
    check_engine(engine_fps_position(f,0,1650,1000) && engine_fps_collision(f,1) &&
                 engine_fps_speed(f,10000) && engine_fps_body(f,200,1800,1650) &&
                 !engine_fps_body(f,0,1800,1700) && !engine_fps_body(f,1,1600,1650) &&
                 !engine_fps_speed(f,-1) && !engine_fps_step(f,1,-1),"validate walking configuration");
    check_engine(engine_fps_step(f,9,100000),"move against thin wall before first frame");
    let eye=engine_fps_eye(f);let stop=game_z(eye);
    check_engine(game_x(eye)==707 && stop>=705 && stop<=710 && game_y(eye)==1650,
                 "normalize diagonal movement, sweep and slide along a thin wall");
    frame(e);check_engine(engine_stat(e,ENGINE_TRANSFORMS)==3 && engine_stat(e,ENGINE_BOUNDS)==4,
                          "early collision query counts the first frame's transforms once");
    let s=engine_collision_solids(e);check_engine(s && load64(s)==2,"colliders include the floor and wall");
    engine_fps_step(f,1,100000);frame(e);
    check_engine(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_DRAW_CALLS) &&
                 game_z(eye)==stop && engine_collision_solids(e)==s,"blocked motion is idle");
    let revision=load64(e+144);
    check_engine(engine_flags(e,g,ENGINE_NO_COLLISION) && load64(engine_collision_solids(e))==1 &&
                 load64(e+144)==revision && engine_fps_step(f,1,100000) && game_z(eye)==stop-1000,
                 "ignore decorative branches without invalidating the rendered image");
    engine_flags(e,g,0);engine_flags(e,wall,ENGINE_OVERLAY);
    check_engine(load64(engine_collision_solids(e))==1,"overlay excluded from collision");
    engine_flags(e,wall,0);engine_flags(e,g,ENGINE_HIDDEN);
    check_engine(load64(engine_collision_solids(e))==1,"hidden branch excluded from collision");
    engine_flags(e,g,0);engine_position(e,g,0,0,0);engine_rotation(e,g,0,90000,0);
    engine_fps_position(f,-600,1650,0);engine_fps_angles(f,90000,70000);
    check_engine(engine_fps_step(f,1,100000) && game_x(eye)==500-stop && !game_z(eye) &&
                 game_y(eye)==1650,"the current rotated wall blocks level travel regardless of pitch");
    frame(e);check_engine(engine_stat(e,ENGINE_TRANSFORMS)==2,"collision refits the changed parent chain");
    engine_remove(e,g);engine_fps_step(f,1,5000000);
    check_engine(game_x(eye)==1500-stop && load64(engine_collision_solids(e))==1,
                 "deleted blocker disappears and a long pause is clamped");
    engine_fps_collision(f,0);engine_fps_speed(f,19);engine_fps_position(f,0,1650,0);
    let i=0;while i<1000 {engine_fps_step(f,1,1000);i=i+1;}
    check_engine(fps_xyz(eye,19,1650,0) && engine_fps_step(f,15,100000) && fps_xyz(eye,19,1650,0),
                 "fractional motion accumulates and opposing keys cancel");
    engine_close(e);return 1;
}
