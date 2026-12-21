// Sample the CPU timeline directly. The Blender/OpenUSD check compares
// the exported camera, model and screen projection with this reference.
import "../../examples/orbit/flight.flex";
import "../../libs/assets/shot.flex";
import "../../scripts/lib/build.flex";

fn shot_limits() {
    h_assert(!asset_shot_create(0,24,128,64,165000) && !asset_shot_create(65536,24,128,64,165000) &&
        !asset_shot_create(1,0,128,64,0) && !asset_shot_create(1,24,0,64,0) &&
        !asset_shot_create(1,24,128,64,360001),"shot limits");
    h_assert(asset_shot_reference("/tmp/A.usda","/tmp/B.usda") &&
        !asset_shot_reference("A.usda","A.usda") && !asset_shot_reference("/tmp/A.usda","B.usda") &&
        !asset_shot_reference("/tmp/A.usda","/tmp/../B.usda") &&
        !asset_shot_reference("A.usda","@B.usda") && !asset_shot_reference("A.usda","B\n.usda"),
        "relative reference safety");
    let shot=asset_shot_create(1,24,128,64,165000);
    let w=scene_new(1,1,2);
    let lamp=scene_bulb(w,0,0,0,1,100,10);let sun=scene_sun(w,0,1,0,1,100,0);
    h_assert(shot && !asset_shot_sun(shot,lamp) && asset_shot_sun(shot,sun),"distant source");
    let m=h_zero(h_take(128),128);let i=0;
    while i<4 {store64(m+40*i,65536);i=i+1;}
    let cam=cine_camera();
    h_assert(!asset_shot_frame(shot,m,cam,-1,0) && asset_shot_frame(shot,m,cam,0,0) &&
        !asset_shot_frame(shot,m,cam,0,0),"sample capacity");
    asset_shot_drop(shot);cine_camera_free(cam);scene_drop(w);return 1;
}
// Fly the controls again, independently of the recording decoder. The
// comparison reel changes the lens one picture after gates 1, 3 and 5.
fn shot_trial(path) {
    let s=pilot_create();let obj=h_zero(h_take(256),256);let data=h_take(216*256);
    let i=0;
    while i<216 {
        let rig=0;if i>=26 && i<74 {rig=2;}else if i>=74 && i<132 {rig=1;}
        let k=0;
        while k<5 && !pilot_state(s) {pilot_auto(s);k=k+1;}
        let p=data+i*256;let cam=p+96;
        h_assert(pilot_pose(obj,s),"ship transform");sc_words(p,obj+40,96);
        pilot_view(cam,s,rig,load64(s+48)*1000/120);
        h_assert(cine_project(p+216,cam,load64(p),load64(p+8),load64(p+16)),"flight projection");
        store64(p+240,pilot_fstop(rig));store64(p+248,rig);i=i+1;
    }
    h_assert(pilot_state(s)==1,"flight complete");pilot_close(s);
    h_save_bytes(path,data,216*256,420);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);shot_limits();
    let q=orb_edit();let data=h_take(528*256);let i=0;
    while i<528 {
        let t=cine_frame_us(i,24,1);let cut=cine_find_cut_us(q,t);let base=cine_shot(cut);
        let source=cine_source_us(q,cut,t);let p=data+i*256;let cam=p+96;
        h_assert(cine_pose_us(p,q,ORB_ACTOR,source) && cine_camera_sample(cam,q,t,0,0,1),"rig sample");
        h_assert(cine_project(p+216,cam,load64(p),load64(p+8),load64(p+16)),"actor in front of camera");
        store64(p+240,cine__read(q,base+CINE_FSTOP,source,0));store64(p+248,base);i=i+1;
    }
    let path=b_option(argc,argv,"--reference",0);
    if path {h_save_bytes(path,data,528*256,420);}
    let trial=b_option(argc,argv,"--trial",0);if trial {shot_trial(trial);}
    let edit=b_option(argc,argv,"--reverse",0);
    if edit {
        h_assert(cine_cut(q,0,12000,0,12000,0,-1) && cine_save(q,edit),"reverse edit");
    }
    cine_sequence_free(q);h_print(1,"Shot limits and 528 native camera samples passed.\n");return 0;
}
