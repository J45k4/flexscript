fn camera_dot(a,b) {
    return (load64(a)*load64(b)+load64(a+8)*load64(b+8)+load64(a+16)*load64(b+16))/65536;
}

fn camera_orthonormal(c) {
    let r=c+24;
    let u=c+48;
    let f=c+72;
    check_close(camera_dot(r,r),65536,5,"right unit length");
    check_close(camera_dot(u,u),65536,5,"up unit length");
    check_close(camera_dot(f,f),65536,3,"forward unit length");
    check_close(camera_dot(r,u),0,3,"right perpendicular to up");
    check_close(camera_dot(r,f),0,3,"right perpendicular to forward");
    check_close(camera_dot(u,f),0,3,"up perpendicular to forward");
    let x=load64(r+8)*load64(u+16)-load64(r+16)*load64(u+8);
    let y=load64(r+16)*load64(u)-load64(r)*load64(u+16);
    let z=load64(r)*load64(u+8)-load64(r+8)*load64(u);
    check_close(x/65536,-load64(f),4,"right cross up = -forward X");
    check_close(y/65536,-load64(f+8),4,"right cross up = -forward Y");
    check_close(z/65536,-load64(f+16),4,"right cross up = -forward Z");
    return 0;
}

fn check_basis() {
    let q=65536;
    let guard=alloc(136);
    store64(guard,451);
    store64(guard+128,972);
    let c=guard+8;
    ft_require(cine_look(c,-q,2*q,3*q,-q,2*q,0,0,50000,0,2*q),"canonical pose");
    ft_eq(load64(c),-q,"eye X");
    ft_eq(load64(c+8),2*q,"eye Y");
    ft_eq(load64(c+16),3*q,"eye Z");
    ft_eq(load64(c+24),q,"right +X");
    ft_eq(load64(c+56),q,"up +Y");
    ft_eq(load64(c+88),-q,"forward -Z");
    ft_eq(load64(c+96),136533,"50 mm lens / 24 mm sensor height");
    ft_eq(load64(c+104),3*q,"automatic focus at target");
    ft_eq(load64(c+112),819,"f/2 gives a 12.5 mm radius");
    ft_eq(load64(guard),451,"no write before camera");
    ft_eq(load64(guard+128),972,"no write beyond 120 bytes");
    ft_require(cine_look(c,0,0,0,0,0,-q,1570796,24000,7*q,0),"positive quarter-turn roll");
    ft_eq(load64(c+32),q,"roll rotates right to up");
    ft_eq(load64(c+48),-q,"roll rotates up to left");
    ft_eq(load64(c+104),7*q,"explicit focus overrides target");
    ft_eq(load64(c+112),0,"pinhole");
    ft_require(cine_look(c,0,0,0,0,q,0,0,35000,0,0),"look up");
    ft_eq(load64(c+24),q,"at pole use X reference");
    ft_eq(load64(c+64),q,"up for vertical gaze");
    camera_orthonormal(c);
    ft_require(cine_look(c,0,0,0,0,-q,0,-2600000,35000,0,0),"look down with roll");
    camera_orthonormal(c);
    ft_require(cine_look(c,0,0,0,1,1,-1,0,85000,0,0),"tiny diagonal");
    check_close(load64(c+72),37837,1,"normalise before rounding tiny vectors");
    camera_orthonormal(c);
    ft_require(cine_look(c,-9000000000,4000000000,123,9000000000,30000000,400123,
        -7489131,85000,0,0),"large coordinates and multi-turn roll");
    camera_orthonormal(c);
    ft_require(cine_look(c,0,0,0,300000000000,400000000000,0,0,35000,0,0),"long focus pull");
    ft_eq(load64(c+104),500000000000,"wide focus length retains full Q16 precision");
    let old=alloc(120);
    let j=0;
    while j<120 {store64(old+j,load64(c+j));j=j+8;}
    ft_ok(!cine_look(c,0,0,0,0,0,0,0,50000,0,0),"reject coincident eye and target");
    ft_ok(!cine_look(c,0,0,0,1,0,0,0,0,0,0),"reject zero focal length");
    ft_ok(!cine_look(c,0,0,0,1,0,0,0,50000,-1,0),"reject negative focus");
    ft_ok(!cine_look(c,0,0,0,1,0,0,0,50000,0,-1),"reject negative f-stop");
    ft_bytes_eq(c,old,120,"invalid edit preserves previous view");
    return 0;
}

