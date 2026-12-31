// One optional first-person controller per engine. The renderer owns the
// handle. No caller-owned game state or device pointers survive a frame.
import "scene.flex";
import "../game/controller.flex";

// 0 engine, 8 eye (free) or local mount offset, 32 yaw, pitch, 48 lens,
// 72 speed, collision, 88 eye height, radius, body height, 112 fractions,
// 128 free pose needs refresh, 136 mouse sensitivity, 144 native time,
// 152 capture mode, 160 pending dx/dy, 176 sampled keys, camera moved.
global en_fps_bytes=192;

fn engine_fps_subject(f) {
    if !f {return 0;}
    let e=load64(f);if load64(e+7928) {return 0;}
    return engine_subject(e);
}
fn en_fps_read(f) {
    let v=load64(f)+1024;let d=render_view_forward(v);
    let x=load64(d);let z=load64(d+16);
    let yaw=fixed3_atan2_mdeg(x,-z);
    let pitch=fixed3_atan2_mdeg(load64(d+8),fixed3_root(x*x+z*z));
    en_vec(f+8,en_eye(v,0),en_eye(v,8),en_eye(v,16));
    store64(f+32,yaw);store64(f+40,game_clamp(pitch,-89000,89000));
    if render_view_proj(v)==RENDER_PROJ_ORTHO_BOX {en_vec(f+48,1500000,10,100000);}
    else {en_copy(f+48,v+224,24);}
    en_vec(f+112,0,0,0);return 1;
}
fn en_fps_ready(f) {
    if !f || !engine_running(load64(f)) {return 0;}
    if load64(f+128) && !engine_fps_subject(f) {return en_fps_read(f);}
    return 1;
}
fn engine_fps_create(e) {
    if !engine_running(e) {return 0;}
    let f=load64(e+17344);if f {return f;}
    f=en_alloc(en_fps_bytes);if !f {return 0;}
    store64(e+17344,f);store64(f,e);
    store64(f+72,3500);en_vec(f+88,1650,220,1800);store64(f+136,120);
    en_fps_read(f);return f;
}
// Adopt the last resolved view and release any mount. Free walking keeps
// the horizon level, even when leaving a rolling vehicle or an animated rig.
fn engine_fps_from_view(f) {
    if !f || !engine_running(load64(f)) {return 0;}
    let e=load64(f);store64(e+7904,0);store64(e+7960,0);
    return en_fps_read(f);
}
fn engine_fps_yaw(f) {if !en_fps_ready(f) {return 0;}return load64(f+32);}
fn engine_fps_pitch(f) {if !en_fps_ready(f) {return 0;}return load64(f+40);}
// Borrow the actual world eye and aim of the last resolved view, including
// the complete parent chain. Read these after rendering an attached camera.
fn engine_fps_eye(f) {if !f {return 0;}return render_view_eye(load64(f)+1024);}
fn engine_fps_forward(f) {if !f {return 0;}return render_view_forward(load64(f)+1024);}

