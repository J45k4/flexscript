// Device-free. Exercise both an owned character and a borrowed host record.
import "../../libs/game/ragdoll.flex";

fn equal_words(a,b,bytes) {
    let i=0;
    while i<bytes {
        if load64(a+i)!=load64(b+i) {return 0;}
        i=i+8;
    }
    return 1;
}
// Two far-apart regions in one world should give the same local pose,
// including collisions. A binary32 absolute position would lose millimetres.
fn same_local_fall(visual) {
    let d=900000000;let solids=game_solids(2);
    game_solid(solids,-20000,-10,-20000,20000,0,20000);
    game_solid(solids,d-20000,-10,-d-20000,d+20000,0,-d+20000);
    let w=game_ragdolls(2,solids);
    let a=game_ragdoll(w,0);let b=game_ragdoll(w,1);
    game_ragdoll_spawn(a,0,0,0,31000,1000);game_ragdoll_spawn(b,d,0,-d,31000,1000);
    game_ragdoll_launch(a,-73,142,171);game_ragdoll_launch(b,-73,142,171);
    let i=0;
    while i<28 {
        if visual {
            if !game_ragdoll_step_visual(w,0) || !game_ragdoll_step_visual(w,1) {return 0;}
        }else if !game_ragdoll_step(w,0,0) || !game_ragdoll_step(w,1,0) {return 0;}
        let j=0;
        while j<264 {
            if game_x(a+j)+d!=game_x(b+j) || game_y(a+j)!=game_y(b+j) || game_z(a+j)-d!=game_z(b+j) {return 0;}
            j=j+24;
        }
        i=i+1;
    }
    return game_grounded(game_ragdoll_character(a));
}
fn visual_fall() {
    let s=game_solids(2);let w=game_ragdolls(1,s);let r=game_ragdoll(w,0);
    game_solid(s,-20000,-40,-20000,20000,0,20000);
    game_solid(s,1430,0,-5000,1440,5000,5000);
    if game_ragdoll_step_visual(w,1) || game_ragdoll_step_visual(w,0) {return 0;}
    game_ragdoll_spawn(r,0,0,0,0,1000);
    if game_ragdoll_step_visual(w,0) || !game_ragdoll_launch_spin(r,275,93,-65,900) {return 0;}
    let i=0;let hit=0;let sample=alloc(264);
    while i<50 {
        let x=game_x(r);
        if !game_ragdoll_step_visual(w,0) || game_ragdoll_age(r)!=i+1 {return 0;}
        if !game_ragdoll_sample(sample,r,0) || game_x(sample)!=x {return 0;}
        if game_x(r)==1110 {hit=1;}
        if game_x(r)>1110 || game_y(r)<0 {return 0;}
        let j=1;
        while j<11 {
            let v=game_ragdoll_joint(r,j);
            if game_y(v)<80 || game_x(v)>1430 {return 0;}
            j=j+1;
        }
        i=i+1;
    }
    let body=game_ragdoll_character(r);
    if !hit || !game_grounded(body) || game_y(game_ragdoll_chest(r))>310 {return 0;}
    // The same body should start falling when the floor is removed.
    store64(s,0);
    if !game_ragdoll_step_visual(w,0) || game_grounded(body) || game_y(body)!= -12 {return 0;}
    return game_ragdoll_release(r) && !game_ragdoll_step_visual(w,0);
}
fn main() {
    let s=game_solids(2);
    if game_ragdolls(0,s) || game_ragdolls(4097,s) || game_ragdolls(1,0) {return 1;}
    let w=game_ragdolls(2,s);let r=game_ragdoll(w,0);
    if !r || game_ragdoll(w,-1) || game_ragdoll(w,2) || game_ragdoll_character(r) {return 2;}
    if game_ragdoll_step(w,-1,0) || game_ragdoll_step(w,1,0) || game_ragdoll_launch(r,10,10,10) {return 3;}
    if game_ragdoll_spawn(r,0,0,0,0,0) || game_ragdoll_limits(w,0,3000) {return 4;}
    if !game_solid(s,-20000,-40,-20000,20000,0,20000) || !game_solid(s,800,0,-5000,810,5000,5000) {return 5;}
    let p=game_character(0,0,0,320,1800);let velocity=alloc(16);
    if !game_ragdoll_attach(r,p,velocity,velocity+8,0,1000) || game_ragdoll_character(r)!=p {return 6;}
    if game_ragdoll_step(w,0,0) || game_ragdoll_joint(r,-1) || game_ragdoll_joint(r,11) {return 7;}
    if !game_ragdoll_launch(r,300,144,-100) || !game_ragdoll_step(w,0,0) {return 8;}
    if game_x(p)!=300 || game_y(p)!=132 || game_z(p)!= -100 || game_x(r)!=300 || load64(velocity)!=295 {return 9;}
    let out=alloc(game_ragdoll_pose_bytes());
    if !game_ragdoll_sample(out,r,0) || !equal_words(out,game_ragdoll_previous(r),264) {return 10;}
    if !game_ragdoll_sample(out,r,500) || game_x(out)!=150 || game_ragdoll_sample(out,r,1001) {return 11;}
    if !game_ragdoll_sample(out,r,1000) || !equal_words(out,r,264) {return 12;}
    if game_ragdoll_step(w,0,-1) || game_ragdoll_step(w,0,1001) || game_ragdoll_age(r)!=1 {return 13;}
    if !game_ragdoll_step(w,0,0) || game_x(p)!=480 || load64(velocity)>=0 {return 14;}
    if game_x(game_ragdoll_joint(r,2))>800 {return 15;}

    // Interleave two equal falls in different worlds with an unrelated
    // wall rebound. Their pointer-free state must stay bit-identical.
    let other=game_solids(1);game_solid(other,-20000,-40,-20000,20000,0,20000);
    let b=game_ragdolls(1,other);let a1=game_ragdoll(w,1);let b0=game_ragdoll(b,0);
    game_ragdoll_spawn(a1,-6000,0,0,30000,1100);game_ragdoll_spawn(b0,-6000,0,0,30000,1100);
    game_ragdoll_launch(a1,0,168,-190);game_ragdoll_launch(b0,0,168,-190);
    let i=0;
    while i<36 {
        if !game_ragdoll_step(w,1,0) || !game_ragdoll_step(w,0,0) || !game_ragdoll_step(b,0,0) {return 16;}
        if !equal_words(a1,b0,game_ragdoll_state_bytes()) {return 17;}
        if i==12 && game_z(game_ragdoll_joint(a1,2))>=game_z(a1)-500 {return 18;}
        i=i+1;
    }
    if !game_grounded(p) || !game_grounded(game_ragdoll_character(a1)) {return 19;}
    let box=alloc(48);
    if !game_ragdoll_bounds(box,a1) || game_y(box+24)>1000 || game_y(box)>100 {return 20;}
    i=1;
    while i<11 {
        if game_y(game_ragdoll_joint(a1,i))<80 {return 21;}
        i=i+1;
    }
    // A changed floor affects only its own world, without rebinding.
    store64(other,0);
    game_ragdoll_step(w,1,0);game_ragdoll_step(b,0,0);
    if game_y(game_ragdoll_character(b0))!= -12 || game_y(game_ragdoll_character(a1)) {return 22;}
    game_ragdoll_sample(out,r,1000);
    if !game_ragdoll_launch(r,-13,120,0) || game_ragdoll_age(r) || !equal_words(out,r,264) ||
       !equal_words(r,game_ragdoll_previous(r),264) || game_grounded(p) {return 23;}
    if !game_ragdoll_release(r) || game_ragdoll_release(r) || game_ragdoll_step(w,0,0) {return 24;}
    if !game_ragdoll_spawn(r,8,7,6,0,1000) || game_ragdoll_character(r)==p || game_y(r)!=907 {return 25;}
    if game_ragdoll_limbs(r,0,1,1,1,1,1) || !game_ragdoll_limbs(r,215,305,578,145,310,540) {return 26;}
    if !game_ragdoll_limits(w,8,70) || !game_ragdoll_launch(r,0,400,0) || !game_ragdoll_step(w,0,0) {return 27;}
    if game_y(game_ragdoll_character(r))!=70 || load64(game_ragdoll_character(r)+40) {return 28;}
    if !same_local_fall(0) {return 29;}
    if !same_local_fall(1) {return 30;}
    if !visual_fall() {return 31;}
    return 0;
}
