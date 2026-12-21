// Device-free end-to-end playback. This program also runs under Wasm and
// the restricted VM, without filesystem or graphics services.
import "../../libs/cinema/cinema.flex";

fn main() {
    let q=65536;
    let edit=cine_sequence(18,3,2);
    if !edit {return 1;}
    // A rail tracks the moving root of a character. The last channel
    // retimes the first shot. The second runs backwards at normal speed.
    if !cine_rig_key(edit,0,0,-q,0,5*q,-q,0,0,0,35000,0,2*q) ||
       !cine_rig_key(edit,0,1000,q,0,5*q,q,0,0,0,50000,0,4*q) ||
       !cine_key(cine_channel(edit,CINE_DOLLY),0,q) ||
       !cine_focus_pull(edit,0,0,2*q,1000,6*q) {return 2;}
    if !cine_pose_key(edit,11,0,-q,0,0,0,0,0) ||
       !cine_pose_key(edit,11,1000,q,0,0,0,0,1570796) {return 3;}
    if !cine_key_curve(cine_channel(edit,17),0,0,CINE_HERMITE,0,0) ||
       !cine_key_curve(cine_channel(edit,17),1000,q,CINE_HERMITE,0,0) ||
       !cine_cut(edit,0,1000,0,0,1000,17) ||
       !cine_cut(edit,1000,2000,0,1000,0,-1) {return 4;}
    let n=cine_packed_bytes(edit);
    let buf=alloc(n);
    if cine_pack(buf,n,edit)!=n {return 5;}
    let seq=cine_unpack(buf,n);
    let cam=cine_camera();
    let bone=cine_skeleton(1);
    if !seq || !cam || cine_bind(bone,-1,11,0,0,0,0,0,0)!=0 {return 6;}
    let v=alloc(48);
    store64(v+24,q);
    let weights=alloc(16);
    store64(weights+8,q);
    let world=alloc(48);
    let screen=alloc(24);
    let shutter=cine_shutter_us(24,1,180000);
    // Seek non-sequentially and re-evaluate the rig and skin at exactly
    // the same source time for each shutter stratum, including cut edges.
    let i=0;
    while i<8 {
        let center=cine_frame_us((i*7%8)*6,24,1);
        let cut=cine_find_cut_us(seq,center);
        if !cut {return 7;}
        let j=0;
        while j<4 {
            let time=cine_source_us(seq,cut,cine_sample_us(center,shutter,j,4));
            if !cine_camera_sample(cam,seq,center,shutter,j,4) ||
               !cine_skeleton_us(bone,seq,time) || !cine_skin_vertex(world,bone,v,weights,1) {return 8;}
            if !cine_project(screen,cam,load64(world),load64(world+8),load64(world+16)) ||
               load64(screen)!=0 || load64(screen+8)!=0 || load64(screen+16)!=4*q {return 9;}
            j=j+1;
        }
        i=i+1;
    }
    if !cine_camera_sample(cam,seq,250000,0,0,1) || load64(cam)!= -45056 {return 10;}
    if !cine_camera_sample(cam,seq,1250000,0,0,1) || load64(cam)!=q/2 {return 11;}
    return 0;
}
