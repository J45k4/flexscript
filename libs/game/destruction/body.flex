import "solid.flex";
import "../physics.flex";

fn ds_metres(out,x,y,z){
    return ph_vset(out,game_ph_metres(x),game_ph_metres(y),game_ph_metres(z));
}
fn ds_fraction(n){return ph_mul(gpu_f32_from_i64(n),0x358637bd);}
fn ds_read_fraction(n){return game_ph_round(ph_mul(n,0x49742400));}

// The SDK integrates rotation about principal axes. Diagonalise each
// irregular solid once so an off-axis impulse also turns a slanted shard
// correctly. Six independent entries of inertia per unit mass in cm^2:
// xx, yy, zz, yz, zx, xy. Cyclic Jacobi rotations accumulate in q.
fn ds_principal_turn(m,q,i,j,k){
    let cross=load64(m+24+k);
    if ph_lt(ph_abs(cross),0x38d1b717) {return 0;}
    let x=load64(m+i);let y=load64(m+j);
    let tau=ph_div(ph_sub(x,y),ph_add(cross,cross));
    let one=0x3f800000;
    let t=ph_rcp(ph_add(ph_abs(tau),ph_sqrt(ph_add(one,ph_mul(tau,tau)))));
    if ph_lt(tau,0) {t=ph_neg(t);}
    let c=ph_rsqrt(ph_add(one,ph_mul(t,t)));let s=ph_mul(c,t);
    let u=load64(m+24+j);let v=load64(m+24+i);
    store64(m+i,ph_add(x,ph_mul(cross,t)));
    store64(m+j,ph_sub(y,ph_mul(cross,t)));
    store64(m+24+j,ph_add(ph_mul(c,u),ph_mul(s,v)));
    store64(m+24+i,ph_sub(ph_mul(c,v),ph_mul(s,u)));
    store64(m+24+k,0);
    let turn=m+48;ph_vset(turn,0,0,0);
    let half=ph_sqrt(ph_mul(0x3f000000,ph_add(one,c)));
    store64(turn+24,half);store64(turn+k,ph_div(s,ph_add(half,half)));
    ph_qmul(q,q,turn);
    return 1;
}
fn ds_principal_axes(p,m){
    let q=p+160;let k=0;
    while k<48 {store64(m+k,gpu_f32_from_i64(load64(p+112+k)));k=k+8;}
    ph_vset(q,0,0,0);store64(q+24,0x3f800000);
    let pass=0;
    while pass<5 {
        let turns=ds_principal_turn(m,q,0,8,16);
        turns=turns+ds_principal_turn(m,q,8,16,0);
        turns=turns+ds_principal_turn(m,q,16,0,8);
        if !turns {return ph_qnorm(q);}
        pass=pass+1;
    }
    return ph_qnorm(q);
}
fn ds_moment(m,k,mass){
    // Keep the moment positive at the 1 cm resolution of the integral.
    return ph_mul(mass,ph_mul(ph_max(0x3f800000,load64(m+k)),0x38d1b717));
}

// Register a measured fragment in a Y-up ph_world. Supply the original
// model's world origin (mm) and the mass of this piece (kg). Returns the
// zero-based solver ID, or -1. The solid retains the inverse principal frame.
fn destruction_body(w,p,x,y,z,kg){
    if !w || !p || !destruction_volume6(p) || ds_solid_error(p) || kg<1 || load64(w+8)>=load64(w+40) {return -1;}
    let mass=gpu_f32_from_i64(kg);let centre=destruction_center(p);
    let m=ph_scratch(w);let q=p+160;
    if !ds_principal_axes(p,m) {return -1;}
    let id=ph_body_add_raw(w,1,game_ph_metres(x+game_x(centre)),game_ph_metres(y+game_y(centre)),
        game_ph_metres(z+game_z(centre)),mass,ds_moment(m,0,mass),ds_moment(m,8,mass),ds_moment(m,16,mass));
    if id<0 {return -1;}
    ph_body_set_quat_raw(w,id,load64(q),load64(q+8),load64(q+16),load64(q+24));
    ph_scale(q,q,0xbf800000);
    return id;
}
// Return the centre (mm) followed by the model-to-world quaternion
// (x,y,z,w in millionths). The solver uses a different, principal frame.
fn destruction_pose(w,id,p,out){
    if !w || id<0 || id>=load64(w+8) || !p || !out {return 0;}
    let b=ph_body(w,id);
    game_vector(out,game_ph_mm(load64(b+8)),game_ph_mm(load64(b+16)),game_ph_mm(load64(b+24)));
    let q=ph_scratch(w);ph_qmul(q,b+32,p+160);
    game_vector(out+24,ds_read_fraction(load64(q)),ds_read_fraction(load64(q+8)),ds_read_fraction(load64(q+16)));
    store64(out+48,ds_read_fraction(load64(q+24)));
    return out;
}
// World-space lever arm in mm and impulse in kg mm/s. Offset hits spin
// the body through its actual inverse inertia tensor.
fn destruction_impulse(w,id,rx,ry,rz,jx,jy,jz){
    if !w || id<0 || id>=load64(w+8) || load64(ph_body(w,id))!=1 {return 0;}
    let r=ph_scratch(w);let impulse=r+24;
    ds_metres(r,rx,ry,rz);ds_metres(impulse,jx,jy,jz);
    ph_impulse(ph_body(w,id),r,impulse,0x3f800000,impulse+24);
    return 1;
}
