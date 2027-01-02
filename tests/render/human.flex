// Native SDK checks. Use the same public profile and pose operations as the
// viewer. No display, asset downloads, compiler hooks or GPU are required.
import "../../libs/engine.flex";
import "../../libs/human.flex";
import "../../libs/human/ragdoll.flex";
import "../../scripts/lib/host.flex";

global human_checks=0;
fn verify_human(ok,description) {
    h_assert(ok,description);human_checks=human_checks+1;return 1;
}
fn profile_checks(reference) {
    let a=human_generate(314159);let b=human_generate(314159);let c=human_generate(314160);
    let bytes=human_profile_bytes();let p=engine_buffer(bytes);let q=engine_buffer(bytes);
    verify_human(a && b && c && bytes==352 && human_pack(a,p,bytes)==bytes &&
        load64(p)==0x0003004e414d5548 &&
        human_pack(b,q,bytes)==bytes && en_equal(p,q,bytes),"seed is independent of other characters");
    if reference {h_save_bytes(reference,p,bytes,420);}
    verify_human(human_pack(c,q,bytes)==bytes && !en_equal(p,q,bytes) && human_unpack(c,p,bytes) &&
        human_pack(c,q,bytes)==bytes && en_equal(p,q,bytes),"portable profile round trip");
    verify_human(!human_vary_build(0,8,50) && !human_vary_build(b,8,-1) && !human_vary_build(b,8,1001) &&
        human_vary_build(b,8,0) && human_pack(b,q,bytes) && en_equal(p,q,bytes),"variation validates amount before edits");
    verify_human(human_vary_build(b,42,125) && human_vary_build(c,42,125) &&
        human_pack(b,q,bytes) && en_equal(p+72,q+72,bytes-72) && !en_equal(p+8,q+8,64) &&
        en_equal(b+128,c+128,bytes-8),"reproducible build edits preserve identity and wardrobe");
    let field=HUMAN_HEIGHT;
    while field<=HUMAN_CHEST {
        verify_human(game_abs(human_get(a,field)-human_get(b,field))<=(human_max(field)-human_min(field))/8,
            "body measurement stays in the requested neighbourhood");
        field=field+1;
    }
    verify_human(!human_pack(a,q,bytes-1) && !human_unpack(b,q,bytes-1) && !human_unpack(b,q,bytes+1) &&
        !human_height(a,0) && !human_wear(a,17) && !human_wear(a,35) && !human_hair(a,8) &&
        !human_set(a,-1,0) && !human_set(a,HUMAN_FIELDS,0) && human_get(a,-1)== -1,"reject invalid profile input");
    store64(p+8,1510);store64(p+bytes-8,0x1000000);
    verify_human(!human_unpack(c,p,bytes) && human_pack(c,p,bytes) && en_equal(p,q,bytes),
        "rejected last field cannot partly apply an edit");
    store8(p,0);verify_human(!human_unpack(c,p,bytes),"reject unknown tag");
    let legacy=human_create();
    verify_human(legacy && human_height(legacy,1880) && human_pack(legacy,p,bytes) &&
        human_set(c,HUMAN_HAT,HUMAN_CAP) && human_set(c,HUMAN_AGE,793) && human_clear_accessories(c) &&
        !human_get(c,HUMAN_HAT) && human_get(c,HUMAN_AGE)==793,"wardrobe changes preserve age");
    store64(p,0x0001004e414d5548);
    verify_human(!human_unpack(c,p,bytes) && !human_unpack(c,p,215) && human_unpack(c,p,216) &&
        human_pack(c,q,bytes) && human_pack(legacy,p,bytes) && en_equal(p,q,bytes),
        "migrate original profiles with default appearance fields");
    verify_human(human_seed(legacy,731) && human_pack(legacy,p,bytes) && human_copy(c,a),"prepare version 2 cast");
    store64(p,0x0002004e414d5548);
    verify_human(!human_unpack(c,p,bytes) && !human_unpack(c,p,311) && human_unpack(c,p,312) &&
        human_pack(c,q,bytes) && en_equal(q+8,p+8,304),"version 2 preserves every appearance field");
    let newer=HUMAN_FACE_WIDTH;
    while newer<HUMAN_FIELDS {
        verify_human(human_get(c,newer)==500,"an old file must reset the previous occupant's face controls");
        newer=newer+1;
    }
    store64(p+304,0x1000000);
    verify_human(!human_unpack(c,p,312) && human_pack(c,p,bytes) && en_equal(p,q,bytes),
        "malformed version 2 file is rejected atomically");
    human_free(legacy);
    let i=0;
    while i<HUMAN_FIELDS {
        let lo=human_min(i);let hi=human_max(i);
        verify_human(!human_set(a,i,lo-1) && !human_set(a,i,hi+1) && human_set(a,i,lo) &&
            human_get(a,i)==lo && human_set(a,i,hi) && human_get(a,i)==hi,"inclusive field bounds");
        i=i+1;
    }
    engine_buffer_free(p,bytes);engine_buffer_free(q,bytes);
    human_free(a);human_free(b);human_free(c);
}
fn human_scene_test() {
    let e=engine_create(120,156,288,ENGINE_SOFTWARE);
    verify_human(e && engine_effects(e,0,64,1000) && engine_camera(e,0,1040,-4080,0,903,0,3520000,5,12000),"scene setup");
    let p=human_create();let root=human_attach(p,e);let twin=human_clone(p);
    verify_human(twin && !human_root(twin) && !human_clone(0) && !human_copy(p,0) &&
        human_controller(twin)!=human_controller(p),"clone the design with independent rig and controller");
    let count=engine_count(e);let meshes=load64(e+112);let materials=load64(e+120);
    verify_human(root && count<=113 && human_attach(twin,e) && !human_attach(p,e) &&
        engine_count(e)==2*count && load64(e+112)==meshes && load64(e+120)==materials,"two rigs share rest meshes and finishes");
    verify_human(human_bone(p,HUMAN_JOINTS)==0 && !human_bone(p,-1) &&
        engine_parent(e,human_bone(p,HUMAN_LEFT_HAND))==human_bone(p,HUMAN_LEFT_ELBOW),"stable world attachments");
    let left=human_bone(p,HUMAN_LEFT_HAND);
    let prop=engine_add(e,left,engine_box(e,30,40,30),engine_material(e,0x8c2101));
    verify_human(prop && human_place(twin,12000,0,0,0) && engine_render(e) &&
        engine_pick(e,60,78),"visible 3D surfaces and child attachment");
    let hash=render__crc32(engine_rgba(e),120*156*4);
    let revision=load64(e+144);let rest=load64(hu_slot(twin,15)+8);let top=human_get(twin,HUMAN_TOP_COLOUR);
    meshes=load64(e+112);materials=load64(e+120);
    verify_human(human_sync(p) && human_sample(p,0) && engine_render(e) && !engine_stat(e,ENGINE_DRAW_CALLS) &&
        !engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_UPLOAD_BYTES) && load64(e+144)==revision,"idle frame is retained");
    verify_human(human_set(p,HUMAN_TOP_COLOUR,0x1b2b70) && human_sync(p) && engine_render(e) &&
        render__crc32(engine_rgba(e),120*156*4)!=hash && load64(e+112)==meshes && load64(e+120)==materials &&
        !engine_stat(e,ENGINE_GEOMETRY_BYTES) && !engine_stat(e,ENGINE_TRANSFORMS) &&
        human_get(twin,HUMAN_TOP_COLOUR)==top,"a tint edit changes the image with no geometry upload");
    let hand=game_y(engine_world_position(e,left));let ctrl=human_controller(p);
    store64(ctrl+40,72);
    verify_human(human_height(p,2050) && human_muscle(p,800) && human_body_fat(p,730) &&
        human_sync(p) && en_world(e) && human_bone(p,HUMAN_LEFT_HAND)==left &&
        engine_parent(e,prop)==left && game_y(engine_world_position(e,left))>hand+70 &&
        load64(ctrl+40)==72 && load64(ctrl+32)==2050 && load64(ctrl+24)==human_radius(p),
        "refit held prop and controller without dropping vertical speed");
    let private=load64(hu_slot(p,15)+8);meshes=load64(e+112);
    verify_human(private!=rest && load64(hu_slot(twin,15)+8)==rest && human_height(p,1630) && human_sync(p) &&
        load64(hu_slot(p,15)+8)==private && load64(e+112)==meshes,"independent edits reuse the private buffer");
    let sibling=human_root(twin);
    verify_human(human_play(twin,HUMAN_WALK) && human_sample(twin,275) && human_copy(twin,p) && human_sync(twin) &&
        human_root(twin)==sibling && human_get(twin,HUMAN_HEIGHT)==1630 && game_x(human_controller(twin))==12000 &&
        load64(twin+16)==HUMAN_WALK && load64(twin+24)==275,"copy design without replacing the recipient's pose or placement");
    let i=0;
    while i<3 {
        verify_human(human_wear(p,HUMAN_TEE+i) && human_wear(p,HUMAN_JEANS+i) && human_wear(p,HUMAN_BOOTS-i%2) &&
            human_sync(p) && human_root(p)==root && en_world(e),"switch outfits without replacing the rig");
        i=i+1;
    }
    let f=engine_fps_create(e);let mount=human_bone(p,HUMAN_EYE_MOUNT);
    game_place(ctrl,105,73,292);
    verify_human(human_drive(p,ctrl,90000) && engine_fps_attach(f,mount,0) && en_world(e) && en_follow(e) &&
        game_abs(game_y(engine_fps_eye(f))-73-human_eye_height(p))<=2 &&
        game_x(engine_fps_forward(f))>999000,"shared FPS camera at the fitted eyes turns with the player");
    verify_human(human_look(p,0,18000) && human_sync(p) && en_world(e) && en_follow(e) &&
        game_y(engine_fps_forward(f))>280000 && !human_look(p,110000,0),"additive head pose drives the camera");
    verify_human(human_detach(p) && !engine_alive(e,prop) && !engine_alive(e,root) &&
        !human_root(p) && !human_sync(p) && !engine_subject(e) && engine_count(e)==count,"retire hierarchy and camera link");
    verify_human(human_attach(p,e) && human_root(p)!=root && human_get(p,HUMAN_HEIGHT)==1630,"reattach retained profile");
    human_free(p);human_free(twin);
    verify_human(!engine_count(e),"release all instances");
    engine_close(e);
    e=engine_create(32,32,8,ENGINE_SOFTWARE);p=human_create();
    verify_human(!human_attach(p,e) && !engine_count(e) && !human_root(p),"rollback incomplete attachment");
    verify_human(!human_attach_rig(p,e) && !engine_count(e) && !human_root(p),"rollback an incomplete skin rig");
    human_free(p);engine_close(e);
}

