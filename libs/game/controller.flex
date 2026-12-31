import "vector.flex";
import "../math/fixed3.flex";
// Horizontal unit motion in millionths. The low four bits are forward,
// back, left and right. Zero yaw faces -Z, positive yaw turns right.
fn game_move_direction(out,yaw,held) {
    if !out {return 0;}
    let x=((held>>3)&1)-((held>>2)&1);let z=((held>>1)&1)-(held&1);
    if !x && !z {return game_vector(out,0,0,0);}
    let s=fixed3_sin(yaw%360000);let c=fixed3_cos(yaw%360000);
    game_vector(out,x*c-z*s,0,x*s+z*c);
    if x && z {fixed3_normalize(out);}
    return out;
}
// Kinematic, Y-up character against static axis-aligned solids. Integers
// are millimetres and millimetres/tick. This controller is independent of
// the optional rigid body solver. Positions refer to the centre of the feet.
fn game_solids(capacity) {
    if capacity<1 || capacity>65536 {return 0;}
    let s=alloc(16+capacity*48);store64(s,0);store64(s+8,capacity);return s;
}
fn game_solid(s,x0,y0,z0,x1,y1,z1) {
    let count=load64(s);
    if count>=load64(s+8) || x0>=x1 || y0>=y1 || z0>=z1 {return 0;}
    let b=s+16+count*48;
    store64(b,x0);store64(b+8,y0);store64(b+16,z0);
    store64(b+24,x1);store64(b+32,y1);store64(b+40,z1);
    store64(s,count+1);return 1;
}
fn game_place(p,x,y,z) {
    store64(p,x);store64(p+8,y);store64(p+16,z);
    store64(p+40,0);store64(p+48,0);return p;
}
fn game_character(x,y,z,radius,height) {
    if radius<1 || height<1 {return 0;}
    let p=alloc(56);store64(p+24,radius);store64(p+32,height);
    return game_place(p,x,y,z);
}
fn game_grounded(p) {return load64(p+48);}
fn game_overlap(low,high,b,axis) {
    return high>load64(b+axis) && low<load64(b+axis+24);
}
// Sweep to the nearest blocking plane, so a thin wall or floor cannot be
// skipped by a large step. Resolve axes separately to allow wall sliding.
fn game_sweep(p,s,axis,delta) {
    if !delta || (axis!=0 && axis!=8 && axis!=16) {return 0;}
    if axis==8 {store64(p+48,0);}
    let r=load64(p+24);let h=load64(p+32);
    let at=load64(p+axis);let low=at-r;let high=at+r;
    if axis==8 {low=at;high=at+h;}
    let i=0;
    while i<load64(s) {
        let b=s+16+i*48;
        if (axis==0 || game_overlap(game_x(p)-r,game_x(p)+r,b,0)) &&
           (axis==8 || game_overlap(game_y(p),game_y(p)+h,b,8)) &&
           (axis==16 || game_overlap(game_z(p)-r,game_z(p)+r,b,16)) {
            let front=load64(b+axis)-high;let back=load64(b+axis+24)-low;
            if delta>0 && front>=0 && front<delta {delta=front;}
            if delta<0 && back<=0 && back>=delta {
                delta=back;
                if axis==8 {store64(p+48,1);}
            }
        }
        i=i+1;
    }
    store64(p+axis,at+delta);return delta;
}
fn game_walk(p,s,dx,dz,jump,gravity) {
    if gravity<1 {return 0;}
    let vy=load64(p+40);
    if jump>0 && game_grounded(p) {vy=jump;}
    game_sweep(p,s,0,dx);game_sweep(p,s,16,dz);
    vy=vy-gravity;
    let travelled=game_sweep(p,s,8,vy);
    if game_grounded(p) || travelled!=vy {vy=0;}
    store64(p+40,vy);return 1;
}