// For the -Z reference camera intersect a generated ray with z = -depth.
// This check is independent of the camera's projection implementation.
fn ray_plane(ray,axis,depth) {
    return load64(ray+axis)-load64(ray+24+axis)*(depth+load64(ray+16))/load64(ray+40);
}

fn check_lens() {
    let q=65536;
    let c=cine_camera();
    let p=alloc(24);
    let ray=alloc(48);
    ft_require(cine_look(c,0,0,0,0,0,-q,0,24000,5*q,0),"24 mm pinhole");
    ft_require(cine_project(p,c,3*q,2*q,-4*q),"project gate corner");
    ft_eq(load64(p),3*q/4,"36 mm gate width");
    ft_eq(load64(p+8),q/2,"24 mm gate height");
    ft_eq(load64(p+16),4*q,"axial depth");
    ft_ok(!cine_project(p,c,0,0,q) && !cine_project(p,c,0,0,0),"reject behind and on lens");
    ft_require(cine_ray(ray,c,3*q/4,q/2,q,1000000),"pinhole ray");
    ft_eq(load64(ray),0,"pinhole ignores aperture sample");
    check_close(ray_plane(ray,0,4*q),3*q,5,"recover world X");
    check_close(ray_plane(ray,8,4*q),2*q,5,"recover world Y");
    ft_require(cine_look(c,0,0,0,0,0,-q,0,50000,5*q,2*q),"50 mm f/2");
    ft_require(cine_ray(ray,c,0,0,q,0),"rim ray");
    ft_eq(load64(ray),819,"lens rim origin");
    check_close(ray_plane(ray,0,5*q),0,3,"centre ray converges at focus");
    check_close(ray_plane(ray,0,5*q/2),410,2,"half-depth blur radius");
    check_close(ray_plane(ray,0,10*q),-819,5,"far defocus changes sign");
    ft_require(cine_ray(ray,c,0,0,q/4,1570796),"quarter area");
    check_close(load64(ray+8),410,1,"uniform area sample has half radius");
    let i=0;
    while i<8 {
        ft_require(cine_ray(ray,c,q/4,-q/8,q,i*785398),"off-axis rim ray");
        check_close(camera_dot(ray+24,ray+24),q,3,"unit ray direction");
        check_close(ray_plane(ray,0,5*q),39322,10,"all lens origins focus on same off-axis X");
        check_close(ray_plane(ray,8,5*q),-19661,10,"all lens origins focus on same off-axis Y");
        i=i+1;
    }
    ft_ok(!cine_ray(ray,c,0,0,q+1,0),"reject out-of-disk sample");
    ft_require(cine_look(c,0,0,0,0,0,-q,0,50000,5*q,4*q),"stop down");
    ft_eq(load64(c+112),410,"f/4 halves radius");
    ft_ok(cine_camera_free(c),"release camera");
    return 0;
}

fn check_shutter() {
    let q=65536;
    ft_eq(cine_exposure(100,20000,4*q),q,"reference exposure");
    ft_eq(cine_exposure(200,20000,4*q),2*q,"double ISO");
    ft_eq(cine_exposure(100,10000,4*q),q/2,"half shutter");
    ft_eq(cine_exposure(100,20000,8*q),q/4,"aperture area law");
    ft_eq(cine_exposure(100,20000,0),0,"pinhole has no metered exposure");
    ft_eq(cine_shutter_us(24,1,180000),20833,"180 degrees at 24 fps");
    ft_eq(cine_shutter_us(24000,1001,180000),20854,"fractional frame rate");
    ft_eq(cine_shutter_us(25,1,360000),40000,"full frame shutter");
    ft_eq(cine_shutter_us(0,1,180000),0,"reject zero frame rate");
    ft_eq(cine_frame_us(24000,24000,1001),1001000000,"no accumulated time drift");
    ft_eq(cine_frame_us(-1,24,1),-41667,"negative frame index");
    ft_eq(cine_sample_us(1000000,20000,0,4),992500,"first stratum");
    ft_eq(cine_sample_us(1000000,20000,3,4),1007500,"last stratum");
    ft_eq(cine_sample_us(1000000,20000,0,1),1000000,"one sample at centre");
    ft_eq(cine_sample_us(1000000,0,1,8),1000000,"zero-duration shutter");
    ft_eq(cine_sample_us(1000000,20000,4,4),0,"reject invalid index");
    ft_eq(cine_sample_us(9223372036854775807,20000,3,4),9223372036854775807,"saturate late sample");
    ft_eq(cine_sample_us(0x8000000000000000,20000,0,4),0x8000000000000000,"saturate early sample");
    return 0;
}

