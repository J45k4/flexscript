// Convert a film rig to an orbit camera at the current Studio playhead.
// The edit clock and the rig clock can differ. The caller chooses which
// samples become keys and whether the interpolation is dense or sparse.
import "scene.flex";
import "../cinema/rig.flex";
import "../scene/world.flex";

fn studio_rig_pose(s,seq,base,us,shutter) {
    if !s || !STU_OPTICS_ENABLED || shutter<0 || shutter>360000 {return 0;}
    let cam=s+5200;let p=s+5504;
    if !cine_rig_us(cam,seq,base,us) {return 0;}
    let x=cine__read(seq,base+CINE_TARGET,us,0);let dx=load64(cam)-x;
    let y=cine__read(seq,base+CINE_TARGET+1,us,0);let dy=load64(cam+8)-y;
    let z=cine__read(seq,base+CINE_TARGET+2,us,0);let dz=load64(cam+16)-z;
    if sc_abs(dx)>1024*65536 || sc_abs(dy)>1024*65536 || sc_abs(dz)>1024*65536 {return 0;}
    bytes_fill(p,0,128);sc_v(p+8,x,y,z);
    sc_v(p+32,fixed3_atan2_mdeg(dx,dz),fixed3_atan2_mdeg(dy,sc_length(dx,0,dz)),sc_length(dx,dy,dz));
    store64(p+56,cine__read(seq,base+CINE_FOCAL,us,50000));
    let roll=cine__read(seq,base+CINE_ROLL,us,0);if sc_abs(roll)>62831854 {return 0;}
    store64(p+64,label_round(roll*18000000,314159265));
    store64(p+72,cine__read(seq,base+CINE_FOCUS,us,0));
    store64(p+80,cine__read(seq,base+CINE_FSTOP,us,0));store64(p+88,shutter);
    if !stu_valid_pose(0,p) {return 0;}
    bytes_copy(stu_pose(s,0),p,128);return 1;
}
