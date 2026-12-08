// Overlap testing along caller-sampled poses using the existing narrow phase.
import "physics.flex";

fn ph_pose_query_workspace_bytes() { return 16640; }

// shape is a cached template. Each pose has a centre and three orientation
// columns (12 binary32 words). selected is a byte per world shape or zero.
// A hit returns 1, an inconclusive narrow phase returns -1, a clear path 0.
// On a hit or failure, result receives the sample and shape indices.
fn ph_pose_overlaps(world,shape,poses,count,selected,workspace,result) {
    let probe=workspace;
    let scratch=workspace+256;
    h_copy(probe,shape,256);
    let kind=load64(probe+8);
    h_assert(kind>=1 && kind<=3 && count>=0,"invalid overlap probe");
    let sample=0;
    while sample<count {
        h_copy(probe+96,poses+sample*96,96);
        let index=0;
        while index<load64(world+16) {
            let obstacle=ph_shape(world,index);
            if obstacle!=shape && (!selected || load8(selected+index)) {
                let contact=0;
                if kind==1 && load64(obstacle+8)==1 { contact=ph_sat(probe,obstacle,scratch); }
                else { contact=ph_convex(probe,obstacle,scratch); }
                if contact {
                    store64(result,sample);
                    store64(result+8,index);
                    if contact<0 { return -1; }
                    return 1;
                }
            }
            index=index+1;
        }
        sample=sample+1;
    }
    store64(result,-1);
    store64(result+8,-1);
    return 0;
}