// Resolve a local eye and aim in the same world update as the player.
// Scale affects the mount offset only. Rotating both forward and up also
// preserves roll on a head, vehicle, turret or other moving frame.
fn en_fps_apply(f,n) {
    let e=load64(f);let v=render_view_init(e+1536);let b=e+7168;
    let x=load64(f+8);let y=load64(f+16);let z=load64(f+24);
    let yaw=load64(f+32);let pitch=load64(f+40);
    let cp=fixed3_cos(pitch);
    let dx=fixed3_sin(yaw)*cp/1000000;let dy=fixed3_sin(pitch);let dz= -fixed3_cos(yaw)*cp/1000000;
    let up=en_vec(b,0,1000000,0);let k=0;
    en_vec(v+88,dx,dy,dz);
    while k<24 {
        let eye=load64(f+8+k);let aim=load64(v+88+k);
        if n {
            eye=en_transform_axis(n,k,x,y,z);
            aim=en_axis(n+152+k,dx,dy,dz);store64(up+k,load64(n+176+k));
        }
        if !en_coord(eye) {return 0;}
        store64(v+64+k,eye);store64(v+88+k,eye+aim);k=k+8;
    }
    // The final cross product in en_pose can round a component of a
    // unit axis to 1000001. The camera accepts at most one million.
    if n && !fixed3_normalize(up) {return 0;}
    if !render_view_look_at(v,v+64,v+88,up,engine_width(e),engine_height(e),
                            load64(f+48),load64(f+56),load64(f+64)) {return 0;}
    // Construct the matrix at full angular precision, then set a useful
    // default focus distance for photographs of a first-person view.
    let distance=en_min(3000,load64(f+64));k=0;
    while k<24 {
        let t=load64(v+64+k)+load64(v+184+k)*distance/1000000;
        store64(v+88+k,game_clamp(t,-100000000,100000000));k=k+8;
    }
    store64(v+256,distance);
    if !engine_view(e,v) {return 0;}
    store64(f+128,n!=0);return 1;
}
fn en_fps_changed(f) {
    if engine_fps_subject(f) {return en_revision(load64(f),2);}
    return en_fps_apply(f,0);
}
// A new mount starts aligned with the node's local -Z. Reapplying its
// height (e.g. crouching) leaves local mouse look intact.
fn engine_fps_attach(f,id,eye_height) {
    if !en_fps_ready(f) {return 0;}
    if !id {return engine_fps_from_view(f);}
    let e=load64(f);
    if !en_node(e,id) || !en_coord(eye_height) {return 0;}
    if engine_fps_subject(f)!=id {
        store64(e+7904,id);store64(e+7928,0);store64(e+7960,0);
        store64(f+32,0);store64(f+40,0);en_vec(f+112,0,0,1);
    }else if !load64(f+8) && load64(f+16)==eye_height && !load64(f+24) {return 1;}
    en_vec(f+8,0,eye_height,0);return en_revision(e,2);
}
fn engine_fps_offset(f,x,y,z) {
    if !engine_fps_subject(f) || !en_coord(x) || !en_coord(y) || !en_coord(z) {return 0;}
    if load64(f+8)==x && load64(f+16)==y && load64(f+24)==z {return 1;}
    en_vec(f+8,x,y,z);return en_fps_changed(f);
}
fn engine_fps_position(f,x,y,z) {
    if !en_fps_ready(f) || engine_fps_subject(f) || !en_coord(x) || !en_coord(y) || !en_coord(z) {return 0;}
    store64(f+112,0);store64(f+120,0);
    en_vec(f+8,x,y,z);return en_fps_apply(f,0);
}
// For games without a retained player node. Copy a game_character or
// XYZ feet position once per simulation tick, leaving physics to the game.
fn engine_fps_player(f,feet,eye_height) {
    if !feet || !en_coord(eye_height) || !en_coord(game_y(feet)) {return 0;}
    return engine_fps_position(f,game_x(feet),game_y(feet)+eye_height,game_z(feet));
}
fn engine_fps_angles(f,yaw,pitch) {
    if !en_fps_ready(f) {return 0;}
    yaw=yaw%360000;
    if yaw>180000 {yaw=yaw-360000;}else if yaw< -180000 {yaw=yaw+360000;}
    pitch=game_clamp(pitch,-89000,89000);
    if yaw==load64(f+32) && pitch==load64(f+40) {return 1;}
    store64(f+32,yaw);store64(f+40,pitch);return en_fps_changed(f);
}
fn engine_fps_look(f,dyaw,dpitch) {
    if !en_fps_ready(f) {return 0;}
    return engine_fps_angles(f,load64(f+32)+dyaw%360000,load64(f+40)+game_clamp(dpitch,-180000,180000));
}
fn engine_fps_lens(f,focal,near,far) {
    if !en_fps_ready(f) || focal<1000 || focal>10000000 || near<1 || far<=near || far>1000000000 {return 0;}
    if load64(f+48)==focal && load64(f+56)==near && load64(f+64)==far {return 1;}
    en_vec(f+48,focal,near,far);return en_fps_changed(f);
}
fn engine_fps_sensitivity(f,mdeg_per_pixel) {
    if !f || mdeg_per_pixel<1 || mdeg_per_pixel>10000 {return 0;}
    store64(f+136,mdeg_per_pixel);return 1;
}
fn engine_fps_mouse(f,dx,dy) {
    if !f || !en_coord(dx) || !en_coord(dy) {return 0;}
    return engine_fps_look(f,dx*load64(f+136),-dy*load64(f+136));
}
fn engine_fps_speed(f,mm_per_second) {
    if !f || mm_per_second<0 || mm_per_second>1000000 {return 0;}
    store64(f+72,mm_per_second);return 1;
}
fn engine_fps_body(f,radius,height,eye_height) {
    if !f || radius<1 || radius>1000000 || height<1 || height>1000000 || eye_height<1 || eye_height>height {return 0;}
    en_vec(f+88,eye_height,radius,height);return 1;
}
fn engine_fps_collision(f,enabled) {
    if !f {return 0;}
    store64(f+80,enabled!=0);return 1;
}

