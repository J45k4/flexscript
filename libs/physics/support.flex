// Read-only load-bearing reachability across caller-defined compound groups.
import "physics.flex";

fn ph_support_workspace_bytes(groups) {
    h_assert(groups>=1 && groups<=1024,"support group count out of range");
    return groups*groups+groups*8;
}

// Membership is one signed word per body. Use -1 to exclude a body.
// Anchors and supported each have one byte per group. Workspace is word-aligned.
// Supply a unit binary32 up vector and a binary64 normal threshold.
fn ph_support_reachable(world,membership,groups,up,threshold,anchors,supported,workspace) {
    let queue=workspace;
    let edges=queue+groups*8;
    ph_support_workspace_bytes(groups);
    h_assert(f64_is_finite(threshold) && !f64_lt(threshold,0)
        && !f64_lt(f64_from_i64(1),threshold),"support alignment out of range");
    h_zero(edges,groups*groups);
    let i=0;
    while i<load64(world+8) {
        let group=load64(membership+i*8);
        h_assert(group>= -1 && group<groups,"support membership out of range");
        i=i+1;
    }
    i=0;
    while i<load64(world+24) {
        let contact=ph_contact(world,i);
        if !ph_lt(load64(contact+64),0) && ph_lt(0,load64(contact+72)) {
            let a=load64(membership+load64(contact)*8);
            let b=load64(membership+load64(contact+8)*8);
            let facing=ph_vdot(contact+40,up);
            if a>=0 && b>=0 && a!=b {
                if f64_gt(gpu_f32_unpack(facing),threshold) { store8(edges+a*groups+b,1); }
                if f64_gt(gpu_f32_unpack(ph_neg(facing)),threshold) { store8(edges+b*groups+a,1); }
            }
        }
        i=i+1;
    }
    let head=0;
    let tail=0;
    i=0;
    while i<groups {
        let anchored=load8(anchors+i)!=0;
        store8(supported+i,anchored);
        if anchored { store64(queue+tail*8,i); tail=tail+1; }
        i=i+1;
    }
    while head<tail {
        let row=edges+load64(queue+head*8)*groups;
        head=head+1;
        i=0;
        while i<groups {
            if load8(row+i) && !load8(supported+i) {
                store8(supported+i,1);
                store64(queue+tail*8,i);
                tail=tail+1;
            }
            i=i+1;
        }
    }
    return tail;
}
