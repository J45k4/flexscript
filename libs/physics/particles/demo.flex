// Two deterministic camera-independent shots. Each constructor returns
// an ordinary particle world. Advance in whole milliseconds, inspect the
// live leaves, export to a caller buffer and release with part_close.
import "field.flex";

fn part_demo_noise(i) {
    let v=(1103515245*i+12345)&0x7fffffff;
    return ((v^(v>>13))*2246822519)&0x7fffffff;
}
fn part_demo_tank(w,left,right,halfWidth) {
    let one=part_one(); let neg=part_neg(one);
    part_gravity(w,0,part_ratio(-981,100),0);
    part_plane(w,0,one,0,0);
    part_plane(w,one,0,0,left); part_plane(w,neg,0,0,part_neg(right));
    part_plane(w,0,0,one,part_neg(halfWidth)); part_plane(w,0,0,neg,part_neg(halfWidth));
    return w;
}
// A stream of two colours of gravel hits a fixed, rounded deflector.
// The active region is centred just above the impact site.
fn part_demo_sand() {
    let w=part_world(641,8192);
    if !w { return 0; }
    part_demo_tank(w,part_i(-1),part_ratio(13,10),part_ratio(9,20));
    part_settings(w,3,part_ratio(1,8),part_ratio(1,240));
    part_focus(w,0,part_ratio(23,100),0,part_ratio(21,100),part_ratio(35,100),1);
    part_merge_speed(w,part_one());
    part_tag(part_rigid(w,part_ratio(6,100),part_ratio(11,100),0,part_ratio(13,100),0),3);
    let i=0;
    while i<80 {
        let seed=part_demo_noise(i+121);
        let x=part_ratio(-680+96*(i%4)+seed%7,1000);
        let y=part_ratio(500+96*((i/4)%5)+(seed/7)%7,1000);
        let z=part_ratio(-144+96*(i/20)+(seed/49)%7,1000);
        let r=part_ratio(39+(seed/343)%6,1000);
        let m=f64_mul(part_i(1800),f64_mul(0x4010c152382d7366,part_cube(r)));
        let p=part_grain(w,x,y,z,r,m);
        if !p { part_close(w); return 0; }
        part_tag(p,1+((seed/17)&1));
        part_velocity(p,part_ratio(1470+(seed/31)%300,1000),part_ratio(-17,100),part_ratio((seed/23)%241-120,1000));
        part_surface(p,part_ratio(7,10),part_ratio(1,2),part_ratio(1,8),part_ratio(1,5));
        i=i+1;
    }
    return w;
}
// An unsupported column falls and flows around a submerged sphere.
fn part_demo_water() {
    let w=part_world(121,7260);
    if !w { return 0; }
    part_demo_tank(w,part_ratio(-4,5),part_ratio(4,5),part_ratio(1,4));
    part_settings(w,2,part_ratio(1,8),part_ratio(1,240));
    part_fluid(w,part_i(1000),part_i(10),part_ratio(1,1000),part_ratio(72,1000));
    part_tag(part_rigid(w,part_ratio(11,100),part_ratio(8,100),part_ratio(4,100),part_ratio(11,100),0),3);
    let i=0;
    while i<120 {
        let x=part_ratio(-725+100*(i%5),1000);
        let y=part_ratio(50+100*((i/5)%6),1000);
        let z=part_ratio(-150+100*(i/30),1000);
        if !part_liquid(w,x,y,z,part_ratio(1,20)) { part_close(w); return 0; }
        i=i+1;
    }
    return w;
}
fn part_demo_field() {
    return part_field_new(77,41,33,part_ratio(-19,20),part_ratio(-3,20),part_ratio(-2,5),part_ratio(1,40));
}
fn part_demo_step(w,ms) {
    if !w || ms<0 || part_fault(w) { return 0; }
    let dt=part_ratio(1,1000); let i=0;
    while i<ms {
        if part_advance(w,dt)<0 { return 0; }
        i=i+1;
    }
    return 1;
}
