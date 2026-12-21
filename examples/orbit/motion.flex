import "world.flex";
import "../../libs/assets/shot.flex";

fn orbit_export_matrix(matrix,pose,scale) {
    let k=0;
    while k<3 {
        let col=matrix+32*k;let l=0;
        while l<3 {
            store64(col+8*l,ax_round(load64(pose+24+k*24+l*8)*scale,65536));l=l+1;
        }
        store64(col+24,0);k=k+1;
    }
    sc_words(matrix+96,pose,24);store64(matrix+120,65536);return matrix;
}
// Both the renderer and interchange use the cut's retimed source clock.
fn orbit_export_pose(q,t,pose,matrix,s,cam) {
    let cut=cine_find_cut_us(q,t);if !cut {return 0;}
    let us=cine_source_us(q,cut,t);let base=cine_shot(cut);
    if !cine_pose_us(pose,q,ORB_ACTOR,us) {return 0;}
    orbit_export_matrix(matrix,pose,mm(ORB_COURIER_MM));
    return !s || (cine_rig_us(cam,q,base,us) &&
        asset_shot_frame(s,matrix,cam,cine__read(q,base+CINE_FSTOP,us,0),cut));
}