// Borrow game_solids for the current retained scene. Ignore camera culling,
// LOD and material alpha. Hidden branches, overlays and explicitly decorative
// branches are excluded. Reuse the boxes until geometry or membership changes.
fn engine_collision_solids(e) {
    if !engine_running(e) {return 0;}
    let root=load64(e+64);
    if load64(root+120) {
        let poses=engine_stat(e,ENGINE_TRANSFORMS);let bounds=engine_stat(e,ENGINE_BOUNDS);
        let ok=en_world(e);
        store64(e+17368,load64(e+17368)+engine_stat(e,ENGINE_TRANSFORMS)-poses);
        store64(e+17376,load64(e+17376)+engine_stat(e,ENGINE_BOUNDS)-bounds);
        en_stat(e,ENGINE_TRANSFORMS,poses);en_stat(e,ENGINE_BOUNDS,bounds);
        if !ok {return 0;}
    }
    let s=load64(e+17352);if load64(e+17360) {return s;}
    if !s {
        s=en_alloc(16+48*load64(e));if !s {return 0;}
        store64(s+8,load64(e));store64(e+17352,s);
    }
    let count=0;let n=load64(root+16);
    while n {
        let branch=load64(n+320) && !(load64(n+56)&ENGINE_NO_COLLISION);
        if branch && load64(n+40) && !(load64(n+56)&ENGINE_OVERLAY) {
            en_mesh_extent(s+16+48*count,n,en_mesh(e,load64(n+40)));count=count+1;
        }
        if branch && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    store64(s,count);store64(e+17360,1);return s;
}
// Optional level walking for viewers. Attached cameras consume look only.
// Keep submillimetre remainders so speed is independent of frame rate.
fn engine_fps_step(f,held,elapsed_us) {
    if !en_fps_ready(f) || elapsed_us<0 {return 0;}
    if engine_fps_subject(f) || !(held&15) || !elapsed_us || !load64(f+72) {return 1;}
    let e=load64(f);let p=e+7168;
    game_move_direction(p,load64(f+32),held);
    let length=load64(f+72)*en_min(100000,elapsed_us);
    let x=game_x(p)*length+load64(f+112);let z=game_z(p)*length+load64(f+120);
    let dx=x/1000000000000;let dz=z/1000000000000;
    if load64(f+80) && (dx || dz) {
        let s=engine_collision_solids(e);if !s {return 0;}
        // Clear the conservative floor padding without stepping over walls.
        let lift=en_min(10,load64(f+88)-1);
        game_place(p,load64(f+8),load64(f+16)-load64(f+88)+lift,load64(f+24));
        store64(p+24,load64(f+96));store64(p+32,load64(f+104)-lift);
        dx=game_sweep(p,s,0,dx);dz=game_sweep(p,s,16,dz);
    }
    let ex=load64(f+8)+dx;let ez=load64(f+24)+dz;
    if !en_coord(ex) || !en_coord(ez) {return 0;}
    store64(f+112,x%1000000000000);store64(f+120,z%1000000000000);
    if !dx && !dz {return 1;}
    store64(f+8,ex);store64(f+24,ez);return en_fps_apply(f,0);
}
// Shared input sample. Only independent walking consumes the movement mask.
// A game with a mount can use the same keys to drive its own fixed ticks.
fn engine_fps_input(f,held,dx,dy,elapsed_us) {
    if !en_fps_ready(f) || elapsed_us<0 {return 0;}
    let e=load64(f);let before=load64(e+144);
    if !engine_fps_mouse(f,dx,dy) || !engine_fps_step(f,held,elapsed_us) {return 0;}
    store64(f+176,held);store64(f+184,load64(e+144)!=before);return 1;
}
fn engine_fps_held(f) {if !f {return 0;}return load64(f+176);}
fn engine_fps_moving(f) {return f && load64(f+184);}
