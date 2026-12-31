import "body.flex";
import "soil.flex";

// The static ground owns solver ID zero. Each occupied slot i maps to
// solver ID i+1. A game can reserve a range for scripted attachments.
// Borrowed pointers remain stable through resets. No per-step allocation.
global DS_STATE_BYTES=296;
global DS_QUIET=30;
fn destruction_world(capacity,contacts,g){
    if !g || capacity<1 || capacity>512 || contacts<1 || contacts>65536 {return 0;}
    let arena=gr_zero(alloc(216),216);
    store64(arena,capacity);store64(arena+8,alloc(ph_world_bytes_raw(capacity+1,0,contacts,0)));
    store64(arena+16,g);store64(arena+24,alloc(capacity*8));
    store64(arena+32,alloc(capacity*DS_STATE_BYTES));
    store64(arena+40,alloc(capacity*DS_LIMIT*24));store64(arena+48,alloc(capacity*DS_LIMIT*32));
    store64(arena+56,alloc(capacity*capacity*8));store64(arena+64,alloc(DS_LIMIT*8));
    store64(arena+72,contacts);store64(arena+80,alloc(contacts*24));
    store64(arena+88,alloc(capacity*8));store64(arena+96,alloc(capacity*8));
    store64(arena+104,alloc(capacity*destruction_impact_bytes()));
    return destruction_reset(arena);
}
fn destruction_physics(arena){return load64(arena+8);}
fn destruction_surface(arena){return load64(arena+16);}
fn destruction_order(arena){return load64(arena+88);}
fn destruction_queue(arena){return load64(arena+96);}
fn destruction_strikes(arena){return load64(arena+80);}
fn destruction_reset(arena){
    if !arena {return 0;}
    let n=load64(arena);let w=destruction_physics(arena);
    gr_zero(load64(arena+24),n*8);gr_zero(load64(arena+32),n*DS_STATE_BYTES);
    gr_zero(load64(arena+56),n*n*8);gr_zero(arena+112,104);
    ph_world_init_raw(w,n+1,0,load64(arena+72),0);
    ph_settings_raw(w,0x3c088889,8,0x3f333333,0x3e19999a);
    ph_vset(w+128,0,0xc11cf5c3,0);
    ph_body_add_raw(w,0,0,0,0,0,0,0,0);
    return arena;
}
// Centre xyz, quaternion xyzw, quiet ticks, first and last impact,
// min/max bounds, contact and impulse, island, support flag, accumulated
// impulse, rest pose, work, slip, attached flag, substep rate and sweep.
fn ds_state(arena,i){return load64(arena+32)+i*DS_STATE_BYTES;}
fn ds_shape(arena,i){return load64(load64(arena+24)+i*8);}
fn ds_point(arena,i,j){return load64(arena+40)+(i*DS_LIMIT+j)*24;}
fn ds_plane(arena,i,j){return load64(arena+48)+(i*DS_LIMIT+j)*32;}
fn ds_valid(arena,i){return arena && i>=0 && i<load64(arena);}
fn destruction_state(arena,i){
    if !ds_valid(arena,i) {return 0;}return ds_state(arena,i);
}
fn destruction_shape(arena,i){
    if !ds_valid(arena,i) {return 0;}return ds_shape(arena,i);
}
fn destruction_world_point(arena,i,j){
    let p=destruction_shape(arena,i);
    if !p || j<0 || j>=load64(p) {return 0;}return ds_point(arena,i,j);
}
fn destruction_world_plane(arena,i,j){
    let p=destruction_shape(arena,i);
    if !p || j<0 || j>=load64(p+8) {return 0;}return ds_plane(arena,i,j);
}
// v' = v + 2 q.xyz cross (q.xyz cross v + q.w v).
fn destruction_rotate(out,q,x,y,z,sign){
    let a=game_x(q);let b=game_y(q);let c=game_z(q);let w=load64(q+24)*sign;
    let u=(b*z-c*y+w*x)/1000;let v=(c*x-a*z+w*y)/1000;let r=(a*y-b*x+w*z)/1000;
    return game_vector(out,x+(b*r-c*v)/500000000,y+(c*u-a*r)/500000000,z+(a*v-b*u)/500000000);
}