fn human_custom_skin_test() {
    let e=engine_create(64,64,256,ENGINE_SOFTWARE);let p=human_create();let buffer=engine_buffer(HUMAN_FRAME_BYTES);
    let small=engine_create(64,64,8,ENGINE_SOFTWARE);
    verify_human(small && !human_attach_rig(p,small) && !engine_count(small) && !human_root(p),
        "a partial custom rig rolls back cleanly");
    engine_close(small);
    verify_human(!human_joint_local(p,HUMAN_HEAD,buffer) && human_attach_rig(p,e) &&
        engine_count(e)==HUMAN_JOINTS && !load64(e+112) && !human_attach(p,e),"bare rig allocates no meshes");
    verify_human(human_joint_parent(HUMAN_ROOT)== -1 && human_joint_parent(HUMAN_RIGHT_SHOULDER)==HUMAN_CHEST_JOINT &&
        human_joint_parent(HUMAN_LEFT_HIP)==HUMAN_PELVIS && !human_joint_local(p,-1,buffer) &&
        !human_joint_local(p,HUMAN_JOINTS,buffer) && !human_joint_local(p,HUMAN_HEAD,0),"joint hierarchy and frame bounds");
    let node=engine_add(e,human_bone(p,HUMAN_LEFT_HAND),engine_box(e,12,25,48),engine_material(e,0xbb6939));
    verify_human(node && human_joint_local(p,HUMAN_HEAD,buffer) && game_y(buffer)==hu_chin(p)-hu_shoulder_y(p) &&
        load64(buffer+96)==hu_head_scale(p) && en_world(e),"local frame includes head scale");
    let y=game_y(engine_world_position(e,node));
    verify_human(human_action(0)== -1 && human_action(p)==HUMAN_STAND && human_play(p,HUMAN_WAVE) &&
        human_action(p)==HUMAN_WAVE && human_step(p,433) && en_world(e) &&
        game_y(engine_world_position(e,node))>y+80 && engine_count(e)==HUMAN_JOINTS+1 && load64(e+112)==1,
        "only the supplied skin moves on a bare rig");
    verify_human(human_height(p,1975) && human_hair(p,HUMAN_HAIR_KNOT) && human_sync(p) &&
        engine_count(e)==HUMAN_JOINTS+1 && load64(human_controller(p)+32)==1975 &&
        human_joint_local(p,HUMAN_HEAD,buffer) && load64(buffer+96)==hu_head_scale(p),"bare rig refit preserves supplied surfaces");
    verify_human(human_detach(p) && !engine_count(e) && !engine_alive(e,node) && human_attach(p,e) &&
        engine_count(e)>HUMAN_JOINTS+1,"the choice of skin belongs to the attachment");
    engine_buffer_free(buffer,HUMAN_FRAME_BYTES);human_free(p);engine_close(e);
}

