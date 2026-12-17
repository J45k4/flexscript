// Fixed 60 Hz game coordinates (Y-up, mm) <-> physics (Z-up, metres).
// Rotate about X so handedness and angular velocities are preserved. Rebase
// before converting to binary32 to retain millimetre precision far from zero.
import "vector.flex";
import "../physics/articulation.flex";

fn game_ph_metres(mm) {return ph_mul(gpu_f32_from_i64(mm),0x3a83126f);}
fn game_ph_round(value) {
    if ph_lt(value,0) {return gpu_f32_to_i64(ph_sub(value,0x3f000000));}
    return gpu_f32_to_i64(ph_add(value,0x3f000000));
}
fn game_ph_mm(value) {return game_ph_round(ph_mul(value,0x447a0000));}
fn game_ph_point(out,point,origin) {
    return ph_vset(out,game_ph_metres(game_x(point)-game_x(origin)),game_ph_metres(game_z(origin)-game_z(point)),
        game_ph_metres(game_y(point)-game_y(origin)));
}
fn game_ph_speed(speed) {return ph_mul(gpu_f32_from_i64(speed),0x3d75c28f);}
fn game_ph_velocity(out,vx,vy,vz) {
    return ph_vset(out,game_ph_speed(vx),game_ph_speed(-vz),game_ph_speed(vy));
}
fn game_ph_gravity(world,gravity) {
    store64(world+144,ph_mul(gpu_f32_from_i64(-gravity),0x40666666));
}
// The centre and extent are computed in half millimetres. Clipping a distant
// face keeps a large floor from losing precision under a small collider.
fn game_ph_box(world,id,box,origin) {
    let x=game_max(-100000,game_x(box)-game_x(origin));let u=game_min(100000,game_x(box+24)-game_x(origin));
    let y=game_max(-100000,game_y(box)-game_y(origin));let v=game_min(100000,game_y(box+24)-game_y(origin));
    let z=game_max(-100000,game_z(box)-game_z(origin));let w=game_min(100000,game_z(box+24)-game_z(origin));
    if x>=u || y>=v || z>=w {return -1;}
    return ph_shape_add_raw(world,id,1,ph_mul(game_ph_metres(x+u),0x3f000000),
        ph_mul(game_ph_metres(-z-w),0x3f000000),ph_mul(game_ph_metres(y+v),0x3f000000),
        ph_mul(game_ph_metres(u-x),0x3f000000),ph_mul(game_ph_metres(w-z),0x3f000000),
        ph_mul(game_ph_metres(v-y),0x3f000000));
}

// A borrowed game_character can participate in a contact solve without
// moving twice. Its controller owns gravity and the only position update.
// Give the solver its true inertia and speed, then return the new velocity.
fn game_ph_dynamic_box(world,origin,p,vx,vz,kg) {
    let mass=gpu_f32_from_i64(kg);
    let r=game_ph_metres(load64(p+24));let h=ph_mul(game_ph_metres(load64(p+32)),0x3f000000);
    let id=ph_box_body_raw(world,1,game_ph_metres(game_x(p)-game_x(origin)),game_ph_metres(game_z(origin)-game_z(p)),
        ph_add(game_ph_metres(game_y(p)-game_y(origin)),h),mass,r,r,h);
    if id<0 {return -1;}
    let body=ph_body(world,id);
    game_ph_velocity(body+64,load64(vx),load64(p+40),load64(vz));
    ph_scale(body+144,world+128,ph_neg(mass));
    return id;
}
fn game_ph_tick_speed(value) {return game_ph_round(ph_mul(value,0x41855555));}
fn game_ph_return_velocity(world,id,p,vx,vz) {
    let body=ph_body(world,id);
    store64(vx,game_ph_tick_speed(load64(body+64)));
    store64(vz,-game_ph_tick_speed(load64(body+72)));
    store64(p+40,game_ph_tick_speed(load64(body+80)));
}
