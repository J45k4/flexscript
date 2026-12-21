// glTF morph targets and linear-blend skinning. Deltas apply in object space
// before skinning. The joint palette already produces world-space points, so
// the skinned mesh node's transform must not be applied a second time.
import "accessor.flex";
import "matrix.flex";

fn ag_target(g,t,key,count) {
    let a=ag_ref(g,56,aj_int(t,key,-1),80);
    if !a || load64(a+16)!=count || !ag_vertex_ok(a,0,load64(g+136)) {return 0;}
    return a;
}
fn ag_morphs(g,prim,obj) {
    let targets=aj_get(obj,"targets");if !targets {return 1;}
    let n=aj_count(targets);if n<1 || n>128 {return 0;}
    let pairs=ax_take(load64(g),16*n);if !pairs {return 0;}
    let count=load64(load64(prim)+16);let i=0;
    while i<n {
        let t=aj_at(targets,i);if aj_kind(t)!=1 {return 0;}
        let pos=0;let normal=0;
        if aj_get(t,"POSITION") {pos=ag_target(g,t,"POSITION",count);if !pos {return 0;}}
        if aj_get(t,"NORMAL") {normal=ag_target(g,t,"NORMAL",count);if !normal || !load64(prim+8) {return 0;}}
        if !pos && !normal && !aj_get(t,"TANGENT") {return 0;}
        store64(pairs+i*16,pos);store64(pairs+i*16+8,normal);i=i+1;
    }
    store64(prim+56,pairs);store64(prim+64,n);return 1;
}
fn ag_vec4(g,attrs,key,count,joints) {
    let a=ag_ref(g,56,aj_int(attrs,key,-1),80);
    if !a || load64(a+16)!=count || load64(a+40)!=4 || load64(a+72)%4 {return 0;}
    let view=load64(a+64);if view && load64(view+32)==34963 {return 0;}
    let type=load64(a+32);let norm=load64(a+48);
    if !joints && type==5126 {return a;}
    if (type!=5121 && type!=5123) || norm==joints {return 0;}return a;
}
fn ag_blends(g,prim,attrs) {
    let count=load64(load64(prim)+16);let pairs=0;let i=0;
    while i<4 {
        let j="JOINTS_0";let w="WEIGHTS_0";
        if i==1 {j="JOINTS_1";w="WEIGHTS_1";}
        if i==2 {j="JOINTS_2";w="WEIGHTS_2";}
        if i==3 {j="JOINTS_3";w="WEIGHTS_3";}
        if aj_get(attrs,j) || aj_get(attrs,w) {
            if !pairs {pairs=ax_take(load64(g),72);if !pairs {return 0;}store64(prim+72,pairs);}
            if load64(pairs)!=i {return 0;}
            let ids=ag_vec4(g,attrs,j,count,1);let weights=ag_vec4(g,attrs,w,count,0);
            if !ids || !weights {return 0;}
            store64(pairs+8+i*16,ids);store64(pairs+16+i*16,weights);store64(pairs,i+1);
        }
        i=i+1;
    }
    return !aj_get(attrs,"JOINTS_4") && !aj_get(attrs,"WEIGHTS_4");
}
// The node-local block holds matrix, translation, rotation, scale, morph
// weight pointer/count, skin descriptor, animated-channel mask, joint marker.
fn ag_state(g,node) {
    let local=load64(node+40);let obj=load64(node);let mesh=ag_ref(g,64,load64(node+16),32);
    let skin=aj_int(obj,"skin",-1);
    if skin!= -1 {
        let s=ag_ref(g,152,skin,40);if !mesh || !s {return 0;}store64(local+224,s);
    }
    if !mesh {return !aj_get(obj,"weights");}
    let first=aj_at(aj_get(load64(mesh),"primitives"),0);
    let count=aj_count(aj_get(first,"targets"));let weights=0;
    if count {
        if count>128 {return 0;}weights=ax_take(load64(g),8*count);if !weights {return 0;}
        store64(local+208,weights);store64(local+216,count);
    }
    if !count && (aj_get(load64(mesh),"weights") || aj_get(obj,"weights")) {return 0;}
    return aj_vec(load64(mesh),"weights",weights,count) && aj_vec(obj,"weights",weights,count);
}
fn ag_palette(g,skin) {
    if load64(skin+24) {return 1;}
    let obj=load64(skin);let list=aj_get(obj,"joints");let n=aj_count(list);
    if !n || n>65536 {return 0;}
    let bind=0;
    if aj_get(obj,"inverseBindMatrices") {
        bind=ag_ref(g,56,aj_int(obj,"inverseBindMatrices",-1),80);
        if !bind || load64(bind+32)!=5126 || load64(bind+40)!=7 || load64(bind+16)<n {return 0;}
    }
    if aj_get(obj,"skeleton") && !ag_ref(g,72,aj_int(obj,"skeleton",-1),320) {return 0;}
    let palette=ax_take(load64(g),n*128);if !palette {return 0;}
    ax_xyz(skin+8,list,n,palette);
    let tmp=load64(g+144);let i=0;
    while i<n {
        let joint=ag_ref(g,72,aj_index(aj_at(list,i)),320);
        if !joint || !load64(joint+32) || load64(load64(joint+40)+240)==skin {return 0;}
        store64(load64(joint+40)+240,skin);
        if bind {
            let k=0;while k<16 {store64(tmp+k*8,ag_fetch(bind,i,k));k=k+1;}
            if !ax_affine(tmp) || !ax_compose(palette+i*128,joint+48,tmp) {return 0;}
        }else {ax_copy(palette+i*128,joint+48,128);}
        i=i+1;
    }
    return 1;
}
fn ag_palettes(g) {
    let i=0;while i<load64(g+80) {
        let node=ag_ref(g,72,load64(load64(g+128)+i*8),320);let skin=load64(load64(node+40)+224);
        if skin && !ag_palette(g,skin) {return ag_fail(g,"Invalid skin, joints or inverse bind matrices");}
        i=i+1;
    }
    return 1;
}
fn ag_blend_matrix(m,skin,pairs,i) {
    if !pairs {return 0;}
    let k=0;while k<128 {store64(m+k,0);k=k+8;}
    let total=0;let set=0;let one=0x3ff0000000000000;
    while set<load64(pairs) {
        let ids=load64(pairs+8+set*16);let weights=load64(pairs+16+set*16);
        let lane=0;while lane<4 {
            let id=ag_uint(load64(ids+8)+i*load64(ids+24)+lane*load64(ids+56),load64(ids+56));
            let amount=ag_fetch(weights,i,lane);
            if id>=load64(skin+16) || !f64_is_finite(amount) || f64_lt(amount,0) || f64_gt(amount,one) {return 0;}
            if f64_magnitude(amount) {
                let matrix=load64(skin+24)+id*128;k=0;
                while k<128 {
                    store64(m+k,f64_add(load64(m+k),f64_mul(load64(matrix+k),amount)));k=k+8;
                }
                total=f64_add(total,amount);
            }
            lane=lane+1;
        }
        set=set+1;
    }
    if !total {return 0;}
    if total!=one {
        k=0;while k<128 {store64(m+k,f64_div(load64(m+k),total));k=k+8;}
    }
    return 1;
}
fn ag_component_at(prim,local,i,lane,offset) {
    let v=ag_fetch(load64(prim+offset),i,lane);let j=0;
    while j<load64(prim+64) {
        let delta=load64(load64(prim+56)+j*16+offset);let weight=load64(load64(local+208)+8*j);
        if delta && f64_magnitude(weight) {v=f64_add(v,f64_mul(weight,ag_fetch(delta,i,lane)));}
        j=j+1;
    }
    return v;
}