// A restored design must look the same as the edited one. Compare the
// visible geometry, transforms, pigment and material before rasterization.
fn same_human_surfaces(e,a,b) {
    let i=0;
    while i<hu_slots {
        let x=en_node(e,load64(hu_slot(a,i)));let y=en_node(e,load64(hu_slot(b,i)));
        if x && load64(x+56)&ENGINE_HIDDEN {x=0;}
        if y && load64(y+56)&ENGINE_HIDDEN {y=0;}
        if (!x)!=(!y) {return 0;}
        if x {
            if load64(x+48)!=load64(y+48) || load64(x+384)!=load64(y+384) || !en_equal(x+128,y+128,104) {return 0;}
            let m=en_mesh(e,load64(x+40));let n=en_mesh(e,load64(y+40));
            if load64(m+16)!=load64(n+16) || (m!=n && !en_equal(load64(m),load64(n),load64(m+16)*32)) {return 0;}
        }
        i=i+1;
    }
    return 1;
}
// A mesh can change without moving the intended landmark. Check the
// direction of the edits in head space, independently of the camera.
fn face_measurement(p,field) {
    if field==HUMAN_FACE_WIDTH {return hu_half_face(p,79);}
    if field==HUMAN_EYE_OPENING {return hu_lid(p,1,0,1)-hu_lid(p,1,0,0);}
    if field==HUMAN_BROW_ANGLE {return hu_brow_y(p,1,733)-hu_brow_y(p,1,-733);}
    if field==HUMAN_NOSE_WIDTH {return hu_nose(p,1530,72);}
    return hu_mouth_span(p);
}
fn human_face_test() {
    let e=engine_create(48,64,448,ENGINE_SOFTWARE);let p=human_create();
    verify_human(human_attach(p,e) && human_play(p,HUMAN_WALK) && human_sample(p,217) &&
        en_world(e),"pose a character before face edits");
    let head=human_bone(p,HUMAN_HEAD);let mount=human_bone(p,HUMAN_EYE_MOUNT);
    let body=load64(hu_slot(p,15)+8);let pos=engine_buffer(24);
    en_copy(pos,engine_world_position(e,mount),24);
    let field=HUMAN_FACE_WIDTH;
    while field<HUMAN_FIELDS {
        let slot=0;
        if field==HUMAN_EYE_OPENING {slot=1;}
        if field==HUMAN_BROW_ANGLE {slot=5;}
        if field==HUMAN_MOUTH_WIDTH {slot=6;}
        let middle=face_measurement(p,field);
        verify_human(human_set(p,field,0) && human_sync(p),"minimum face shape");
        let low=face_measurement(p,field);
        let mesh=en_mesh(e,load64(hu_slot(p,slot)+8));let count=load64(mesh+16);
        let before=render__crc32(load64(mesh),count*32);
        verify_human(human_set(p,field,1000) && human_sync(p) && en_world(e),"maximum face shape");
        verify_human(low<middle && middle<face_measurement(p,field),
            "each face control moves its landmark through the neutral value");
        mesh=en_mesh(e,load64(hu_slot(p,slot)+8));
        verify_human(load64(mesh+16)==count && render__crc32(load64(mesh),count*32)!=before,
            "each face slider reshapes the corresponding surface at fixed topology");
        verify_human(load64(hu_slot(p,15)+8)==body && head==human_bone(p,HUMAN_HEAD) &&
            load64(p+24)==217 && en_equal(pos,engine_world_position(e,mount),24),
            "facial features leave the body, clock and animated eye mount alone");
        field=field+1;
    }
    verify_human(human_set(p,HUMAN_AGE,1000) && human_set(p,HUMAN_EYE_OPENING,0) &&
        human_set(p,HUMAN_SMILE,1000) && human_set(p,HUMAN_CHEEKS,0) && human_sync(p),
        "narrow eyes on a broad smile");
    let t= -1000;
    while t<=1000 {
        let gap=hu_lid(p,1,t,1)-hu_lid(p,1,t,0);
        verify_human((game_abs(t)==1000 && !gap) || (game_abs(t)<1000 && gap>0),
            "lids meet only at the two corners");
        t=t+100;
    }
    let other=human_clone(p);
    verify_human(human_attach(other,e) && human_play(other,HUMAN_WALK) && human_sample(other,217) &&
        en_world(e) && same_human_surfaces(e,p,other),"face refit matches a new character");
    human_free(other);
    // Alternate edits that affect the shared skin with ones confined
    // to the lids, lips, brows, whiskers and their fitted accessories.
    verify_human(human_set(p,HUMAN_GLASSES,1) && human_set(p,HUMAN_JEWELLERY,1) &&
        human_set(p,HUMAN_JAW,0) && human_set(p,HUMAN_FACE_WIDTH,0) &&
        human_set(p,HUMAN_BEARD,2) && human_sync(p),"attach glasses, hoops and a beard");
    let skull=en_mesh(e,load64(hu_slot(p,0)+8));let revision=load64(skull+80);
    let i=0;
    while i<6 {
        if i==0 {human_set(p,HUMAN_MOUTH_WIDTH,0);}
        if i==1 {human_set(p,HUMAN_BROW_ANGLE,470);human_set(p,HUMAN_EYE_OPENING,910);}
        if i==2 {human_set(p,HUMAN_BEARD,HUMAN_STUBBLE);}
        if i==3 {human_set(p,HUMAN_BEARD,1);human_set(p,HUMAN_EYE_OPENING,408);}
        if i==4 {human_set(p,HUMAN_FACE_WIDTH,1000);human_set(p,HUMAN_JAW,1000);}
        if i==5 {human_set(p,HUMAN_NOSE,0);human_set(p,HUMAN_NOSE_WIDTH,0);human_set(p,HUMAN_SMILE,0);}
        other=human_clone(p);
        verify_human(human_sync(p) && human_attach(other,e) && human_play(other,HUMAN_WALK) &&
            human_sample(other,217) && en_world(e) && same_human_surfaces(e,p,other),
            "incremental details and material changes match a freshly assembled face");
        verify_human((load64(skull+80)==revision)==(i<4),"only changes to the common surface update the skull");
        human_free(other);i=i+1;
    }
    engine_buffer_free(pos,24);human_free(p);engine_close(e);
}
fn human_wardrobe_test() {
    let e=engine_create(64,64,448,ENGINE_SOFTWARE);let p=human_create();
    let style=HUMAN_TEE;
    while style<=HUMAN_OVERSHIRT {
        verify_human(human_wear(p,style) && hu_width(p,320)<hu_width(p,870) &&
            hu_side_depth(p,320)<hu_side_depth(p,680),"default garments taper at the waist in both views");
        style=style+1;
    }
    verify_human(human_wear(p,HUMAN_FLIGHT) && human_wear(p,HUMAN_WORKWEAR) &&
        human_set(p,HUMAN_HAT,HUMAN_CAP) && human_set(p,HUMAN_JEWELLERY,1) && human_set(p,HUMAN_BAG,HUMAN_SLING) &&
        human_set(p,HUMAN_GLOVES,1) && human_set(p,HUMAN_WATCH,1) && human_play(p,HUMAN_IDLE) && human_attach(p,e),
        "attach a layered outfit");
    style=0;let previous=0;
    while style<=HUMAN_HAIR_KNOT {
        verify_human(human_hair(p,style) && human_sync(p),"refit hair under cap");
        if style!=HUMAN_HAIR_NONE {
            let mesh=load64(hu_slot(p,12)+8);
            verify_human(mesh && mesh!=previous,"the cap keeps the haircut at the nape");
            previous=mesh;
        }
        style=style+1;
    }
    verify_human(human_hair(p,HUMAN_HAIR_WAVES) && human_sync(p),"restore waves");
    let relaxed=load64(hu_slot(p,85)+8);
    verify_human(relaxed && human_play(p,HUMAN_WAVE) && load64(hu_slot(p,85)+8)!=relaxed,
        "the glove follows an open palm");
    let waving=load64(hu_slot(p,85)+8);
    verify_human(human_play(p,HUMAN_JOG) && load64(hu_slot(p,85)+8)!=waving &&
        load64(hu_slot(p,85)+8)!=relaxed && human_play(p,HUMAN_IDLE) && load64(hu_slot(p,85)+8)==relaxed,
        "switch gloves between hand poses and reuse the original");
    let i=0;
    while i<4 {
        if !i {human_set(p,HUMAN_HAT,0);}
        if i==1 {
            human_wear(p,HUMAN_TEE);human_wear(p,HUMAN_JOGGERS);
            human_set(p,HUMAN_PRINT,HUMAN_WAVES);human_set(p,HUMAN_BEARD,HUMAN_STUBBLE);
        }
        if i==2 {
            human_wear(p,HUMAN_OVERSHIRT);human_wear(p,HUMAN_LINEN);
            human_set(p,HUMAN_BELT,HUMAN_LEATHER_BELT);human_set(p,HUMAN_AGE,890);
            human_set(p,HUMAN_BAG,HUMAN_TOTE);human_set(p,HUMAN_EYES,931);
        }
        if i==3 {
            human_clear_accessories(p);human_wear(p,HUMAN_UNIFORM);human_wear(p,HUMAN_CARGO);
            human_wear(p,HUMAN_BOOTS);human_set(p,HUMAN_BELT,HUMAN_DUTY_BELT);
        }
        let copy=human_clone(p);
        verify_human(human_sync(p) && human_play(copy,HUMAN_IDLE) && human_attach(copy,e) &&
            en_world(e) && same_human_surfaces(e,p,copy),"a fresh copy matches the live wardrobe");
        human_free(copy);i=i+1;
    }
    human_free(p);engine_close(e);
}
fn human_motion_test() {
    let e=engine_create(48,64,160,ENGINE_SOFTWARE);let p=human_create();
    let pose=engine_buffer(hu_pose_bytes);
    verify_human(human_play(p,HUMAN_WALK) && human_attach(p,e) && !human_play(p,9) &&
        !human_fade(p,HUMAN_IDLE,60001) && !human_step(p,-1) && !human_sample(p,1000000000001),"motion controls validate input");
    let i=0;
    while i<3 {
        let h=1450+325*i;
        verify_human(human_height(p,h) && human_set(p,HUMAN_LEGS,475+i*50) &&
            human_set(p,HUMAN_ARMS,1150-i*150) && human_sync(p),"change build mid-stride");
        let length=human_stride_mm(p,HUMAN_WALK);let cycle=human_period(HUMAN_WALK);
        verify_human(length>600 && human_stride_mm(p,HUMAN_JOG)>length && !human_stride_mm(p,HUMAN_IDLE),"stride follows the leg length");
        let k=0;
        while k<16 {
            let time=k*cycle/16;
            verify_human(human_place(p,0,0,-length*k/16,0) && human_sample(p,time) && en_world(e),"sample walk in world space");
            let joint=HUMAN_RIGHT_FOOT;if k>=8 {joint=HUMAN_LEFT_FOOT;}
            let foot=hu_rag_joint(p,joint);let contact= -length/4;if k>=8 {contact=contact-length/2;}
            verify_human(game_abs(game_y(foot)-hu_ankle(p))<=5 && game_abs(game_z(foot)-contact)<=5,
                "planted foot stays at ground level and at the same world Z");
            k=k+1;
        }
        i=i+1;
    }
    verify_human(human_sample(p,142),"sample absolute clock");
    en_copy(pose,p+hu_poses,hu_pose_bytes);
    verify_human(human_step(p,700) && human_step(p,420) && en_equal(pose,p+hu_poses,hu_pose_bytes),"walk loops at one period");
    verify_human(!human_arm_swing(0,0,0) && !human_arm_swing(p,1001,0) && !human_arm_swing(p,0,-1),
        "validate arm swing limits");
    verify_human(human_arm_swing(p,0,1000) && human_sync(p) &&
        load64(p+hu_poses+64)==7500 && load64(p+hu_poses+88)==-17700 &&
        en_equal(pose+112,p+hu_poses+112,hu_pose_bytes-112),"carrying with the right arm leaves legs and left arm unchanged");
    verify_human(human_arm_swing(p,1000,250) && human_detach(p) && human_attach(p,e) &&
        en_equal(pose,p+hu_poses,152) && load64(p+hu_poses+152)==hu_mix(7500,load64(pose+152),250),
        "left arm swing survives reattachment");
    verify_human(human_arm_swing(p,1000,1000) && human_sync(p) && en_equal(pose,p+hu_poses,hu_pose_bytes),
        "restore full arm swing at the current time");
    verify_human(human_fade(p,HUMAN_WAVE,400) && en_equal(pose,p+hu_poses,hu_pose_bytes),"crossfade starts at the current pose");
    let target=engine_buffer(hu_pose_bytes);hu_clip(p,HUMAN_WAVE,200,target);
    verify_human(human_step(p,200) && !en_equal(pose,p+hu_poses,hu_pose_bytes) &&
        load64(p+hu_poses+168)==hu_mix(load64(pose+168),load64(target+168),500),
        "crossfade mixes the raised arm at the midpoint");
    engine_buffer_free(target,hu_pose_bytes);
    verify_human(human_step(p,200) && !load64(p+88),"crossfade finishes");
    en_copy(pose,p+hu_poses,hu_pose_bytes);
    verify_human(human_play(p,HUMAN_WAVE) && human_sample(p,400) && en_equal(pose,p+hu_poses,hu_pose_bytes),
        "fade endpoint equals a direct sample");
    let revision=load64(e+144);
    verify_human(human_sample(p,400) && load64(e+144)==revision,"repeated timestamp is a no-op");
    verify_human(human_fade(p,HUMAN_JOG,600) && human_step(p,182),"transition away from a wave");
    en_copy(pose,p+hu_poses,hu_pose_bytes);
    verify_human(human_detach(p) && human_attach(p,e) && en_equal(pose,p+hu_poses,hu_pose_bytes) &&
        human_step(p,418) && !load64(p+88),"reattach preserves an active transition and its clock");
    engine_buffer_free(pose,hu_pose_bytes);human_free(p);engine_close(e);
}
fn human_fall_test() {
    let e=engine_create(48,64,160,ENGINE_SOFTWARE);let p=human_create();let ground=game_solids(1);
    game_solid(ground,-5000,-4000,-5000,5000,0,5000);
    let w=game_ragdolls(1,ground);let r=game_ragdoll(w,0);
    let links=engine_buffer(240);let pose=engine_buffer(264);
    verify_human(!human_ragdoll_launch(p,r,5,50,17) && human_attach(p,e) && !human_ragdoll_sample(p,r,0) &&
        !human_ragdoll_step(p,w,0,0,0) && !human_ragdoll_launch(p,r,10001,0,0),"reject disconnected falls");
    let i=0;
    while i<3 {
        let h=1450+i*325;
        verify_human(human_height(p,h) && human_place(p,125,0,-49,47000) && human_play(p,HUMAN_WALK) &&
            human_sample(p,235) && human_ragdoll_launch(p,r,5,50,17),"launch a fitted fall");
        verify_human(en_equal(game_ragdoll_foot(r,-1),hu_rag_joint(p,HUMAN_LEFT_FOOT),24) &&
            en_equal(game_ragdoll_hand(r,1),hu_rag_joint(p,HUMAN_RIGHT_HAND),24) &&
            load64(game_ragdoll_character(r)+32)==h && game_ragdoll_character(r)!=human_controller(p),
            "solver starts from the animated limb positions with its own controller");
        hu_rag_links(p,links);
        let mass=0;let k=0;
        while k<10 {mass=mass+game_z(links+k*24);k=k+1;}
        verify_human(mass==human_mass_kg(p)*1000 && game_x(links+48)==hu_upper(p) && game_x(links+216)==hu_shin(p),
            "measured link lengths and masses");
        store64(links+232,0);
        verify_human(!game_ragdoll_step_fitted(w,0,0,0,links) && !human_ragdoll_step(p,w,0,500,1) &&
            !human_ragdoll_step(p,w,-1,0,0) && !game_ragdoll_age(r) && !human_ragdoll_sample(p,r,1001),
            "preflight rejects bad dimensions, flags, ids and interpolation fractions");
        let span=load64(r+560);let size=game_ragdoll_scale(r);
        hu_rag_links(p,links);
        store64(r+560,500);store64(links,size);store64(links+144,size);store64(links+168,size);
        verify_human(!game_ragdoll_step_fitted(w,0,0,0,links) && !game_ragdoll_age(r),
            "reject a custom arm beyond the contact search before advancing the fall");
        store64(r+560,span);
        k=0;
        while k<24 {
            verify_human(human_ragdoll_step(p,w,0,0,i%2) && game_ragdoll_age(r)==k+1,"step fitted physics");
            let t=(k%3)*500;
            let pelvis=hu_rag_joint(p,HUMAN_PELVIS);
            verify_human(game_ragdoll_sample(pose,r,t) && human_ragdoll_sample(p,r,t) && en_world(e) &&
                game_abs(game_x(pelvis)-game_x(pose))<=1 && game_abs(game_y(pelvis)-game_y(pose))<=1 &&
                game_abs(game_z(pelvis)-game_z(pose))<=1,"display interpolated pelvis within one millimetre");
            k=k+1;
        }
        verify_human(human_sample(p,235) && !load64(p+104) && en_world(e) &&
            game_y(hu_rag_joint(p,HUMAN_LEFT_HAND))>h/4,"same timestamp can restore normal animation");
        i=i+1;
    }
    verify_human(engine_remove(e,human_bone(p,HUMAN_RIGHT_HAND)) && !human_ragdoll_launch(p,r,0,0,0),
        "a deleted socket cannot be used to seed a solver");
    engine_buffer_free(links,240);engine_buffer_free(pose,264);human_free(p);engine_close(e);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let reference=0;if argc==3 && h_equal(load64(argv+8),"--profile") {reference=load64(argv+16);}
    profile_checks(reference);human_scene_test();human_custom_skin_test();human_face_test();human_wardrobe_test();human_motion_test();human_fall_test();
    h_print(1,h_cat3("human characters: ",h_int(human_checks)," checks passed\n"));return 0;
}
