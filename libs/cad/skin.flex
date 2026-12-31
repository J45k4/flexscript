// Borrow a Cinema skeleton and its evaluated world * inverse(bind) matrices.
// The CAD association is by vertex ID. Hard parts can have one influence,
// soft tissue up to four. Points with no assignment stay fixed.
import "cage.flex";
import "../cinema/camera.flex";
import "../cinema/skeleton.flex";

fn cad_skin_weights(c) {
    if !cfm_valid(c) {return 0;}
    return cg_v(c,cg_zero_words(cad_cage_vertices(c)),0);
}
fn cad_skin_influences(weights,i) {
    if !weights || i<0 || i>=cad_cage_vertices(load64(weights)) {return 0;}
    return load64(load64(weights+8)+8*i);
}
// Setting an existing bone replaces the weight; zero removes the influence.
// Cinema normalises by the actual sum, so per-mille input is lossless here.
fn cad_skin_weight(weights,i,bone,amount) {
    if cg_error {return 0;}
    if !weights || i<0 || i>=cad_cage_vertices(load64(weights)) || bone<0 || bone>=1024 || amount<0 || amount>1000 {
        return cg_fail("Invalid skin vertex, bone or weight (expected 0..1000)");
    }
    let entry=cad_skin_influences(weights,i);
    if !entry {
        if !amount {return 1;}
        entry=cg_zero_words(9);store64(load64(weights+8)+8*i,entry);
    }
    let n=load64(entry);let j=0;
    while j<n && load64(entry+8+16*j)!=bone {j=j+1;}
    let p=entry+8+16*j;
    if !amount {
        if j<n {bytes_copy(p,entry+8+16*(n-1),16);store64(entry,n-1);}
        return 1;
    }
    if j==n {
        if n==4 {return cg_fail("A vertex supports at most four bone influences");}
        store64(entry,n+1);
    }
    store64(p,bone);store64(p+8,amount);
    return 1;
}
fn cad_skin(c,weights,skeleton) {
    if !cfm_valid(c) || !weights || !skeleton || !cfm_matches(c,load64(weights)) {
        return cg_fail("Skin weights need their original topology and a skeleton");
    }
    let n=cad_cage_vertices(c);let points=cg_reserve(n);
    let src=cg_zero_words(6);let dest=m_take(48);let i=0;
    while i<n && !cg_error {
        let p=cad_cage_point(c,i);let row=cad_skin_influences(weights,i);
        if row && load64(row) {
            let k=0;
            while k<24 {
                store64(src+k,loop_round(load64(p+k)*CINE_Q,1000000000));k=k+8;
            }
            if !cine_skin_vertex(dest,skeleton,src,row+8,load64(row)) {return cg_fail("Skin references a missing or invalid bone");}
            // Apply just the delta. Quantising a neutral pose to Q16 must
            // never move a vertex or weld two adjacent CAD points.
            let q=m_take(24);k=0;
            while k<24 {
                let move=load64(dest+k)-load64(src+k);
                if move< -655360 || move>655360 {return cg_fail("Skin displacement exceeds the CAD workspace");}
                store64(q+k,load64(p+k)+loop_round(move*1000000000,CINE_Q));k=k+8;
            }
            if !cfm_point_ok(q) {return cg_fail("Skinned vertex outside +/-5000 mm");}
            p=q;
        }
        cg_push(points,p);i=i+1;
    }
    return cfm_result(c,points);
}