fn check_rig() {
    let q=65536;
    let s=cine_sequence(2*CINE_RIG_CHANNELS,4,2);
    let c=cine_camera();
    ft_require(cine_rig_key(s,0,0,-2*q,0,5*q,-2*q,0,0,0,24000,0,0),"start rail");
    ft_require(cine_rig_key(s,0,1000,2*q,0,5*q,2*q,0,0,0,48000,0,2*q),"end rail");
    ft_require(cine_key(cine_channel(s,CINE_DOLLY),500,q),"dolly offset");
    ft_require(cine_rig_us(c,s,0,500000),"evaluate animated camera");
    ft_eq(load64(c),0,"eye spline midpoint");
    ft_eq(load64(c+16),4*q,"dolly advances eye along rail view");
    ft_eq(load64(c+104),4*q,"dolly maintains subject focus");
    ft_eq(load64(c+96),3*q/2,"interpolated focal length");
    ft_require(cine_follow_us(c,s,0,500000,0,3*q,q),"track moving subject");
    check_close(load64(c+80),39322,2,"forward follows subject Y");
    check_close(load64(c+88),-52429,2,"forward follows subject Z");
    check_close(load64(c+104),4*q,2,"autofocus follows subject");
    ft_require(cine_focus_pull(s,0,0,2*q,1000,6*q),"key independent rack focus");
    ft_require(cine_rig_us(c,s,0,250000),"sample focus pull");
    ft_eq(load64(c+104),2*q+40960,"quarter eased focus pull");
    let other=CINE_RIG_CHANNELS;
    ft_require(cine_rig_key(s,other,0,100*q,0,4*q,100*q,0,0,0,85000,q,0),"second camera");
    ft_require(cine_cut(s,0,1000,0,0,1000,-1) && cine_cut(s,1000,2000,other,0,0,-1),"edit two cameras");
    ft_require(cine_camera_sample(c,s,999999,20000,3,4),"late sample of outgoing shot");
    check_close(load64(c),2*q,1,"outgoing shutter stays on original camera");
    ft_require(cine_camera_sample(c,s,1000000,20000,0,4),"early sample of incoming shot");
    ft_eq(load64(c),100*q,"incoming shutter never samples previous camera");
    ft_ok(!cine_camera_sample(c,s,2000000,20000,0,4),"no camera in gap");
    ft_ok(!cine_camera_sample(c,s,1000000,20000,4,4),"invalid shutter sample");
    cine_key(cine_channel(s,CINE_DOLLY),500,5*q);
    ft_ok(!cine_rig_us(c,s,0,500000),"reject dolly crossing target");
    ft_eq(load64(c),100*q,"invalid rig preserves previous pose");
    cine_sequence_free(s);
    s=cine_sequence(11,1,0);
    ft_ok(!cine_focus_pull(s,0,0,q,1000,2*q),"rack focus requires two slots");
    ft_eq(cine_count(cine_channel(s,CINE_FOCUS)),0,"no partial focus key");
    cine_key(cine_channel(s,CINE_FSTOP),500,q);
    ft_ok(!cine_rig_key(s,0,0,0,0,q,0,0,0,0,50000,q,0),"full channel rejects whole pose");
    ft_eq(cine_count(cine_channel(s,CINE_EYE)),0,"no partial rig write");
    cine_sequence_free(s);
    cine_camera_free(c);
    return 0;
}
