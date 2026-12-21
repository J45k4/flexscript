import "math.flex";

// 15 Q16 words. Keep this prefix identical for the host and renderer.
// Eye, right, up, forward, focal/sensor height, focus distance, lens radius.
global CINE_CAMERA_BYTES = 120;

fn cine_camera() {
    let c=alloc(CINE_CAMERA_BYTES);
    if c<=0 {return 0;}
    cine_look(c,0,0,0,0,0,-CINE_Q,0,50000,CINE_Q,0);
    return c;
}

fn cine_camera_free(cam) {
    if !cam {return 0;}
    return syscall(11,cam,CINE_CAMERA_BYTES,0,0,0,0)==0;
}

fn cine__xyz_ok(x,y,z) {
    let limit=1099511627776;
    return x>= -limit && x<=limit && y>= -limit && y<=limit && z>= -limit && z<=limit;
}

fn cine__lens_ok(focal,focus,fstop) {
    return focal>0 && focal<=2000000 && focus>=0 && fstop>=0 && fstop<=256*CINE_Q;
}

// Angles in microradians. Focal length in micrometres, 36 x 24 mm gate.
// Focus 0 tracks the target. An f-number of 0 requests a pinhole.
// A rejected edit leaves all 120 bytes untouched.
fn cine_look(cam,ex,ey,ez,tx,ty,tz,roll,focal,focus,fstop) {
    if !cam || !cine__xyz_ok(ex,ey,ez) || !cine__xyz_ok(tx,ty,tz) ||
       !cine__lens_ok(focal,focus,fstop) {return 0;}
    let x=tx-ex;
    let y=ty-ey;
    let z=tz-ez;
    if !x && !y && !z {return 0;}
    if !focus {focus=cine__length(x,y,z);}
    cine__vec(cam,ex,ey,ez);
    let r=cam+24;
    let up=cam+48;
    let f=cam+72;
    cine__norm(f,x,y,z);
    // right = forward x world up. At a pole choose the +X meridian.
    if !x && !z {cine__vec(r,CINE_Q,0,0);}
    else {cine__norm(r,-z,0,x);}
    let rx=load64(r);
    let rz=load64(r+16);
    cine__norm(up,-rz*load64(f+8),rz*load64(f)-rx*load64(f+16),rx*load64(f+8));
    if roll {
        let c=cine__cos(roll);
        let s=cine__sin(roll);
        let i=0;
        while i<24 {
            let a=load64(r+i);
            let b=load64(up+i);
            store64(r+i,cine__round(a*c+b*s,CINE_Q));
            store64(up+i,cine__round(b*c-a*s,CINE_Q));
            i=i+8;
        }
    }
    store64(cam+96,cine__round(focal*CINE_Q,24000));
    store64(cam+104,focus);
    let radius=0;
    if fstop {radius=cine__round(focal*CINE_Q*CINE_Q,2000000*fstop);}
    store64(cam+112,radius);
    return 1;
}

// Film coordinates in sensor heights, centre at (0,0), positive Y up.
// Returns XY and axial depth in a caller-owned 24-byte vector.
fn cine_project(out,cam,x,y,z) {
    if !out || !cam || !cine__xyz_ok(x,y,z) {return 0;}
    x=x-load64(cam);
    y=y-load64(cam+8);
    z=z-load64(cam+16);
    let depth=cine__dot(cam+72,x,y,z);
    if depth<=0 {return 0;}
    let focal=load64(cam+96);
    return cine__vec(out,cine__scale(cine__dot(cam+24,x,y,z),focal,depth),
        cine__scale(cine__dot(cam+48,x,y,z),focal,depth),depth);
}

// Sample a uniform-area aperture with a Q16 squared radius and an angle in
// microradians. The ray from the shifted origin meets the pinhole ray on
// the plane perpendicular to forward at the requested focus distance.
fn cine_ray(out,cam,sx,sy,radius_squared,angle) {
    if !out || !cam || radius_squared<0 || radius_squared>CINE_Q ||
       sx< -16*CINE_Q || sx>16*CINE_Q || sy< -16*CINE_Q || sy>16*CINE_Q {return 0;}
    let focal=load64(cam+96);
    let focus=load64(cam+104);
    if focal<=0 || focus<=0 {return 0;}
    let dx=cine__round(sx*CINE_Q,focal);
    let dy=cine__round(sy*CINE_Q,focal);
    let lx=0;
    let ly=0;
    if radius_squared && load64(cam+112) {
        let radius=cine__round(load64(cam+112)*fixed3_root(radius_squared*CINE_Q),CINE_Q);
        lx=cine__round(radius*cine__cos(angle),CINE_Q);
        ly=cine__round(radius*cine__sin(angle),CINE_Q);
    }
    let i=0;
    while i<24 {
        let r=load64(cam+24+i);
        let u=load64(cam+48+i);
        let offset=cine__round(r*lx+u*ly,CINE_Q);
        store64(out+i,load64(cam+i)+offset);
        store64(out+24+i,load64(cam+72+i)+cine__round(r*dx+u*dy,CINE_Q)-cine__round(offset*CINE_Q,focus));
        i=i+8;
    }
    cine__norm(out+24,load64(out+24),load64(out+32),load64(out+40));
    return out;
}

// Linear gain relative to ISO 100, 1/50 s, f/4. Reduce common factors
// before multiplying: 16 * 65536^3 / 2000000 = 35184372088832 / 15625.
fn cine_exposure(iso,shutter_us,fstop) {
    if iso<=0 || iso>10000000 || shutter_us<=0 || shutter_us>1000000000 ||
       fstop<=0 || fstop>256*CINE_Q {return 0;}
    return cine__scale(iso*shutter_us,35184372088832,fstop*fstop*15625);
}

fn cine__fps_ok(num,den) {return num>0 && num<=1000000 && den>0 && den<=1000000;}

// Evaluate each frame from its index to avoid accumulating rounded periods.
fn cine_frame_us(frame,fps_num,fps_den) {
    if !cine__fps_ok(fps_num,fps_den) {return 0;}
    return cine__scale(frame,1000000*fps_den,fps_num);
}

fn cine_shutter_us(fps_num,fps_den,angle_mdeg) {
    if !cine__fps_ok(fps_num,fps_den) || angle_mdeg<0 || angle_mdeg>360000 {return 0;}
    return cine__round(1000000*fps_den*angle_mdeg,360000*fps_num);
}

fn cine__sample_ok(duration_us,index,count) {
    return duration_us>=0 && duration_us<=1000000000000 && count>=1 && count<=1000000 &&
        index>=0 && index<count;
}

// Midpoints of N equal-duration strata of a centred box shutter.
fn cine_sample_us(center_us,duration_us,index,count) {
    if !cine__sample_ok(duration_us,index,count) {return 0;}
    return cine__sum(center_us,cine__round(duration_us*(2*index+1-count),2*count));
}
