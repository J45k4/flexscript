import "timeline.flex";
import "camera.flex";

// A rig is a group of ordinary channels. The same sequence can also own
// actor motion, lights, joint animation, remaps or other application data.
global CINE_EYE = 0;
global CINE_TARGET = 3;
global CINE_ROLL = 6;
global CINE_FOCAL = 7;
global CINE_FOCUS = 8;
global CINE_FSTOP = 9;
global CINE_DOLLY = 10;
global CINE_RIG_CHANNELS = 11;

fn cine__read(seq,channel,us,fallback) {
    let t=cine_channel(seq,channel);
    if !cine_count(t) {return fallback;}
    return cine_value_us(t,us);
}

// Key the camera and optics together. The independent dolly channel is
// untouched, so it can be adjusted over an existing animated rail.
fn cine_rig_key(seq,base,time_ms,ex,ey,ez,tx,ty,tz,roll,focal,focus,fstop) {
    if !cine__channels(seq,base,CINE_RIG_CHANNELS) ||
       !cine__can_key_range(seq,base,10,time_ms) ||
       !cine__xyz_ok(ex,ey,ez) || !cine__xyz_ok(tx,ty,tz) ||
       !cine__lens_ok(focal,focus,fstop) {return 0;}
    cine_key_xyz(seq,base+CINE_EYE,time_ms,ex,ey,ez);
    cine_key_xyz(seq,base+CINE_TARGET,time_ms,tx,ty,tz);
    cine_key(cine_channel(seq,base+CINE_ROLL),time_ms,roll);
    cine_key(cine_channel(seq,base+CINE_FOCAL),time_ms,focal);
    cine_key(cine_channel(seq,base+CINE_FOCUS),time_ms,focus);
    cine_key(cine_channel(seq,base+CINE_FSTOP),time_ms,fstop);
    return 1;
}

// A two-key, tangent-flat focus pull. Check both edits before writing.
fn cine_focus_pull(seq,base,start_ms,from,end_ms,to) {
    if !cine__channels(seq,base,CINE_RIG_CHANNELS) || start_ms>=end_ms ||
       !cine__time_ok(start_ms) || !cine__time_ok(end_ms) || from<=0 || to<=0 {return 0;}
    let t=cine_channel(seq,base+CINE_FOCUS);
    let a=cine_key_at(t,cine__lower(t,start_ms));
    let b=cine_key_at(t,cine__lower(t,end_ms));
    let extra=0;
    if !a || load64(a)!=start_ms {extra=extra+1;}
    if !b || load64(b)!=end_ms {extra=extra+1;}
    if cine_count(t)+extra>cine_capacity(t) {return 0;}
    cine_key_curve(t,start_ms,from,CINE_HERMITE,0,0);
    cine_key_curve(t,end_ms,to,CINE_HERMITE,0,0);
    return 1;
}

// The eye follows the authored spline. The target spline is an offset from
// an external subject (for example a simulated body or animated socket).
fn cine_follow_us(cam,seq,base,us,subject_x,subject_y,subject_z) {
    if !cam || !cine__channels(seq,base,CINE_RIG_CHANNELS) ||
       !cine__xyz_ok(subject_x,subject_y,subject_z) {return 0;}
    let x=cine__read(seq,base,us,0);
    let y=cine__read(seq,base+1,us,0);
    let z=cine__read(seq,base+2,us,CINE_Q);
    let tx=subject_x+cine__read(seq,base+3,us,0);
    let ty=subject_y+cine__read(seq,base+4,us,0);
    let tz=subject_z+cine__read(seq,base+5,us,0);
    if !cine__xyz_ok(x,y,z) || !cine__xyz_ok(tx,ty,tz) {return 0;}
    let travel=cine__read(seq,base+CINE_DOLLY,us,0);
    if travel {
        let d=cine__length(tx-x,ty-y,tz-z);
        if !d || travel>=d || travel< -1099511627776 {return 0;}
        x=x+cine__scale(tx-x,travel,d);
        y=y+cine__scale(ty-y,travel,d);
        z=z+cine__scale(tz-z,travel,d);
    }
    return cine_look(cam,x,y,z,tx,ty,tz,
        cine__read(seq,base+CINE_ROLL,us,0),cine__read(seq,base+CINE_FOCAL,us,50000),
        cine__read(seq,base+CINE_FOCUS,us,0),cine__read(seq,base+CINE_FSTOP,us,0));
}

fn cine_rig_us(cam,seq,base,us) {
    return cine_follow_us(cam,seq,base,us,0,0,0);
}

// Convention for direct camera playback: the shot ID is the first channel
// of its rig. Other applications can dispatch their own IDs with cine_shot.
fn cine_camera_sample(cam,seq,center_us,duration_us,index,count) {
    if !cine__sample_ok(duration_us,index,count) {return 0;}
    let cut=cine_find_cut_us(seq,center_us);
    if !cut {return 0;}
    let sample=cine_sample_us(center_us,duration_us,index,count);
    return cine_rig_us(cam,seq,cine_shot(cut),cine_source_us(seq,cut,sample));
}
