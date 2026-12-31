import "../../libs/engine/destruction.flex";

fn check_destructible_scene(backend){
    let e=fixture(192,144,24,backend);engine_effects(e,0,256,1000);
    let g=destruction_ground(64,-3200,-3200);let material=engine_material(e,0xae7951);
    let tile=engine_ground_tile(e,g,0,0,material);let neighbour=engine_ground_tile(e,g,1,0,material);
    let m=load64(en_node(e,tile)+40);let m2=load64(en_node(e,neighbour)+40);
    check_engine(tile && neighbour && m!=m2 && !engine_ground_tile(e,g,2,0,material),"independent dynamic tiles");
    let a=en_mesh(e,m);let b=en_mesh(e,m2);let bytes=load64(a+8);
    let immutable=engine_mesh(e,load64(a),6144);
    check_engine(immutable && immutable!=m && immutable!=m2 && engine_mesh(e,load64(b),6144)==immutable,
                 "immutable deduplication never aliases editable geometry");
    check_engine(!engine_update_mesh(e,immutable,load64(a),6144) && !engine_update_mesh(e,m,load64(a),3) &&
                 !engine_lod(e,m,engine_box(e,200,200,200),10),"reject topology and LOD changes");
    let data=engine_buffer(bytes);en_copy(data,load64(a),bytes);
    store8(data+3,127);store8(data+2,128);
    check_engine(!engine_update_mesh(e,m,data,6144) && en_equal(load64(a),load64(b),bytes),"reject nonfinite update atomically");
    engine_buffer_free(data,bytes);
    check_engine(engine_camera(e,0,5600,0,0,0,0,1600000,100,70000),"overhead crater view");
    frame(e);let initial=engine_focus_at(e,96,72);let original=load64(a);
    let size=192*144*4;let pixels=engine_buffer(size);en_copy(pixels,engine_rgba(e),size);
    let total=load64(e+112);
    check_engine(initial>5570 && initial<5630 && engine_pick(e,96,72)==tile,"flat centre");
    frame(e);
    check_engine(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_GEOMETRY_BYTES),"idle ground");
    check_engine(destruction_crater(g,0,0,1800,680,1) && engine_update_ground_tile(e,tile,g,0,0),"deform existing tile");
    frame(e);let post=engine_focus_at(e,96,72);
    check_engine(post>6250 && post<6390 && engine_pick(e,96,72)==tile && !en_equal(pixels,engine_rgba(e),size),
                 "crater pixels and depth follow physics");
    engine_buffer_free(pixels,size);
    if backend==ENGINE_GL {check_engine(engine_stat(e,ENGINE_GEOMETRY_BYTES)==bytes,"upload the changed tile only");}
    check_engine(en_equal(load64(b),load64(en_mesh(e,immutable)),bytes) && !en_equal(load64(a),load64(b),bytes),"neighbour intact");
    check_engine(engine_update_ground_tile(e,tile,g,0,0),"unchanged tile");frame(e);
    check_engine(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_GEOMETRY_BYTES),"identical data skips invalidation");
    let i=0;
    while i<12 {
        destruction_crater(g,90*i,800,920,180,i);
        check_engine(engine_update_ground_tile(e,tile,g,0,0),"repeat terrain edit");frame(e);
        i=i+1;
    }
    check_engine(load64(a)==original && load64(e+112)==total,"bounded editable storage");
    let world=destruction_world(2,32,g);let p=destruction_solid();
    check_engine(destruction_box(p,0,0,0,500,300,450) && destruction_spawn(world,p,0,2000,0,1500)==0,"spawn solid");
    let node=engine_add_fragment(e,world,0,material);check_engine(node && !engine_add_fragment(e,world,1,material),"valid fragment slot");
    frame(e);frame(e);
    check_engine(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_GEOMETRY_BYTES),"idle body");
    check_engine(destruction_push(world,0,80,40,130,600000,0,0) && destruction_step(world) &&
                 engine_update_fragment(e,node,world,0),"step live body");
    frame(e);let s=destruction_state(world,0);
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==1 && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
                 pos(e,node,game_x(s),game_y(s),game_z(s)),"only one body transform changes");
    // A vertical local X axis is an Euler pole. Compare the rendered
    // basis with the collision hull, including a rotation about that axis.
    let pose=alloc(56);game_vector(pose,0,1800,0);game_vector(pose+24,-500000,500000,500000);store64(pose+48,500000);
    check_engine(engine_fragment_pose(e,node,pose),"quarter turn");frame(e);
    let basis=engine_world_basis(e,node);let v=alloc(24);
    destruction_rotate(v,pose+24,0,1000000,0,1);
    check_engine(ds_distance(basis+24,v)<200,"singular orientation follows physics");
    engine_close(e);return 1;
}
