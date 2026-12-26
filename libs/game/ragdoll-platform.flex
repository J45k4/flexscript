import "ragdoll.flex";

// SetaScript speaks only in checked slot and joint indices. A host may
// lend its own world, or the script may create one for this module.
global game_rag__world=0;
global game_rag__owned=0;
global game_rag__boxes=0;
fn game_ragdoll_bind(w) {
    if !w {return 0;}
    game_rag__world=w;game_rag__owned=0;game_rag__boxes=0;return 1;
}
fn ragdoll_world(count,boxes) {return ragdoll_world_props(count,boxes,0);}
fn ragdoll_world_props(count,boxes,props) {
    if game_rag__world || count<1 || count>4096 || boxes<1 || boxes>65536 || props<0 || props>1024 {return 0;}
    game_rag__world=game_ragdolls_with_props(count,game_solids(boxes),props);
    if !game_rag__world {return 0;}
    if props {game_rag__boxes=alloc(8+props*72);store64(game_rag__boxes,0);}
    game_rag__owned=1;return 1;
}
fn ragdoll_limits(gravity,ceiling) {
    return game_rag__owned && game_ragdoll_limits(game_rag__world,gravity,ceiling);
}
fn game_rag__coord(n) {return n>= -1000000000 && n<=1000000000;}
fn ragdoll_box(x,y,z,u,v,w) {
    if !game_rag__owned || !game_rag__coord(x) || !game_rag__coord(y) || !game_rag__coord(z) ||
        !game_rag__coord(u) || !game_rag__coord(v) || !game_rag__coord(w) {return 0;}
    return game_solid(load64(game_rag__world+8),x,y,z,u,v,w);
}
fn ragdoll_clear_boxes() {
    if !game_rag__owned {return 0;}
    store64(load64(game_rag__world+8),0);return 1;
}
fn game_rag__slot(id) {return game_ragdoll(game_rag__world,id);}
fn ragdoll_spawn(id,x,y,z,yaw,size) {
    if !game_rag__owned || !game_rag__coord(x) || !game_rag__coord(y) || !game_rag__coord(z) {return 0;}
    return game_ragdoll_spawn(game_rag__slot(id),x,y,z,yaw,size);
}
fn ragdoll_live(id) {return game_ragdoll_character(game_rag__slot(id))!=0;}
fn ragdoll_release(id) {return game_ragdoll_release(game_rag__slot(id));}
fn ragdoll_limbs(id,shoulder,upper,forearm,hip,thigh,shank) {
    return game_ragdoll_limbs(game_rag__slot(id),shoulder,upper,forearm,hip,thigh,shank);
}
fn ragdoll_rest_joint(id,joint,x,y,z) {
    let r=game_rag__slot(id);
    if !game_ragdoll_character(r) || x< -4000 || x>4000 || y< -4000 || y>4000 || z< -4000 || z>4000 {return 0;}
    let v=game_ragdoll_joint(game_ragdoll_rest(r),joint);
    if !v {return 0;}
    game_vector(v,x,y,z);return 1;
}
fn ragdoll_pose(id) {return game_ragdoll_pose(game_rag__slot(id));}
fn ragdoll_face(id,yaw) {return game_ragdoll_face(game_rag__slot(id),yaw);}
fn ragdoll_launch(id,vx,vy,vz) {return game_ragdoll_launch(game_rag__slot(id),vx,vy,vz);}
fn ragdoll_launch_spin(id,vx,vy,vz,spin) {return game_ragdoll_launch_spin(game_rag__slot(id),vx,vy,vz,spin);}
// Standalone scripts supply their own box state once per step. Only
// completed results are readable, and a host binding exposes no addresses.
fn ragdoll_prop(x,y,z,radius,height,kg,vx,vy,vz) {
    if !game_rag__boxes || !game_rag__coord(x) || !game_rag__coord(y) || !game_rag__coord(z) ||
       radius<1 || radius>10000 || height<1 || height>20000 || kg<1 || kg>1000000 ||
       game_abs(vx)>10000 || game_abs(vy)>10000 || game_abs(vz)>10000 {return -1;}
    let list=load64(game_rag__world+408);let id=load64(list);
    if id>=load64(list+8) {return -1;}
    let q=game_place(game_rag__boxes+8+id*72,x,y,z);
    store64(q+24,radius);store64(q+32,height);store64(q+40,vy);
    store64(q+56,vx);store64(q+64,vz);
    if !game_ragdoll_prop(game_rag__world,q,q+56,q+64,kg) {return -1;}
    store64(game_rag__boxes,0);return id;
}
fn ragdoll_step_visual(id) {return game_ragdoll_step_visual(game_rag__world,id);}
fn ragdoll_step(id,recover) {
    let count=0;if game_rag__boxes {count=load64(load64(game_rag__world+408));}
    if !game_ragdoll_step(game_rag__world,id,recover) {return 0;}
    if game_rag__boxes {store64(game_rag__boxes,count);}
    return 1;
}
fn game_rag__prop_speed(id,offset) {
    if !game_rag__boxes || id<0 || id>=load64(game_rag__boxes) {return 0;}
    return load64(game_rag__boxes+8+id*72+offset);
}
fn ragdoll_prop_vx(id) {return game_rag__prop_speed(id,56);}
fn ragdoll_prop_vy(id) {return game_rag__prop_speed(id,40);}
fn ragdoll_prop_vz(id) {return game_rag__prop_speed(id,64);}
fn ragdoll_grounded(id) {
    let p=game_ragdoll_character(game_rag__slot(id));return p && game_grounded(p);
}
fn ragdoll_vy(id) {
    let p=game_ragdoll_character(game_rag__slot(id));if !p {return 0;}return load64(p+40);
}
fn ragdoll_yaw(id) {
    if !ragdoll_live(id) {return 0;}
    return game_ragdoll_yaw(game_rag__slot(id));
}
fn game_rag__read(id,joint,axis) {
    let r=game_rag__slot(id);let v=game_ragdoll_joint(r,joint);
    if !v || !game_ragdoll_character(r) {return 0;}
    return load64(v+axis);
}
fn ragdoll_x(id,joint) {return game_rag__read(id,joint,0);}
fn ragdoll_y(id,joint) {return game_rag__read(id,joint,8);}
fn ragdoll_z(id,joint) {return game_rag__read(id,joint,16);}
