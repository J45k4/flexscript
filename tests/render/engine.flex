import "../../libs/engine.flex";
import "desktop.flex";
import "rays.flex";
import "glass.flex";
import "fps.flex";
import "destruction.flex";
import "programs-native.flex";

global checks=0;
global benchmark_gpu=0;
fn check_engine(ok,why) {h_assert(ok,why);checks=checks+1;return 1;}
fn fixture(w,h,n,backend) {
    let e=engine_create(w,h,n,backend);
    check_engine(e && engine_backend(e)==backend && engine_scene(e)==e,"open retained scene");
    // Isolate the passes under test. The automatic preset has its own fixture.
    engine_effects(e,ENGINE_OCCLUSION,512,1000);
    engine_profile(e,ENGINE_FULL,16667);
    return e;
}
fn frame(e) {return check_engine(engine_render(e),"frame submission");}
fn pixel(e,x,y) {return engine_rgba(e)+(y*engine_width(e)+x)*4;}
fn pos(e,n,x,y,z) {
    let p=engine_world_position(e,n);
    return p && load64(p)==x && load64(p+8)==y && load64(p+16)==z;
}
fn fractional_placement() {
    let e=fixture(64,64,4,ENGINE_SOFTWARE);
    let g=engine_group(e,0);
    let part=engine_add(e,g,engine_box(e,200,200,200),engine_material(e,0xacecee));
    check_engine(!engine_submm_offset(e,g,501,0,0) && !engine_submm_offset(e,g,0,0,-501),
                 "reject out-of-range micrometre offsets");
    check_engine(engine_submm_offset(e,g,250,-500,0) && engine_submm_offset(e,part,0,0,100),
                 "place close-up parts");
    frame(e);
    let buf=engine_buffer(96);
    en_instance(e,en_node(e,part),buf);
    render_float(buf+80,125,500000);render_float(buf+84,-250,500000);render_float(buf+88,50,500000);
    check_engine(pos(e,part,0,0,0) && gui__u32(buf+12)==gui__u32(buf+80) &&
                 gui__u32(buf+28)==gui__u32(buf+84) && gui__u32(buf+44)==gui__u32(buf+88),
                 "GPU retains inherited fractional placement without changing integer queries");
    engine_submm_offset(e,g,250,-500,0);frame(e);
    check_engine(!engine_stat(e,ENGINE_TRANSFORMS),"unchanged fractional placement stays idle");
    engine_submm_offset(e,part,0,0,0);frame(e);
    en_instance(e,en_node(e,part),buf);
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==1 && !gui__u32(buf+44),
                 "clear fractional displacement of one part");
    engine_buffer_free(buf,96);engine_close(e);return 1;
}
fn hierarchy() {
    fractional_placement();
    check_engine(!engine_create(0,40,4,0) && !engine_create(12,12,65536,0) &&
                 !engine_create(12,12,4,ENGINE_WEBGPU),"reject invalid sizes or unsupported explicit device");
    let e=fixture(96,96,6,ENGINE_SOFTWARE);
    let mesh=engine_box(e,200,200,200);let m=engine_material(e,0xacecee);
    check_engine(mesh==engine_box(e,200,200,200) && m==engine_material(e,0xacecee),"asset interning");
    let g=engine_group(e,0);let a=engine_group(e,g);let b=engine_add(e,a,mesh,m);
    let c=engine_add(e,0,mesh,m);
    check_engine(!engine_add(e,123,mesh,m) && !engine_add(e,0,mesh,0) && !engine_add(e,0,0,m),"invalid links");
    check_engine(!engine_reparent(e,g,b) && !engine_reparent(e,a,a) && engine_parent(e,b)==a,"reject cycles");
    engine_position(e,g,200,0,0);engine_position(e,a,100,0,0);engine_position(e,b,0,100,0);
    engine_scale(e,g,2000);engine_rotation(e,g,0,0,90000);
    frame(e);
    check_engine(pos(e,b,0,200,0) && pos(e,a,200,200,0) && pos(e,c,0,0,0),"rotate and scale local translations");
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==4,"initial propagation");
    engine_position(e,b,0,100,0);frame(e);
    check_engine(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_BOUNDS) &&
                 !engine_stat(e,ENGINE_TESTED) && !engine_stat(e,ENGINE_PACKED_BYTES),"idle skips scene work");
    engine_position(e,a,250,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==2 && engine_stat(e,ENGINE_BOUNDS)==4 &&
                 pos(e,b,0,500,0),"refit only changed descendants and ancestors");
    check_engine(engine_reparent(e,b,c),"adopt a child");frame(e);
    check_engine(pos(e,b,0,100,0) && engine_parent(e,b)==c,"preserve local pose");
    engine_flags(e,c,ENGINE_HIDDEN);frame(e);check_engine(!engine_visible(e,b),"hide subtree");
    engine_flags(e,c,0);frame(e);check_engine(engine_visible(e,b),"restore subtree");
    check_engine(engine_remove(e,c) && !engine_alive(e,c) && !engine_alive(e,b) &&
                 !engine_remove(e,b) && engine_count(e)==2,"remove subtree atomically");
    let d=engine_add(e,0,mesh,m);
    check_engine(d!=b && !engine_position(e,b,1,1,1) && engine_parent(e,d)==0,"generation guards reused slots");
    check_engine(engine_scale(e,g,1000000) && engine_scale(e,a,2000) && !engine_render(e),"reject excessive inherited scale");
    engine_scale(e,g,1000);frame(e);check_engine(engine_pick(e,48,48)==d,"recover from invalid transform");
    engine_close(e);
    e=fixture(8,8,4096,ENGINE_SOFTWARE);g=0;let i=0;
    while i<4096 {g=engine_group(e,g);engine_position(e,g,0,1,0);i=i+1;}
    frame(e);
    check_engine(pos(e,g,0,4096,0) && !engine_group(e,0) && engine_remove(e,1) && !engine_count(e),
                 "deep iterative update and removal at exact capacity");
    engine_close(e);return 1;
}
// The floor under the canopy receives only secondary light. No sun
// shadow map or screen-space depth bias can account for the difference.
fn canopy(e) {
    engine_profile(e,ENGINE_FULL,16667);
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,128,1000);
    engine_camera(e,0,1670,4370,0,350,0,3600000,30,20000);
    engine_sun(e,-1,1,1,520,0);
    let wood=engine_material(e,0x986247);let grey=engine_material(e,0xc0c0c0);
    let floor=engine_add(e,0,engine_box(e,6000,100,7000),grey);engine_position(e,floor,0,-50,0);
    let g=engine_group(e,0);
    let top=engine_add(e,g,engine_box(e,2200,80,1100),wood);engine_position(e,top,0,800,0);
    let i=0;
    while i<4 {
        let leg=engine_add(e,g,engine_box(e,110,760,110),wood);
        engine_position(e,leg,(2*(i%2)-1)*940,380,(2*(i/2)-1)*440);
        i=i+1;
    }
    return top;
}
fn ceiling_light(e) {
    engine_sun(e,-1,1,1,0,0);
    return engine_softbox(e,0,0,2550,0,0,0,0,1750,1440,0,0xffffff,8000,126);
}
fn small_casters(backend) {
    let e=fixture(96,54,24,backend);canopy(e);frame(e);
    let g=load64(e+7136);let bytes=en_vol_slots(g)-(g+1024);
    let before=engine_buffer(bytes);en_copy(before,g+1024,bytes);
    // Place a bevel across one sample on all three axes. Multiple faces
    // share the cell, so a list of unique cell IDs would lose hits.
    let cell=load64(g+24);let mid=cell*64+cell/4;
    let x=load64(g)+mid;let y=load64(g+8)+mid;let z=load64(g+16)+mid;
    let id=engine_rounded_box(e,18,20,16,3,1);let mesh=en_mesh(e,id);
    let part=engine_add(e,0,id,engine_material(e,0x625e50));
    engine_position(e,part,x,y,z);frame(e);
    let s=en_vol_slots(g)+(part&65535)*en_vol_slot;
    check_engine(load64(s)==en_mesh(e,load64(mesh+72)) && load64(s+192)==6,
                 "small solid uses a light-grid LOD and retains repeated hits");
    // A runtime LOD change can affect secondary shadows without a pose edit.
    let coarse=load64(mesh+72);let threshold=load64(mesh+80);
    check_engine(engine_lod(e,id,0,0),"unlink light-grid LOD");frame(e);
    check_engine(load64(s)==mesh && !engine_stat(e,ENGINE_TRANSFORMS),
                 "unlinking LOD updates the stationary caster immediately");
    check_engine(engine_lod(e,id,coarse,threshold),"restore light-grid LOD");frame(e);
    check_engine(load64(s)==en_mesh(e,coarse) && load64(s+192)==6,
                 "relinking LOD restores the coarse caster without motion");
    let left=load64(s+136);
    engine_set_mesh(e,part,engine_box(e,120,20,16));frame(e);
    check_engine(load64(s+136)<left,"mesh replacement updates light-grid bounds at the same pose");
    engine_set_mesh(e,part,id);frame(e);
    check_engine(load64(s+136)==left && load64(s+192)==6,"restored caster recovers bounds and coverage");
    engine_position(e,part,x+cell,y,z);engine_rotation(e,part,11000,28000,8000);frame(e);
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==1 && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
                 "moving a small caster reuses its geometry");
    engine_scale(e,part,8000);frame(e);
    check_engine(load64(s)==mesh && load64(s+192)>8,"large caster uses the original mesh and replay");
    engine_scale(e,part,1000);engine_position(e,part,x+cell/4,y+cell/4,z+cell/4);frame(e);
    check_engine(!load64(s+192),"a solid between coverage samples contributes no hits");
    engine_remove(e,part);frame(e);
    check_engine(en_equal(before,g+1024,bytes),"moving and removing a caster restores all levels and counts");
    // A dynamic mesh can change shape at the same address and pose.
    let narrow=en_mesh(e,engine_box(e,260,90,520));
    let wide=en_mesh(e,engine_box(e,1240,90,520));
    let changing=engine_dynamic_mesh(e,load64(narrow),36);
    let panel=engine_add(e,0,changing,engine_material(e,0x625e50));
    engine_position(e,panel,0,1370,0);frame(e);
    let first=engine_buffer(en_vol_bytes);en_copy(first,g+1024,en_vol_bytes);
    check_engine(engine_update_mesh(e,changing,load64(wide),36),"reshape a caster in place");
    frame(e);
    check_engine(!en_equal(first,g+1024,en_vol_bytes),"in-place mesh edit changes secondary shadows");
    engine_remove(e,panel);frame(e);
    check_engine(en_equal(before,g+1024,bytes),"removing a reshaped caster leaves no stale hits");
    engine_buffer_free(first,en_vol_bytes);
    engine_buffer_free(before,bytes);engine_close(e);return 1;
}
fn diffuse_shadows(backend) {
    let e=fixture(160,90,16,backend);let top=canopy(e);
    frame(e);let shade=load8(pixel(e,80,59));let volume=load64(e+7136);
    check_engine(volume && (backend!=ENGINE_GL || engine_stat(e,ENGINE_TEXTURE_BYTES)==en_vol_bytes),
                 "first secondary-light field includes all six levels");
    frame(e);
    check_engine(!engine_stat(e,ENGINE_UPLOAD_BYTES) && !engine_stat(e,ENGINE_TRANSFORMS) &&
                 !engine_stat(e,ENGINE_DRAW_CALLS),"idle secondary shadows are retained");
    engine_flags(e,top,ENGINE_NO_SHADOW);frame(e);
    let clear=load8(pixel(e,80,59));let changed=engine_stat(e,ENGINE_TEXTURE_BYTES);
    check_engine(clear>shade+5 && (backend!=ENGINE_GL || (changed>0 && changed<en_vol_bytes/8)),
                 "a canopy blocks ambient floor light and updates just its volume bounds");
    engine_flags(e,top,0);ceiling_light(e);frame(e);
    shade=load8(pixel(e,80,59));
    engine_tint(e,top,0x63acbe);frame(e);
    check_engine(!engine_stat(e,ENGINE_TEXTURE_BYTES) && volume==load64(e+7136),
                 "colour changes do not rebuild shadows");
    let other=engine_add(e,0,engine_box(e,2200,80,1100),engine_material(e,0xc0c0c0));
    engine_position(e,other,0,800,0);frame(e);
    engine_remove(e,other);frame(e);
    check_engine(render__abs(load8(pixel(e,80,59))-shade)<=2,"removing a coincident surface preserves the other shadow");
    engine_flags(e,top,ENGINE_HIDDEN);frame(e);clear=load8(pixel(e,80,59));
    check_engine(clear>shade+30,"a rectangular lamp casts a soft shadow without a sun");
    engine_flags(e,top,0);
    engine_set_material(e,top,engine_surface(e,0x333333,80,0,0,0));frame(e);
    check_engine(load8(pixel(e,80,59))>=clear-2,"transparent sheets are not solid blockers");
    let cut=engine_buffer(4);
    let masked=engine_cutout(e,engine_surface(e,0xffffff,255,engine_texture(e,cut,1,1),0,0),128);
    engine_buffer_free(cut,4);
    check_engine(masked && engine_set_material(e,top,masked),"empty cutout");
    frame(e);check_engine(load8(pixel(e,80,59))>=clear-2,"cutouts leave the light path open");
    engine_set_material(e,top,engine_material(e,0x986247));frame(e);
    check_engine(load8(pixel(e,80,59))<clear-30,"opaque material restores the shadow");
    engine_position(e,engine_parent(e,top),1690,0,0);frame(e);
    check_engine(load8(pixel(e,80,59))>shade+12 && engine_stat(e,ENGINE_TRANSFORMS)==6 &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES),"a changed subtree moves its shadow without vertex traffic");
    engine_position(e,engine_parent(e,top),0,0,0);frame(e);
    check_engine(engine_recover(e),"reopen secondary light device");frame(e);
    check_engine(render__abs(load8(pixel(e,80,59))-shade)<=2 &&
                 (backend!=ENGINE_GL || engine_stat(e,ENGINE_TEXTURE_BYTES)>=en_vol_bytes),
                 "recovery uploads the existing world shadow data");
    // The top now sets a different upper bound while the old grid still
    // fits. Rebuilding at a new origin would shift shadows after a toggle.
    engine_position(e,top,0,855,0);frame(e);
    let before=engine_buffer(160*90*4);en_copy(before,engine_rgba(e),160*90*4);
    engine_effects(e,0,0,1000);frame(e);
    check_engine(!load64(e+7136),"disabling lighting releases the shadow field");
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,128,1000);frame(e);
    check_engine(en_equal(before,engine_rgba(e),160*90*4),"restoring effects after motion preserves every shadow pixel");
    engine_buffer_free(before,160*90*4);
    engine_camera(e,0,430,3300,0,0,0,8100000,30,20000);frame(e);
    check_engine(!engine_stat(e,ENGINE_TEXTURE_BYTES),"a new camera keeps the same shadow field");
    engine_profile(e,ENGINE_FAST,16667);frame(e);
    check_engine(!load64(e+7136),"a fast frame releases the high quality field");
    engine_profile(e,ENGINE_FULL,16667);frame(e);
    check_engine(load64(e+7136),"returning to full quality restores secondary shadows");
    volume=load64(e+7136);
    before=engine_buffer(160*90*4);en_copy(before,engine_rgba(e),160*90*4);
    engine_profile(e,ENGINE_ADAPTIVE,16667);engine_interacting(e,1);frame(e);
    check_engine(load64(e+7136)==volume && !engine_stat(e,ENGINE_TEXTURE_BYTES) &&
                 en_equal(before,engine_rgba(e),160*90*4),"holding a drag keeps the same shadow field and lighting");
    engine_timing(e,50000);engine_timing(e,50000);engine_timing(e,50000);
    engine_camera(e,25,430,3300,0,0,0,8100000,30,20000);frame(e);
    check_engine(engine_quality(e)==ENGINE_FAST && load64(e+7136)==volume &&
                 load64(engine_packet(e)+112) && !engine_stat(e,ENGINE_TEXTURE_BYTES),
                 "slow adaptive motion keeps post and secondary lighting enabled");
    engine_camera(e,0,430,3300,0,0,0,8100000,30,20000);frame(e);
    check_engine(en_equal(before,engine_rgba(e),160*90*4),"returning to the same pose preserves every pixel");
    frame(e);check_engine(!engine_stat(e,ENGINE_UPLOAD_BYTES),"a stationary drag sends no extra uniforms");
    engine_interacting(e,0);frame(e);
    check_engine(load64(e+7136)==volume && !engine_stat(e,ENGINE_TRANSFORMS) &&
                 !engine_stat(e,ENGINE_UPLOAD_BYTES) && en_equal(before,engine_rgba(e),160*90*4),
                 "ending a drag does not relight the scene");
    engine_buffer_free(before,160*90*4);
    engine_profile(e,ENGINE_FULL,16667);
    let node=1;
    while node<=7 {engine_flags(e,node,ENGINE_NO_SHADOW);node=node+1;}
    frame(e);frame(e);
    check_engine(!load64(e+7136) && load64(e+7144)==2 &&
                 !engine_stat(e,ENGINE_UPLOAD_BYTES),"an empty caster set releases the field and stays idle");
    engine_flags(e,top,0);frame(e);
    check_engine(load64(e+7136) && (backend!=ENGINE_GL || engine_stat(e,ENGINE_TEXTURE_BYTES)>=en_vol_bytes),
                 "restoring a caster recreates the field on demand");
    engine_close(e);return 1;
}
fn retained_casters(backend) {
    let e=fixture(128,96,6,backend);
    engine_effects(e,ENGINE_SHADOW,128,1000);
    let mesh=engine_box(e,120,120,120);let m=engine_material(e,0xf5c03a);
    let a=engine_add(e,0,mesh,m);let b=engine_add(e,0,mesh,m);
    engine_position(e,b,6000,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_INSTANCES)==2 && engine_stat(e,ENGINE_PACKED_BYTES)==160,
                 "offscreen caster occupies a transient instance slot");
    frame(e);
    check_engine(engine_stat(e,ENGINE_INSTANCES)==1 && !engine_stat(e,ENGINE_PACKED_BYTES),
                 "idle frame keeps just the active instance");
    engine_position(e,a,50,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_INSTANCES)==2 && engine_stat(e,ENGINE_PACKED_BYTES)==80 &&
                 engine_stat(e,ENGINE_SHADOW_UPDATES)==1,"shadow refresh keeps an unchanged offscreen caster");
    frame(e);engine_position(e,b,6200,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_PACKED_BYTES)==80 && load64(load64(engine_packet(e)+56))==1,
                 "a changed offscreen caster refreshes its own slot");
    let data=load64(engine_packet(e)+40);let expected=engine_buffer(80);
    en_instance(e,en_node(e,b),expected);
    engine_camera(e,6200,0,5000,6200,0,0,1900000,10,100000);frame(e);
    check_engine(en_equal(data,expected,80) && !engine_stat(e,ENGINE_TRANSFORMS),
                 "camera changes draw order without changing the instance payload");
    engine_tint(e,a,0xd02263);
    engine_camera(e,0,0,5000,0,0,0,1900000,10,100000);frame(e);
    en_instance(e,en_node(e,a),expected);
    check_engine(en_equal(data,expected,80),"new tint survives a return to the original slot");
    engine_remove(e,a);let next=engine_add(e,0,mesh,m);frame(e);
    en_instance(e,en_node(e,next),expected);
    check_engine((next&65535)==(a&65535) && en_equal(data,expected,80),
                 "reused node slot starts with its own transform and material");
    engine_buffer_free(expected,80);
    engine_close(e);return 1;
}
fn external_pacing(backend) {
    let e=fixture(96,80,4,backend);
    check_engine(!engine_profile(e,ENGINE_ADAPTIVE,0) && !engine_profile(e,ENGINE_FULL,99) &&
                 !engine_profile(e,ENGINE_FULL,-1),"invalid frame budgets");
    if backend!=ENGINE_GL {
        check_engine(!engine_profile(e,ENGINE_FULL,0),"external pacing requires offscreen GL");
        engine_close(e);return 1;
    }
    let id=engine_add(e,0,engine_box(e,900,900,900),engine_material(e,0xf2a463));
    engine_camera(e,0,430,3300,0,0,0,8100000,30,20000);frame(e);
    let bytes=96*80*4;let image=engine_buffer(bytes);
    check_engine(image && engine_rgba(e),"reference readback");
    en_copy(image,engine_rgba(e),bytes);
    check_engine(engine_profile(e,ENGINE_FULL,0) && engine_position(e,id,800,0,0) &&
                 engine_render(e) && engine_position(e,id,0,0,0) && engine_render(e) &&
                 engine_rgba(e) && en_equal(image,engine_rgba(e),bytes),"read last queued frame");
    check_engine(engine_profile(e,ENGINE_FULL,16667) && engine_position(e,id,800,0,0) &&
                 engine_render(e) && engine_rgba(e) && !en_equal(image,engine_rgba(e),bytes),
                 "return to synchronous rendering");
    engine_buffer_free(image,bytes);engine_close(e);return 1;
}
fn tracking(backend) {
    let e=fixture(96,80,4,backend);
    let mount=engine_group(e,0);
    let id=engine_add(e,mount,engine_box(e,330,330,330),engine_material(e,0xf2a463));
    engine_position(e,mount,7400,300,800);engine_position(e,id,1000,0,0);
    check_engine(engine_track(e,id,0,0,2000,1900000,5,12000) && engine_subject(e)==id &&
                 !engine_track(e,id,0,100000,2000,1900000,5,12000) &&
                 !engine_track(e,99,0,0,2000,1900000,5,12000) &&
                 !engine_track(e,id,0,0,2000,1900000,5,5) && engine_subject(e)==id,
                 "invalid tracking request preserves the subject");
    let out=engine_buffer(96*80*4);
    check_engine(engine_expose(e,out,3,12,0,20) && engine_subject(e)==id &&
                 load64(e+1024+88)==8400 && load8(out+(40*96+48)*4)>60,
                 "first shutter resolves and restores the tracked camera");
    engine_buffer_free(out,96*80*4);
    frame(e);check_engine(engine_pick(e,48,40)==id,"tracking centres the subject");
    engine_rotation(e,mount,0,0,90000);frame(e);
    check_engine(engine_pick(e,48,40)==id && pos(e,id,7400,1300,800) &&
                 load64(e+1024+88)==7400 && load64(e+1024+96)==1300,
                 "track a moving parent in the current frame");
    engine_track(e,id,0,0,2000,1900000,5,12000);frame(e);
    check_engine(!engine_stat(e,ENGINE_TESTED) && !engine_stat(e,ENGINE_DRAW_CALLS),
                 "identical subject and orbit reuse an idle frame");
    check_engine(engine_track(e,0,0,0,0,0,0,0) && !engine_subject(e),"release the subject");
    engine_position(e,mount,-5100,0,0);frame(e);
    check_engine(!engine_visible(e,id) && load64(e+1024+88)==7400,"released camera stays in place");
    check_engine(engine_track(e,id,0,0,2000,1900000,5,12000) &&
                 engine_camera(e,0,0,2000,0,0,0,1900000,5,12000) && !engine_subject(e),
                 "manual camera releases tracking");
    engine_track(e,id,23000,16000,2200,1900000,5,12000);frame(e);
    check_engine(engine_pick(e,48,40)==id && engine_remove(e,mount) && !engine_subject(e),
                 "subtree removal releases the subject");
    frame(e);check_engine(load64(e+1024+88)==-5100,"deletion freezes the latest resolved camera");
    engine_close(e);return 1;
}
fn visibility(backend) {
    let e=fixture(200,160,40,backend);
    let mesh=engine_box(e,100,100,100);let m=engine_material(e,0xf13326);
    let g=engine_group(e,0);engine_position(e,g,40000,0,0);let i=0;
    while i<24 {engine_add(e,g,mesh,m);i=i+1;}
    let front=engine_add(e,0,engine_box(e,2000,2000,2000),m);
    let back=engine_add(e,0,mesh,m);engine_position(e,back,0,0,-2000);
    let sphere=engine_sphere(e,120,32);let small=engine_add(e,0,sphere,m);
    engine_position(e,small,1700,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_GROUPS_CULLED)==1 && engine_stat(e,ENGINE_TESTED)==3,"skip invisible branch");
    check_engine(engine_stat(e,ENGINE_OCCLUDED)==1 && !engine_visible(e,back) &&
                 engine_pick(e,100,80)==front,"occlusion and triangle picking");
    check_engine(engine_visible(e,small) && engine_display_mesh(e,small)!=sphere &&
                 engine_stat(e,ENGINE_COARSE)==1,"projected display LOD");
    check_engine(!engine_lod(e,sphere,sphere,100) && !engine_lod(e,sphere,engine_box(e,1000,1000,1000),24),
                 "reject cycles and out-of-bounds proxies");
    engine_effects(e,ENGINE_OCCLUSION|ENGINE_SHADOW,128,1000);frame(e);
    check_engine(!engine_stat(e,ENGINE_TESTED) && !engine_visible(e,back) &&
                 engine_stat(e,ENGINE_INSTANCES)==27,"shadow tail includes offscreen and occluded meshes");
    engine_position(e,front,-5000,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_TESTED)==1 && engine_visible(e,back) && engine_pick(e,100,80)==back &&
                 engine_display_mesh(e,back)==mesh,"moving an occluder reveals a cached caster");
    engine_position(e,front,0,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_TESTED)==1 && !engine_visible(e,back),"restore occlusion with cached bounds");
    engine_flags(e,front,ENGINE_HIDDEN);frame(e);
    check_engine(!engine_stat(e,ENGINE_TESTED) && engine_visible(e,back),"hiding an occluder exposes the cached object");
    engine_flags(e,front,0);engine_effects(e,ENGINE_OCCLUSION,128,1000);frame(e);
    check_engine(!engine_visible(e,back) && engine_stat(e,ENGINE_OCCLUDED)==1,"unhide occluder");
    engine_flags(e,small,ENGINE_SELECTED);frame(e);
    check_engine(engine_display_mesh(e,small)==sphere && (engine_stat(e,ENGINE_PASSES)&16),"selection restores detail");
    engine_set_material(e,front,engine_surface(e,0xffffff,70,0,0,20));frame(e);
    check_engine(engine_visible(e,back) && !engine_stat(e,ENGINE_OCCLUDED),"transparent geometry cannot occlude");
    engine_flags(e,small,0);engine_limits(e,30000,6000,0,0);frame(e);
    check_engine(!engine_visible(e,back) && !engine_visible(e,small) && engine_visible(e,front),"size and distance culling");
    engine_flags(e,back,ENGINE_NO_CULL);frame(e);check_engine(engine_visible(e,back),"always-visible node");
    engine_position(e,g,-1500,0,0);engine_limits(e,0,0,0,0);frame(e);
    check_engine(!engine_stat(e,ENGINE_GROUPS_CULLED) && engine_stat(e,ENGINE_TESTED)==27,
                 "refit previously rejected group and refresh distance policy");
    engine_position(e,g,40000,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_GROUPS_CULLED)==1 && !engine_stat(e,ENGINE_TESTED),
                 "reject changed group without retesting siblings");
    engine_resize(e,210,160);frame(e);
    check_engine(engine_stat(e,ENGINE_TESTED)==3,"resize invalidates cached projections");
    engine_close(e);return 1;
}
fn report(e,name) {
    h_print(1,name);
    h_print(1,h_cat(" draws=",h_int(engine_stat(e,ENGINE_DRAW_CALLS))));
    h_print(1,h_cat(" transforms=",h_int(engine_stat(e,ENGINE_TRANSFORMS))));
    h_print(1,h_cat(" bounds=",h_int(engine_stat(e,ENGINE_BOUNDS))));
    h_print(1,h_cat(" tested=",h_int(engine_stat(e,ENGINE_TESTED))));
    h_print(1,h_cat(" packed=",h_int(engine_stat(e,ENGINE_PACKED_BYTES))));
    h_print(1,h_cat(" geometry=",h_int(engine_stat(e,ENGINE_GEOMETRY_BYTES))));
    h_print(1,h_cat(" upload=",h_int(engine_stat(e,ENGINE_UPLOAD_BYTES))));
    h_print(1,h_cat(" gpu=",h_int(engine_stat(e,ENGINE_GPU_BYTES))));
    h_print(1,h_cat(" plan_us=",h_int(engine_stat(e,ENGINE_PLAN_US))));
    h_print(1,h_cat3(" frame_us=",h_int(engine_stat(e,ENGINE_FRAME_US)),"\n"));return 1;
}
// Optional measurements. Drain the queue between frames only here, so
// the latency includes completion without changing application behaviour.
fn insert_time(values,i,value) {
    while i && load64(values+(i-1)*8)>value {
        store64(values+i*8,load64(values+(i-1)*8));i=i-1;
    }
    store64(values+i*8,value);return 1;
}
fn measure_frames(e,joint,parts) {
    if !benchmark_gpu || engine_backend(e)!=ENGINE_GL {return 1;}
    let values=engine_buffer(51*16);let plans=values+51*8;
    let moving=0;
    while moving<=1 {
        let i=0;
        while i<54 {
            if moving {engine_rotation(e,joint,0,0,i*1700);}
            let start=en_clock(e);
            h_assert(engine_render(e) && render_finish(load64(e+40),0),"complete timed frame");
            let elapsed=en_clock(e)-start;
            if i>=3 {
                insert_time(values,i-3,elapsed);insert_time(plans,i-3,engine_stat(e,ENGINE_PLAN_US));
                h_assert(engine_stat(e,ENGINE_UPLOAD_BYTES)==moving*parts*80 &&
                         engine_stat(e,ENGINE_TESTED)==moving*parts && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
                         "sparse updates throughout the measured sequence");
            }
            i=i+1;
        }
        h_print(1,h_cat("51 frames parts=",h_int(parts)));
        h_print(1,h_cat(" moving=",h_int(moving)));
        h_print(1,h_cat(" plan_median_us=",h_int(load64(plans+25*8))));
        h_print(1,h_cat(" complete_median_us=",h_int(load64(values+25*8))));
        h_print(1,h_cat3(" complete_p95_us=",h_int(load64(values+48*8)),"\n"));
        moving=moving+1;
    }
    engine_buffer_free(values,51*16);return 1;
}
fn instancing(backend) {
    let e=fixture(256,256,1024,backend);
    let cube=engine_box(e,58,58,70);let paint=engine_material(e,0xb7b9cd);
    let i=0;let joint=0;
    while i<1024 {
        let n=engine_add(e,0,cube,paint);
        engine_position(e,n,(i%32)*100-1550,i/32*100-1550,0);
        engine_tint(e,n,0x3591a1+i*713);
        if i==311 {joint=n;}
        i=i+1;
    }
    let gpu=backend==ENGINE_GL;
    frame(e);report(e,"cold     ");
    check_engine(engine_stat(e,ENGINE_VISIBLE)==1024 && engine_stat(e,ENGINE_DRAW_CALLS)==1+gpu,
                 "one instanced draw per pass, including independently tinted geometry");
    check_engine(engine_stat(e,ENGINE_GEOMETRY_BYTES)==gpu*36*32,"one immutable vertex upload");
    let first=engine_rgba(e);
    check_engine(first && engine_rgba(e)==first,"repeat the first readback");
    frame(e);report(e,"idle     ");
    check_engine(!engine_stat(e,ENGINE_UPLOAD_BYTES) && !engine_stat(e,ENGINE_TRANSFORMS),"zero stationary uploads");
    check_engine(!engine_stat(e,ENGINE_DRAW_CALLS) && !engine_stat(e,ENGINE_TRIANGLES) &&
                 engine_stat(e,ENGINE_BATCHES)==1+gpu,"idle renderer reuses completed pixels");
    check_engine(engine_rgba(e)==first && (!gpu || load64(e+7536)==load64(e+6888)),
                 "idle presentation keeps the readback cache");
    engine_rotation(e,joint,17000,6000,0);frame(e);report(e,"one joint");
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==1 && engine_stat(e,ENGINE_TESTED)==1 && engine_stat(e,ENGINE_PACKED_BYTES)==80 &&
        engine_stat(e,ENGINE_UPDATED_RANGES)==1 && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
        engine_stat(e,ENGINE_UPLOAD_BYTES)==80*gpu,"one changed instance only");
    engine_tint(e,joint,0xfeed82);frame(e);
    check_engine(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_TESTED) &&
                 engine_stat(e,ENGINE_PACKED_BYTES)==80,"tint reuses transforms and visibility");
    engine_set_material(e,joint,engine_pbr(e,0xeca831,960,270,120,0,0));frame(e);
    check_engine(!engine_stat(e,ENGINE_TESTED) && engine_stat(e,ENGINE_PACKED_BYTES)==80 &&
                 engine_stat(e,ENGINE_DRAW_CALLS)==1+gpu,"scalar finish keeps the batch");
    measure_frames(e,joint,1);
    engine_close(e);return 1;
}
// A bank of mechanical gauges. Each pointer and its enamel tip rotate
// about a shared pivot in front of one fixed dial.
fn articulated(backend) {
    let e=fixture(256,224,2048,backend);engine_effects(e,ENGINE_SHADOW,128,1000);
    let dial=engine_box(e,90,90,18);let needle=engine_box(e,44,9,8);let tip=engine_box(e,12,13,10);
    let face=engine_material(e,0x354351);let brass=engine_pbr(e,0xc18937,860,320,0,0,0);
    let red=engine_material(e,0xde3835);let joint=0;let marker=0;let i=0;
    while i<512 {
        let body=engine_add(e,0,dial,face);
        engine_position(e,body,i%32*130-2015,i/32*130-975,0);
        let pivot=engine_group(e,body);engine_position(e,pivot,0,0,28);
        let bar=engine_add(e,pivot,needle,brass);engine_position(e,bar,14,0,0);
        let dot=engine_add(e,pivot,tip,red);engine_position(e,dot,36,0,0);
        if i==239 {joint=pivot;marker=dot;}
        i=i+1;
    }
    let gpu=backend==ENGINE_GL;
    frame(e);report(e,"gauges   ");
    check_engine(engine_count(e)==2048 && engine_stat(e,ENGINE_VISIBLE)==1536 &&
                 engine_stat(e,ENGINE_DRAW_CALLS)==6+3*gpu && engine_stat(e,ENGINE_GEOMETRY_BYTES)==3456*gpu,
                 "three shared meshes per pass for 512 complete instruments");
    frame(e);report(e,"still    ");
    check_engine(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_BOUNDS) &&
                 !engine_stat(e,ENGINE_DRAW_CALLS) && !engine_stat(e,ENGINE_UPLOAD_BYTES),"stationary instrument bank");
    engine_rotation(e,joint,0,0,90000);frame(e);report(e,"one gauge");
    check_engine(pos(e,marker,-65,-29,28) && engine_stat(e,ENGINE_TRANSFORMS)==3 &&
                 engine_stat(e,ENGINE_BOUNDS)==5 && engine_stat(e,ENGINE_TESTED)==2 &&
                 engine_stat(e,ENGINE_SHADOW_UPDATES)==1,"one pivot, two moving parts and only their ancestors");
    check_engine(engine_stat(e,ENGINE_UPDATED_RANGES)==2 && engine_stat(e,ENGINE_PACKED_BYTES)==160 &&
                 engine_stat(e,ENGINE_UPLOAD_BYTES)==160*gpu && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
                 engine_stat(e,ENGINE_DRAW_CALLS)==6+3*gpu,"only the two moving records change on the device");
    measure_frames(e,joint,2);
    engine_close(e);return 1;
}
fn shutter_times() {
    let seen=engine_buffer(256*8);let samples=2;
    while samples<=256 {
        let i=0;let total=0;
        while i<samples {
            let dt=engine_shutter_offset(i,samples,2*samples);
            let slot=(dt+samples-1)/2;
            h_assert(slot>=0 && slot<samples && dt==2*slot+1-samples &&
                     load64(seen+slot*8)!=samples,"shutter strata overlap");
            store64(seen+slot*8,samples);total=total+dt;i=i+1;
        }
        h_assert(!total,"shutter must stay centred");samples=samples+1;
    }
    engine_buffer_free(seen,256*8);
    check_engine(!engine_shutter_offset(-1,4,50) && !engine_shutter_offset(1,1,50) &&
                 !engine_shutter_offset(17,8,50),"invalid shutter timing");
    return 1;
}
fn motion(backend) {
    let e=fixture(128,80,4,backend);
    engine_background(e,0);engine_effects(e,ENGINE_POST,0,1000);
    let mesh=engine_box(e,840,840,90);let material=engine_pbr(e,0xff2808,0,500,0,1000,0);
    let n=engine_add(e,0,mesh,material);
    let bytes=128*80*4;let out=engine_buffer(bytes);let still=engine_buffer(bytes);
    let a=(40*128+47)*4;let b=(40*128+81)*4;
    engine_position(e,n,-1120,0,0);
    check_engine(!engine_shutter_sample(e,out,1,2,0,0,0),"reject out-of-order shutter");
    check_engine(engine_shutter_sample(e,out,0,2,0,0,0) && !load64(out+a) &&
                 !engine_stat(e,ENGINE_SAMPLES) && !engine_rgba(e),"no incomplete image");
    engine_position(e,n,1120,0,0);
    check_engine(engine_shutter_sample(e,out,1,2,0,0,0) && load8(out+a)>80 && load8(out+b)>80 &&
                 load8(out+(40*128+64)*4)<40 && engine_stat(e,ENGINE_SAMPLES)==2 &&
                 engine_stat(e,ENGINE_LINEAR_SAMPLES)==2*(backend==ENGINE_GL) &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES),"lit contributions of both poses");
    check_engine(engine_expose(e,still,3,15,0,25) && load8(still+a)<40 && load8(still+b)>load8(out+b),
                 "still begins with an empty accumulator");
    let i=0;
    while i<3 {check_engine(engine_shutter_sample(e,out,i,3,15,0,25),"static pose sampling");i=i+1;}
    check_engine(en_equal(out,still,bytes),"moving and still exposures agree for identical poses");
    check_engine(engine_shutter_sample(e,0,0,2,0,0,0) && engine_shutter_cancel(e) &&
                 !engine_shutter_sample(e,out,1,2,0,0,0),"cancel clears an exposure");
    check_engine(engine_shutter_sample(e,0,0,2,0,0,0) && engine_render(e) &&
                 !engine_shutter_sample(e,out,1,2,0,0,0),"presentation interrupts an exposure");
    check_engine(engine_shutter_sample(e,0,0,2,0,0,0) && engine_resize(e,80,128) &&
                 !engine_shutter_sample(e,out,1,2,0,0,0),"incompatible viewport interrupts exposure");
    engine_buffer_free(still,bytes);engine_buffer_free(out,bytes);engine_close(e);return 1;
}
fn layers(backend) {
    let e=fixture(129,97,32,backend);
    let p=alloc(16);store64(p,0xffeeeeeeffeeeeee);store64(p+8,load64(p));
    let tex=engine_texture(e,p,2,2);
    check_engine(tex && tex==engine_texture(e,p,2,2) && !engine_texture(e,p,-1,0),"independent texture storage");
    let plane=engine_plane(e,11000,10000,4,4);
    let base=engine_add(e,0,plane,engine_pbr(e,0x384766,90,420,150,0,tex));
    engine_position(e,base,0,-810,0);engine_flags(e,base,ENGINE_NO_SHADOW);
    let sphere=engine_sphere(e,760,24);
    let ball=engine_add(e,0,sphere,engine_pbr(e,0xff7330,370,230,660,0,0));
    let glass=engine_glass(e,0xaaeaff,1500,100,380);
    let pane=engine_add(e,0,engine_sphere(e,230,20),glass);engine_position(e,pane,1120,0,0);
    check_engine(engine_reflector(e,base,0,300) && engine_effects(e,15,192,1000) &&
                 engine_camera(e,0,1800,5000,0,0,0,2100000,40,30000) && engine_studio(e),"studio setup");
    engine_flags(e,ball,ENGINE_SELECTED);frame(e);
    let mask=95;if backend==ENGINE_GL {mask=mask|128;}
    check_engine(engine_stat(e,ENGINE_PASSES)==mask && engine_pick(e,64,48)==ball,"graph schedules required passes");
    let sample=pixel(e,64,48);
    check_engine(load8(sample)>load8(sample+2)+15 && load8(sample+3)==255,"centre has visible lit geometry");
    let before=alloc(129*97*4);en_copy(before,engine_rgba(e),129*97*4);
    frame(e);
    check_engine(engine_stat(e,ENGINE_PASSES)==94 && !engine_stat(e,ENGINE_UPLOAD_BYTES) &&
                 en_equal(before,engine_rgba(e),129*97*4),"idle colour and shadow reuse");
    engine_flags(e,ball,0);engine_flags(e,pane,ENGINE_OVERLAY);frame(e);
    check_engine(!engine_stat(e,ENGINE_SHADOW_UPDATES) || !(engine_stat(e,ENGINE_PASSES)&8),"overlay skips glass snapshot");
    check_engine((engine_stat(e,ENGINE_PASSES)&32) && !(engine_stat(e,ENGINE_PASSES)&24),"optional passes removed");
    engine_flags(e,pane,0);engine_position(e,ball,230,0,0);frame(e);
    check_engine(engine_stat(e,ENGINE_SHADOW_UPDATES)==1 && !engine_stat(e,ENGINE_GEOMETRY_BYTES),"pose refreshes depth only");
    let valid=engine_pick(e,64,48);
    let state=alloc(296);en_copy(state,e+1024,296);
    check_engine(engine_expose(e,before,3,20,0,25) && en_equal(e+1024,state,296) && !engine_rgba(e),"exposure restores camera");
    let mid=before+(48*129+64)*4;
    check_engine(load8(mid)>load8(mid+2)+15 && load8(mid+3)==255 &&
                 engine_stat(e,ENGINE_LINEAR_SAMPLES)==3*(backend==ENGINE_GL) &&
                 engine_stat(e,ENGINE_SAMPLES)==3 && engine_stat(e,ENGINE_EXPOSURE_US)>0,
                 "resolved exposure contains lit geometry and counts complete shutter");
    frame(e);check_engine(valid && engine_pick(e,64,48)==valid,"picking after exposure");
    if backend==ENGINE_GL {
        let budget=engine_stat(e,ENGINE_GPU_BYTES);
        engine_limits(e,500,0,budget,60);
        check_engine(engine_expose(e,before,3,20,0,25) && !engine_stat(e,ENGINE_LINEAR_SAMPLES) &&
                     engine_stat(e,ENGINE_GPU_BYTES)<=budget && load8(mid)>load8(mid+2)+15,
                     "bounded exposure uses ordinary readbacks when the sum target will not fit");
        engine_limits(e,500,0,0,60);
    }
    check_engine(engine_resize(e,96,96) && !engine_resize(e,0,5) && engine_width(e)==96 && !engine_rgba(e),"target resize");
    frame(e);check_engine(engine_pick(e,48,48)==ball &&
        (backend!=ENGINE_SOFTWARE || engine_stat(e,ENGINE_SHADOW_UPDATES)),"resized view and shadow storage");
    check_engine(engine_recover(e) && engine_backend(e)==backend,"device recovery");frame(e);
    check_engine(engine_pick(e,48,48)==ball && engine_stat(e,ENGINE_TRANSFORMS)==0,"scene survives recovery");
    engine_close(e);return 1;
}
fn clipping(backend) {
    let e=fixture(80,80,8,backend);let v=alloc(96);
    engine_vertex(v,0,-1500,-1200,-1300,0,0,1000,0,0);
    engine_vertex(v,1,1500,-1200,-1300,0,0,1000,1000,0);
    engine_vertex(v,2,0,1200,400,0,0,1000,500,1000);
    let mesh=engine_mesh(e,v,3);let mat=engine_surface(e,0xff1010,255,0,1000,0);
    let object=engine_add(e,0,mesh,mat);
    check_engine(object && engine_camera(e,0,0,0,0,0,-1000,2000000,150,3000),"near plane crossing geometry");
    frame(e);
    check_engine(engine_pick(e,40,40)==object && load8(pixel(e,40,40))>150,"clip before division");
    check_engine(!engine_pick(e,-1,0) && !engine_pick(e,80,79),"pick bounds");
    store8(v+3,127);store8(v+2,255);check_engine(!engine_mesh(e,v,3),"nonfinite vertex rejected");
    engine_remove(e,object);frame(e);
    check_engine(!engine_pick(e,40,40) && !engine_stat(e,ENGINE_DRAW_CALLS) &&
                 load8(pixel(e,40,40))==16,"clear empty scene");
    engine_close(e);return 1;
}
fn mapped_surfaces(backend) {
    let e=fixture(128,96,12,backend);
    let bytes=engine_buffer(16);store64(bytes,0xffffffff00ffffff);
    let base=engine_texture(e,bytes,2,1);
    store64(bytes,0xffff8080);let normal=engine_texture(e,bytes,1,1);
    store64(bytes,0xffd0baff);let orm=engine_texture(e,bytes,1,1);
    engine_buffer_free(bytes,16);
    let solid=engine_pbr(e,0xff2411,10,500,0,800,base);
    let mapped=engine_maps(e,solid,normal,orm);let mask=engine_cutout(e,mapped,128);
    let plane=engine_plane(e,4600,3200,2,2);
    check_engine(mask && mapped!=solid && mapped==engine_maps(e,solid,normal,orm) &&
                 engine_maps(e,mapped,0,0)==solid && !engine_maps(e,solid,999,0) &&
                 engine_wrap(e,mapped,0,0)==mapped && !engine_wrap(e,solid,1,3),"shared immutable material variants");
    let red=engine_add(e,0,plane,mask);engine_rotation(e,red,90000,0,0);
    let blue=engine_add(e,0,plane,engine_surface(e,0x1848ff,255,0,1000,0));
    engine_rotation(e,blue,90000,0,0);engine_position(e,blue,0,0,-200);
    engine_effects(e,ENGINE_DEPTH|ENGINE_SHADOW,128,1000);frame(e);
    check_engine(engine_pick(e,38,48)==blue && engine_pick(e,90,48)==red &&
                 load8(pixel(e,38,48)+2)>150 && load8(pixel(e,90,48))>150,
                 "cutout holes in prepass, colour and picking");
    check_engine(engine_focus_at(e,38,48)==5200 && engine_focus_at(e,90,48)==5000 &&
                 engine_focus_at(e,100,36)==5000 && !engine_focus_at(e,0,0),
                 "lens focus follows cutouts and off-axis depth");
    check_engine(engine_stat(e,ENGINE_PASSES)==7 && engine_stat(e,ENGINE_BATCHES)==6 &&
                 engine_stat(e,ENGINE_TEXTURE_BYTES)==16*(backend==ENGINE_GL),"masked shadow pass and three texture bindings");
    engine_set_material(e,red,engine_cutout(e,mapped,-1));frame(e);
    check_engine(engine_pick(e,38,48)==blue && engine_pick(e,90,48)==red &&
                 (engine_stat(e,ENGINE_PASSES)&8) && !engine_stat(e,ENGINE_TEXTURE_BYTES),"texture alpha blends and picks");
    engine_effects(e,0,0,1000);
    let alt=engine_maps(e,engine_pbr(e,0x3388ff,400,320,240,0,base),normal,orm);
    engine_set_material(e,red,mapped);engine_set_material(e,blue,alt);frame(e);
    check_engine(engine_stat(e,ENGINE_BATCHES)==1,"one texture set batches different PBR factors");
    engine_set_material(e,blue,solid);frame(e);
    check_engine(engine_stat(e,ENGINE_BATCHES)==2,"distinct texture sets split a draw");
    let cyan=engine_surface(e,0x007fff,150,0,1000,0);
    let orange=engine_surface(e,0xff4000,150,0,1000,0);
    engine_set_material(e,blue,cyan);engine_set_material(e,red,orange);frame(e);
    let first=load8(pixel(e,64,48));engine_position(e,red,0,0,-500);frame(e);
    check_engine(first>load8(pixel(e,64,48))+30 && engine_pick(e,64,48)==blue &&
                 engine_stat(e,ENGINE_BATCHES)==1,"alpha sorting within an instanced draw");
    engine_close(e);return 1;
}
fn studio_backdrop(backend) {
    let e=fixture(128,96,4,backend);
    check_engine(!engine_backdrop(e,0,1) && !engine_backdrop(e,1000,0) &&
                 !engine_backdrop(e,1000,1000) && !engine_backdrop(e,10000001,1) &&
                 !engine_backdrop_strip(e,0,300,60),"invalid studio dimensions and mesh");
    let wall=engine_backdrop(e,1000,200);
    let strip=engine_backdrop_strip(e,wall,300,60);
    check_engine(wall && strip && wall==engine_backdrop(e,1000,200) &&
                 strip==engine_backdrop_strip(e,wall,300,60) && !engine_backdrop_strip(e,wall,0,60),
                 "shared studio geometry");
    let base=engine_add(e,0,wall,engine_pbr(e,0,0,80,0,0,0));
    let bar=engine_add(e,0,strip,engine_pbr(e,0xff2200,0,800,0,3000,0));
    engine_position(e,bar,0,0,-900);
    engine_sun(e,0,1,0,0,0);
    // Neither side ray intersects a flat back wall.
    let side= -1;
    while side<=1 {
        engine_camera(e,0,600,0,side*1000,600,0,2400000,40,10000);frame(e);
        check_engine(engine_pick(e,64,48)==base,"studio wraps around the sides");
        side=side+2;
    }
    engine_camera(e,0,3000,0,0,3000,-1000,2400000,40,10000);frame(e);
    check_engine(engine_pick(e,64,48)==bar,"strip reaches the upper wall");
    if backend==ENGINE_GL {
        // The centre ray reflects into the strip well above the camera's
        // direct field of view. A short strip would leave a black floor.
        engine_effects(e,ENGINE_POST,0,1000);engine_reflector(e,base,0,1000);
        engine_camera(e,0,3000,1000,0,0,0,2400000,40,10000);frame(e);
        check_engine(engine_pick(e,64,48)==base && load8(pixel(e,64,48))>100,"steep studio reflection");
        frame(e);
        check_engine(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_UPLOAD_BYTES),"idle studio");
        engine_position(e,bar,600,0,-900);frame(e);
        check_engine(load8(pixel(e,64,48))<32 && engine_stat(e,ENGINE_TRANSFORMS)==1 &&
                     engine_stat(e,ENGINE_PACKED_BYTES)==80,"moving strip updates only one instance");
    }
    engine_close(e);return 1;
}
fn adaptive_mirror() {
    let e=fixture(128,96,4,ENGINE_GL);
    engine_effects(e,ENGINE_POST,0,1000);engine_sun(e,0,1,0,0,0);
    let floor=engine_add(e,0,engine_plane(e,12000,12000,2,2),engine_pbr(e,0,0,80,0,0,0));
    let box=engine_add(e,0,engine_box(e,500,500,500),engine_pbr(e,0xff2200,0,800,0,3000,0));
    engine_position(e,box,0,800,0);engine_reflector(e,floor,0,1000);
    engine_camera(e,0,1800,4200,0,0,0,2400000,40,25000);
    engine_profile(e,ENGINE_ADAPTIVE,1000000);frame(e);
    let mirror=1<<ENGINE_REFLECTION_PASS;let post=1<<ENGINE_POST_PASS;
    check_engine((engine_stat(e,ENGINE_PASSES)&mirror) && load8(pixel(e,64,65))>100,"full mirror");
    engine_interacting(e,1);frame(e);
    check_engine(engine_quality(e)==ENGINE_BALANCED && (engine_stat(e,ENGINE_PASSES)&post) &&
                 !engine_stat(e,ENGINE_DRAW_CALLS) && load8(pixel(e,64,65))>100,
                 "starting a drag keeps post and reuses the mirror");
    engine_camera(e,0,1800,4200,1000,0,0,2400000,40,25000);frame(e);
    // Bloom spills into adjacent pixels. Check the reflected highlight's
    // contrast against its old position with the display curve enabled.
    check_engine((engine_stat(e,ENGINE_PASSES)&(mirror|post))==(mirror|post) &&
                 load8(pixel(e,40,65))>load8(pixel(e,64,65))+100 && !engine_stat(e,ENGINE_TRANSFORMS),
                 "camera motion updates the reflected image");
    frame(e);check_engine(!engine_stat(e,ENGINE_DRAW_CALLS) && !engine_stat(e,ENGINE_PACKED_BYTES),
                          "stationary drag reuses the mirror");
    engine_position(e,box,1000,800,0);frame(e);
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==1 && engine_stat(e,ENGINE_PACKED_BYTES)==80 &&
                 load8(pixel(e,64,65))>load8(pixel(e,40,65))+100,"one moving box updates its mirror");
    engine_position(e,box,0,800,0);frame(e);
    engine_profile(e,ENGINE_BALANCED,1000000);frame(e);
    check_engine(load8(pixel(e,40,65))<10,"fixed balanced policy still disables the mirror");
    engine_profile(e,ENGINE_ADAPTIVE,1000000);engine_interacting(e,1);
    let i=0;while i<3 {engine_timing(e,1500000);i=i+1;}frame(e);
    check_engine(engine_quality(e)==ENGINE_FAST && (engine_stat(e,ENGINE_PASSES)&(mirror|post))==(mirror|post) &&
                 load8(pixel(e,40,65))>100,"slow frames keep reflections and post");
    engine_limits(e,0,0,120000,0);frame(e);
    check_engine(engine_stat(e,ENGINE_GPU_BYTES)<=120000 && engine_stat(e,ENGINE_BUDGET_STEPS) &&
                 !(engine_stat(e,ENGINE_PASSES)&mirror) && load8(pixel(e,40,65))<10,
                 "memory pressure can drop the mirror after a timing reduction");
    engine_limits(e,0,0,0,0);engine_interacting(e,0);frame(e);
    check_engine(engine_quality(e)==ENGINE_FULL && load8(pixel(e,40,65))>100,"release restores the full mirror");
    engine_close(e);return 1;
}
fn independent_devices() {
    let a=fixture(48,36,4,ENGINE_GL);let b=fixture(48,36,4,ENGINE_GL);
    engine_background(a,0xff2200);engine_background(b,0x3377ee);frame(a);frame(b);
    check_engine(load8(pixel(a,0,0))==255 && load8(pixel(b,0,0))==51,"independent EGL images");
    // Both failed selection and closing a sibling must preserve the display.
    let unsupported=gui_gl_open_headless(8,8,9,9);
    if unsupported {gui_close(unsupported);}
    engine_background(b,0x44ffee);frame(b);
    check_engine(load8(pixel(b,0,0))==68,"survive a failed headless device probe");
    engine_close(a);
    engine_background(b,0x771133);frame(b);
    check_engine(load8(pixel(b,0,0))==119,"sibling close preserves the remaining device");
    let other=gui_gl_open_headless(8,8,4,5);
    check_engine(other && render_live(load64(b+40)) && gui_close(other),"release non-current EGL window");
    engine_background(b,0x1199ee);frame(b);
    check_engine(load8(pixel(b,0,0))==17,"non-current close keeps live context bound");
    engine_close(b);return 1;
}
fn window_scene(backend) {
    let e=engine_open("Retained renderer test",128,96,8,backend);
    check_engine(e && engine_window(e) && engine_update(e),"open interactive engine");
    check_engine(engine_photo_samples(e)==4+12*(backend==ENGINE_GL),"device-aware interactive exposure");
    let id=engine_add(e,0,engine_box(e,1500,1500,180),engine_material(e,0x37ed91));
    frame(e);
    check_engine(id && engine_pick(e,engine_width(e)/2,engine_height(e)/2)==id &&
                 engine_rgba(e),"window presentation and readback");
    let w=engine_window(e);
    let size_out=engine_buffer(16);
    check_engine(gui_resize(w,160,100) && engine_update(e) && gui_window_pixel_size(w,size_out) &&
                 engine_width(e)==load64(size_out) && engine_height(e)==load64(size_out+8),
                 "fit a resized window before presenting the new backbuffer");
    engine_buffer_free(size_out,16);
    frame(e);frame(e);
    check_engine(!engine_stat(e,ENGINE_DRAW_CALLS) && engine_width(e)==gui_pixel_width(w) &&
                 engine_height(e)==gui_pixel_height(w),"window redraw reuses the fitted image");
    let cx=engine_width(e)/2;let cy=engine_height(e)/2;let focus=engine_focus_at(e,cx,cy);
    let size=engine_width(e)*engine_height(e)*4;let image=engine_buffer(size);
    check_engine(focus==4910 && engine_shutter_sample(e,0,0,2,20,focus,40) &&
                 engine_update(e) && engine_shutter_sample(e,image,1,2,20,focus,40) &&
                 load8(image+4*(cy*engine_width(e)+cx)+1)>load8(image+1),
                 "resolve a focused photo across window event polls");
    engine_buffer_free(image,size);
    let ev=engine_buffer(128);
    en_vec(ev,GUI_CLOSE,w+1,0);
    check_engine(!engine_event(e,ev) && engine_running(e),"a different window cannot close this engine");
    let f=engine_fps_create(e);let player=engine_group(e,0);
    check_engine(engine_fps_attach(f,player,1650) && engine_fps_controls(f,1),"enable first-person window input");
    en_vec(ev,GUI_MOUSE_DOWN,w,0);store64(ev+56,1);gui_event_enqueue(ev);
    en_vec(ev,GUI_MOUSE_MOVE,w,0);store64(ev+40,40);store64(ev+48,-20);gui_event_enqueue(ev);
    en_vec(ev,GUI_KEY_DOWN,w,26);gui_event_enqueue(ev);
    check_engine(engine_fps_update(f) && engine_fps_held(f)==1 && engine_fps_moving(f) &&
                 engine_fps_yaw(f)==4800 && engine_fps_pitch(f)==2400,
                 "coalesce native mouse input and pass movement keys to the mounted player");
    frame(e);check_engine(fps_xyz(engine_fps_eye(f),0,1650,0),"native input respects game-owned motion");
    en_vec(ev,GUI_FOCUS,w,0);gui_event_enqueue(ev);
    check_engine(engine_fps_update(f) && !engine_fps_held(f) && !engine_fps_moving(f) &&
                 !load64(e+216),"blur releases native controls and resumes refinement");
    // Replay both capture paths with no button held. An unfocused
    // window and the boundary crossings must not rotate the player.
    en_vec(ev,GUI_MOUSE_MOVE,w,0);en_vec(ev+24,10,10,40);store64(ev+48,-20);
    check_engine(engine_event(e,ev) && engine_fps_sample(f) && !engine_fps_moving(f),
                 "ignore unbuttoned motion while waiting for focus");
    store64(f+152,3);engine_event(e,ev);
    en_vec(ev+24,19,15,9);store64(ev+48,5);engine_event(e,ev);
    en_vec(ev+24,-1,-1,-20);store64(ev+48,-16);engine_event(e,ev);
    en_vec(ev+24,23,12,24);store64(ev+48,13);engine_event(e,ev);
    check_engine(engine_fps_sample(f) && engine_fps_yaw(f)==5880 && engine_fps_pitch(f)==1800,
                 "free look without capture rebases on pointer entry");
    store64(f+152,2);en_vec(ev+24,23,12,-9);store64(ev+48,-5);
    check_engine(engine_event(e,ev) && engine_fps_sample(f) && engine_fps_yaw(f)==4800 &&
                 engine_fps_pitch(f)==2400,"relative motion turns the camera without a button");
    store64(f+152,1);
    check_engine(engine_recover(e) && engine_fps_sample(f) && engine_fps_subject(f)==player &&
                 engine_fps_controls(f,0),"recover a window with first-person controls and the same player");
    w=engine_window(e);
    en_vec(ev,GUI_KEY_DOWN,w,GUI_KEY_ESCAPE);
    check_engine(gui_event_enqueue(ev) && !engine_update(e) && !engine_running(e),"Escape closes the active scene");
    engine_buffer_free(ev,128);engine_close(e);return 1;
}
fn memory_policy() {
    let e=fixture(96,96,8,ENGINE_GL);
    let id=engine_add(e,0,engine_box(e,230,230,230),engine_material(e,0x55cc10));frame(e);
    engine_limits(e,0,0,8,2);
    check_engine(!engine_render(e) && !engine_rgba(e) && engine_backend(e)==ENGINE_GL,"strict budget failure");
    engine_limits(e,0,0,2000000,0);frame(e);
    check_engine(!engine_stat(e,ENGINE_GEOMETRY_BYTES),"strict retry preserves resident assets");
    engine_flags(e,id,ENGINE_HIDDEN);frame(e);
    check_engine(engine_stat(e,ENGINE_RETIRED)==1,"unreferenced GPU buffer retired");
    engine_flags(e,id,0);frame(e);
    check_engine(engine_stat(e,ENGINE_GEOMETRY_BYTES)==1152,"cold geometry recreated");
    check_engine(gui_close(render_window(load64(e+40))) && !engine_render(e) && !engine_rgba(e),
                 "externally lost GL context fails cleanly");
    check_engine(engine_recover(e),"reopen strict device after actual context loss");frame(e);
    check_engine(engine_stat(e,ENGINE_GEOMETRY_BYTES)==1152 && engine_pick(e,48,48)==id &&
                 load8(pixel(e,48,48)+1)>load8(pixel(e,48,48)),"recovered scene reuploads and draws");
    engine_profile(e,ENGINE_ADAPTIVE,1000000);
    engine_effects(e,ENGINE_POST|ENGINE_SHADOW,256,1000);
    engine_limits(e,0,0,225000,0);engine_rotation(e,id,1000,2000,3000);frame(e);
    check_engine(engine_quality(e)==ENGINE_BALANCED && engine_stat(e,ENGINE_BUDGET_STEPS)==1 &&
                 engine_stat(e,ENGINE_GPU_BYTES)<=225000 && engine_stat(e,ENGINE_TRANSFORMS)==1 &&
                 engine_stat(e,ENGINE_SHADOW_UPDATES)==1 && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
                 "budget retries on same device with half-size shadows and no duplicate geometry");
    let i=0;while i<9 {frame(e);i=i+1;}
    check_engine(engine_quality(e)==ENGINE_BALANCED && !engine_stat(e,ENGINE_BUDGET_STEPS) &&
                 !engine_stat(e,ENGINE_UPLOAD_BYTES),"idle frames respect the memory ceiling");
    engine_limits(e,0,0,100000,0);frame(e);
    check_engine(engine_quality(e)==ENGINE_FAST && engine_stat(e,ENGINE_BUDGET_STEPS)==2 &&
                 engine_stat(e,ENGINE_GPU_BYTES)<=100000 && !(engine_stat(e,ENGINE_PASSES)&65),
                 "second memory step disables optional targets");
    engine_limits(e,0,0,2000000,0);frame(e);
    check_engine(engine_quality(e)==ENGINE_FULL && (engine_stat(e,ENGINE_PASSES)&65)==65,
                 "raising budget restores post and shadows");
    // The small box is above the full-detail size threshold and below
    // the memory-limited one. A rejected plan must leave no visible slots.
    let detail=engine_add(e,0,engine_box(e,40,40,40),engine_material(e,0xcc5500));
    engine_position(e,detail,280,0,0);engine_limits(e,1000,0,0,0);frame(e);
    check_engine(engine_visible(e,detail) && engine_stat(e,ENGINE_VISIBLE)==2 &&
                 engine_quality(e)==ENGINE_FULL,"detail visible at full quality");
    // Two objects require the world shadow volume. A lone box can
    // render at full quality under the very same byte limit.
    engine_limits(e,1000,0,900000,0);frame(e);
    check_engine(!engine_visible(e,detail) && engine_stat(e,ENGINE_VISIBLE)==1 &&
                 engine_stat(e,ENGINE_BUDGET_STEPS)==1,"budget retry replaces the visibility list");
    engine_flags(e,id,ENGINE_HIDDEN);frame(e);
    check_engine(engine_visible(e,detail) && !engine_visible(e,id) && engine_stat(e,ENGINE_VISIBLE)==1 &&
                 !engine_stat(e,ENGINE_BUDGET_STEPS),"a smaller working set restores detail in the same frame");
    engine_close(e);
    e=engine_open_with_kernels(0,64,64,4,ENGINE_AUTO,0);check_engine(e,"auto open");
    engine_limits(e,0,0,1,0);frame(e);
    check_engine(engine_backend(e)==ENGINE_SOFTWARE && engine_stat(e,ENGINE_FALLBACKS)==1,"budget selects software");
    engine_close(e);return 1;
}
fn policies() {
    let e=fixture(96,96,32,ENGINE_SOFTWARE);
    let view=alloc(296);
    store64(view+216,8192);store64(view+224,10000000);
    check_engine(en_project_coord(view,0,1250000000,500000000)==102400 &&
                 en_project_coord(view,0,-1250000000,500000000)== -102400,
                 "large padded lens projections retain the correct sign");
    check_engine(engine_resize(e,1920,1200) && engine_width(e)==1920 && engine_height(e)==1200,
                 "exact offscreen dimensions");
    check_engine(engine_fit(e,1920,1200) && engine_width(e)==480 && engine_height(e)==300 &&
                 engine_fit(e,1920,1200) && engine_width(e)==480,"stable software preview budget");
    check_engine(engine_resize(e,96,96) && !engine_fit(e,0,96),"return to exact viewport");
    let box=engine_box(e,2200,2200,200);let m=engine_material(e,0xc0ad32);let id=engine_add(e,0,box,m);
    engine_profile(e,ENGINE_ADAPTIVE,10000);frame(e);
    engine_timing(e,20000);engine_timing(e,20000);engine_timing(e,20000);
    check_engine(engine_pick(e,48,48)==id,"timing decisions preserve pick frame");frame(e);
    check_engine(engine_quality(e)==1,"reduce quality after sustained load");
    engine_interacting(e,1);engine_interacting(e,0);frame(e);
    check_engine(engine_quality(e)==2,"restore after interaction");
    engine_profile(e,ENGINE_FULL,16667);
    check_engine(engine_orbit_camera(e,0,0,0,0,0,5000,1900000,10,100000) &&
                 load64(e+1024+80)==5000 && !engine_orbit_camera(e,0,0,0,0,90001,5000,1900000,10,100000),
                 "Y-up orbit defaults to the positive Z axis and checks pitch");
    check_engine(engine_orbit_camera(e,0,0,0,35000,25000,4300,1900000,10,100000),"angled orbit");
    frame(e);check_engine(engine_pick(e,48,48)==id && engine_stat(e,ENGINE_TESTED)==1,"orbit invalidates projections");
    check_engine(engine_camera(e,0,4000,0,0,0,0,1800000,1,10000),"overhead camera");
    frame(e);check_engine(engine_pick(e,48,48)==id,"overhead view picking");
    let v=alloc(512);en_copy(v,e+1024,296);store64(v+224,10000001);
    check_engine(!engine_view(e,v) && !engine_camera(e,0,0,0,0,0,0,1000000,1,10000),"reject invalid projection");
    en_copy(v,e+1024,296);store64(v+136,9223372036854775807);
    check_engine(!engine_view(e,v) && !engine_ortho(e,0,0,0,0,0,-9223372036854775807,100,100),
                 "reject malformed basis and unbounded orthographic direction");
    check_engine(engine_camera(e,5,5,5,4,4,4,1000000,1,10000) &&
                 engine_resize(e,80,40) && engine_resize(e,96,96),"preserve close camera through resize");
    check_engine(engine_ortho(e,0,0,0,0,0,-1000,3000,6000),"orthographic camera");
    frame(e);check_engine(engine_pick(e,48,48)==id,"orthographic picking");
    engine_resize(e,128,64);frame(e);
    check_engine(engine_pick(e,64,32)==id && engine_pick(e,84,32)==0,"preserve scale on ortho resize");
    let model=engine_load_model(e,0,"tests/assets/fixtures/concave.obj");
    check_engine(model && engine_count(e)==4,"OBJ snapshot groups two materials");
    check_engine(engine_load_model(e,0,"tests/assets/fixtures/panel.gltf") &&
                 engine_load_mesh(e,"tests/assets/fixtures/concave.obj") &&
                 !engine_load_mesh(e,"tests/assets/fixtures/absent.glb"),"textured glTF and mesh loader");
    frame(e);engine_close(e);return 1;
}
fn light_changes(backend) {
    let e=fixture(96,80,12,backend);
    engine_sun(e,0,0,1,40,90);
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,96,1000);
    frame(e);
    let clear=pixel(e,48,40);
    check_engine(load8(clear+3)==255 && load8(clear+2)>load8(clear) &&
                 engine_stat(e,ENGINE_PASSES)==64,"empty post-processed background");
    let id=engine_add(e,0,engine_box(e,2000,2000,300),engine_pbr(e,0xb0b0b0,0,620,0,0,0));
    frame(e);let initial=load8(pixel(e,48,40));
    check_engine(id && engine_emitter(e,3,0,0,2000,0xff4020,5000,350,400) &&
                 !engine_emitter(e,4,0,0,2000,0xffffff,5000,50,1000) &&
                 !engine_emitter(e,0,0,0,2000,0xffffff,40,50,1000),"finite light slots and bounds");
    frame(e);let lit=pixel(e,48,40);
    check_engine(load8(lit)>initial+15 && load8(lit)>load8(lit+2)+15 &&
        !engine_stat(e,ENGINE_SHADOW_UPDATES) && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
        !engine_stat(e,ENGINE_TRANSFORMS) && engine_stat(e,ENGINE_UPLOAD_BYTES)==128*(backend==ENGINE_GL),
        "light changes only upload the shared light block");
    engine_emitter(e,3,0,0,2000,0xff4020,5000,350,400);frame(e);
    check_engine(!engine_stat(e,ENGINE_UPLOAD_BYTES),"identical light update");
    engine_emitter(e,3,0,0,0,0,0,0,0);frame(e);
    check_engine(load8(pixel(e,48,40))==initial,"removing a light restores original radiance");
    check_engine(engine_softbox(e,3,0,0,2000,0,0,0,2400,220,0,0xff4020,5000,350) &&
                 !engine_softbox(e,3,0,0,2000,0,0,2000,2400,220,0,0xff4020,5000,350) &&
                 !engine_softbox(e,3,0,0,2000,0,0,0,0,220,0,0xff4020,5000,350) &&
                 !engine_softbox(e,5,0,0,2000,0,0,0,2400,220,0,0xff4020,5000,350),
                 "softbox target, dimensions and slot bounds");
    frame(e);
    check_engine(load8(pixel(e,48,40))>initial+20 && !engine_stat(e,ENGINE_TRANSFORMS) &&
                 engine_stat(e,ENGINE_UPLOAD_BYTES)==256*(backend==ENGINE_GL),
                 "front of panel lights a diffuse surface with one uniform upload");
    engine_softbox(e,3,0,0,2000,0,0,0,2400,220,360000,0xff4020,5000,350);frame(e);
    check_engine(!engine_stat(e,ENGINE_DRAW_CALLS),"identical area light caches the image");
    engine_softbox(e,3,0,0,2000,0,0,3000,2400,220,0,0xff4020,5000,350);frame(e);
    check_engine(load8(pixel(e,48,40))==initial,"one-sided panel rejects back emission");
    engine_emitter(e,3,0,0,2000,0xff4020,5000,655,350);frame(e);
    check_engine(load8(pixel(e,48,40))>initial+20 && !load64(e+6936),
                 "replacing a panel with an equally sized sphere clears the shape");
    if backend==ENGINE_GL {
        engine_sun(e,0,0,1,0,0);
        engine_set_material(e,id,engine_pbr(e,0xffffff,1000,115,0,0,0));
        engine_effects(e,0,0,1000);
        engine_softbox(e,3,0,0,2000,0,0,0,2400,220,0,0xffffff,5000,90);frame(e);
        let along=load8(pixel(e,56,40));let across=load8(pixel(e,48,48));
        engine_softbox(e,3,0,0,2000,0,0,0,2400,220,90000,0xffffff,5000,90);frame(e);
        check_engine(along>across+100 && load8(pixel(e,48,48))>load8(pixel(e,56,40))+100,
                     "roll rotates the rectangular highlight on a polished surface");
    }
    engine_close(e);return 1;
}
fn software_fast_path() {
    check_engine(fixed3_root(-1)==0 && fixed3_root(0)==0 && fixed3_root(1)==1 &&
                 fixed3_root(9223372036854775807)==3037000499,"integer root boundaries");
    let r=3037000499;let valid=1;
    while r>0 {
        let n=r*r;
        if fixed3_root(n-1)!=r-1 || fixed3_root(n)!=r || fixed3_root(n+1)!=r {valid=0;}
        r=r/2;
    }
    check_engine(valid,"integer roots around exact squares");

    // Two windings and an offscreen triangle share one mesh. Without texture
    // filtering or shadows, deferred and eager lighting must agree exactly.
    let e=fixture(96,96,4,ENGINE_SOFTWARE);
    engine_effects(e,0,0,1000);
    engine_camera(e,0,0,2000,0,0,0,1900000,5,12000);
    let data=engine_buffer(9*32);let i=0;
    while i<3 {
        let x=i*900-450;if i==2 {x=3000;}
        let dx=350;if i==1 {dx= -350;}
        engine_vertex(data,i*3,x-dx,-500,0,-600,0,800,0,0);
        engine_vertex(data,i*3+1,x+dx,-500,0,600,0,800,0,0);
        engine_vertex(data,i*3+2,x,500,0,0,600,800,0,0);
        i=i+1;
    }
    let mesh=engine_mesh(e,data,9);engine_buffer_free(data,9*32);
    check_engine(engine_add(e,0,mesh,engine_material(e,0xec4523)),"fast shading fixture");
    frame(e);
    let bytes=96*96*4;let reference=engine_buffer(bytes);
    en_copy(reference,engine_rgba(e),bytes);
    check_engine(!en_equal(reference,pixel(e,28,48),3) && !en_equal(reference,pixel(e,68,48),3),
                 "both windings visible");
    engine_profile(e,ENGINE_FAST,16667);frame(e);
    check_engine(en_equal(reference,engine_rgba(e),bytes),"fast shading preserves both windings");
    engine_buffer_free(reference,bytes);engine_close(e);return 1;
}
fn software_filters() {
    let e=fixture(13,9,4,ENGINE_SOFTWARE);
    engine_effects(e,ENGINE_POST,0,1000);frame(e);
    let i=0;
    while i<2 {
        let p=engine_rgba(e);let j=0;
        while j<13*9 {
            let v=140*(j%13>=6+i*(j/13-4));
            store8(p+j*4,v);store8(p+j*4+1,v);store8(p+j*4+2,v);j=j+1;
        }
        en_sw_post(e);
        let value=load8(pixel(e,6,4));
        if !i {check_engine(value==140,"straight edges stay sharp in software");}
        else {check_engine(value>95 && value<130,"software smooths high contrast stairs");}
        i=i+1;
    }
    engine_background(e,0xffffff);engine_resize(e,1,1);frame(e);
    check_engine(load8(pixel(e,0,0))==255 && load8(pixel(e,0,0)+3)==255,"one pixel bloom target");
    engine_close(e);return 1;
}
fn rounded_edges() {
    let e=fixture(96,96,4,ENGINE_SOFTWARE);
    let plain=engine_box(e,400,500,300);
    check_engine(engine_rounded_box(e,400,500,300,0,0)==plain &&
                 !engine_rounded_box(e,400,500,300,150,3) &&
                 !engine_rounded_box(e,400,500,300,30,0) &&
                 !engine_rounded_box(e,400,500,300,30,13),"rounded box limits");
    let shape=engine_rounded_box(e,400,500,300,100,3);
    let mesh=en_mesh(e,shape);let mid=load64(mesh+72);
    check_engine(shape && mid && load64(en_mesh(e,mid)+72)==plain && load64(mesh+16)==36*49 &&
                 engine_rounded_box(e,400,500,300,100,3)==shape,"retained curved strips and two proxies");
    let p=load64(mesh);let end=p+load64(mesh+8);let valid=1;
    let inner=en_vec(e+7168,100000,150000,50000);
    while p<end {
        let k=0;let length=0;
        while k<3 {
            let x=render_load_f32(p+4*k,1000000);let r=load64(inner+k*8);
            let n=render_load_f32(p+12+4*k,1000000);length=length+n*n;
            if render__abs((x-render__limit(x,-r,r))*10-n)>12 {valid=0;}
            k=k+1;
        }
        if render__abs(fixed3_root(length)-1000000)>6 {valid=0;}
        p=p+32;
    }
    check_engine(valid,"rounded faces, edges and corners agree on an outward unit normal");
    let id=engine_add(e,0,shape,engine_material(e,0xdf8341));
    engine_ortho(e,0,0,0,0,0,-1,300,2000);frame(e);
    check_engine(engine_display_mesh(e,id)==shape && engine_pick(e,48,48)==id &&
                 engine_pick(e,17,9)==0 && engine_pick(e,22,18)==id,"rounded silhouette and picking");
    engine_close(e);return 1;
}
fn turned_normals() {
    let e=fixture(96,96,6,ENGINE_SOFTWARE);
    let p=engine_buffer(80);
    // A flat foot meets a sharp corner, then two tiny slopes meet at a
    // gently rounded shoulder. The last station closes on the upper axis.
    store64(p,0);store64(p+8,0);
    store64(p+16,20);store64(p+24,0);
    store64(p+32,20);store64(p+40,11);
    store64(p+48,19);store64(p+56,13);
    store64(p+64,0);store64(p+72,16);
    let id=engine_smooth_lathe(e,p,5,32);let m=en_mesh(e,id);
    check_engine(id && id!=engine_lathe(e,p,5,32) && id==engine_smooth_lathe(e,p,5,32) &&
        load64(m+72) && load64(m+16)==32*18,"round profile shares meshes and preserves poles and LOD");
    let v=load64(m);let upright=v+32*32*3;let bevel=upright+32*32*6;
    let cap=bevel+32*32*6;
    check_engine(render_load_f32(v+16,1000)== -1000 && render_load_f32(upright+16,1000)==0 &&
                 render_load_f32(cap+32+16,1000)==1000,"sharp corner, flat bottom and smooth upper pole");
    let radial=render_load_f32(bevel+12,1000000);let axial=render_load_f32(bevel+16,1000000);
    check_engine(render__abs(radial-973249)<8 && render__abs(axial-229753)<8 &&
                 en_equal(upright+32*4+12,bevel+12,12),"unit face bisector is shared across the shoulder");
    store64(p,-1);
    check_engine(!engine_smooth_lathe(e,p,5,32) && !engine_smooth_lathe(e,p,0,6),"reject invalid stations");
    engine_buffer_free(p,80);engine_close(e);return 1;
}
fn display_detail(backend) {
    let e=fixture(320,200,12,backend);
    let sphere=engine_sphere(e,150,64);
    let mid=load64(en_mesh(e,sphere)+72);
    let low=load64(en_mesh(e,mid)+72);
    let drum=engine_drum(e,150,50,45,5,128);let ring=engine_torus(e,120,18,144,12);
    check_engine(low && mid && load64(en_mesh(e,load64(en_mesh(e,drum)+72))+72) &&
                 load64(en_mesh(e,load64(en_mesh(e,ring)+72))+72),"two levels of procedural display geometry");
    let id=engine_add(e,0,sphere,engine_material(e,0xb0a343));
    engine_effects(e,ENGINE_SHADOW,256,1000);frame(e);
    let command=load64(engine_packet(e)+72);
    check_engine(engine_display_mesh(e,id)==low && !load64(command) && load64(command+8)==en_mesh(e,sphere),
                 "far camera uses a proxy while the light sees the fine mesh");
    engine_camera(e,0,0,1050,0,0,0,1900000,10,100000);frame(e);
    check_engine(engine_display_mesh(e,id)==mid && !engine_stat(e,ENGINE_SHADOW_UPDATES) &&
                 engine_pick(e,160,100)==id,"medium LOD and persistent light-space geometry");
    engine_camera(e,0,0,650,0,0,0,1900000,10,100000);frame(e);
    check_engine(engine_display_mesh(e,id)==sphere && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
                 !engine_stat(e,ENGINE_SHADOW_UPDATES),"near view reuses the fine caster");
    engine_close(e);return 1;
}
fn dense_detail(backend) {
    let e=fixture(128,96,12,backend);
    let source=engine_plane(e,1600,1600,64,64);let m=en_mesh(e,source);
    let mat=engine_material(e,0xb0a343);
    let id=engine_add(e,0,source,mat);engine_rotation(e,id,90000,0,0);
    frame(e);
    check_engine(engine_display_mesh(e,id)==source && !load64(m+72),"defer dense LOD until needed");
    engine_position(e,id,0,0,-14000);frame(e);
    let low=engine_display_mesh(e,id);let proxy=en_mesh(e,low);
    check_engine(low && low!=source && load64(proxy+16)*4<=load64(m+16)*3 &&
                 engine_stat(e,ENGINE_COARSE)==1 && engine_pick(e,64,48)==id,
                 "generate a smaller, pickable display mesh");
    check_engine(engine_plane(e,1600,1600,64,64)==source && engine_prepare_lod(e,source)==low &&
                 !engine_prepare_lod(e,0),"preserve the immutable source and reuse its proxy");
    let other=engine_add(e,0,source,mat);engine_position(e,other,3800,0,-14000);
    engine_rotation(e,other,90000,0,0);frame(e);
    check_engine(engine_display_mesh(e,other)==low && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
                 engine_stat(e,ENGINE_DRAW_CALLS)==1,"share generated geometry across instances");
    engine_flags(e,id,ENGINE_SELECTED);frame(e);
    check_engine(engine_display_mesh(e,id)==source && engine_display_mesh(e,other)==low,
                 "inspect one copy at full resolution");
    engine_flags(e,id,ENGINE_OVERLAY);frame(e);
    check_engine(engine_display_mesh(e,id)==source,"preserve technical overlays");
    engine_flags(e,id,0);engine_set_material(e,id,engine_glass(e,0xaaccee,1500,100,10));frame(e);
    check_engine(engine_display_mesh(e,id)==source,"preserve transparent geometry");
    let white=e+7168;store64(white,0xffffffff);
    let mask=engine_cutout(e,engine_pbr(e,0xffffff,0,400,0,0,engine_texture(e,white,1,1)),128);
    engine_set_material(e,id,mask);frame(e);
    check_engine(mask && engine_display_mesh(e,id)==source,"preserve alpha-tested geometry");
    engine_set_material(e,id,mat);engine_position(e,id,0,0,0);frame(e);
    check_engine(engine_display_mesh(e,id)==source && engine_display_mesh(e,other)==low,
                 "near view automatically restores original detail");
    check_engine(engine_lod(e,source,0,0) && !engine_prepare_lod(e,source),"override automatic LOD");
    frame(e);check_engine(engine_display_mesh(e,other)==source,"explicit override persists");
    engine_close(e);return 1;
}
fn detail_seams() {
    let e=fixture(80,80,2,ENGINE_SOFTWARE);
    let m=en_mesh(e,engine_plane(e,1600,1600,64,64));
    let data=engine_buffer(load64(m+8));en_copy(data,load64(m),load64(m+8));
    // Two UV charts on a planar surface with shared positions at x=0.
    let i=0;
    while i<load64(m+16) {
        let p=data+i*32;
        if i/6%64>=32 {render_float(p+24,64+render_load_f32(p+24,64),64);}
        i=i+1;
    }
    let source=engine_mesh(e,data,load64(m+16));
    let low=engine_prepare_lod(e,source);let proxy=en_mesh(e,low);
    check_engine(low && source!=low && en_equal(data,load64(en_mesh(e,source)),load64(m+8)),
                 "prewarm a dense custom mesh without changing source vertices");
    let left=0;let right=0;let border=0;i=0;
    while i<load64(proxy+16) {
        let a=load64(proxy)+i*32;let b=a+32;if i%3==2 {b=a-64;}
        let x=render_load_f32(a,1000);let z=render_load_f32(a+8,1000);
        if x==render_load_f32(b,1000) {
            if !x {
                if render_load_f32(a+24,1000)==500 {left=left+1;}
                if render_load_f32(a+24,1000)==1500 {right=right+1;}
            }
            if render__abs(x)==800 {border=border+1;}
        }
        if z==render_load_f32(b+8,1000) && render__abs(z)==800 {border=border+1;}
        i=i+1;
    }
    check_engine(left==64 && right==64 && border==256,"retain all open edges on both UV charts");
    engine_buffer_free(data,load64(m+8));engine_close(e);return 1;
}
fn automatic_lighting(backend) {
    let e=engine_create(96,96,10,backend);
    check_engine(e && engine_profile(e,ENGINE_ADAPTIVE,1000000),"automatic scene setup");
    frame(e);check_engine(!engine_stat(e,ENGINE_PASSES),"no default passes for an empty scene");
    let mesh=engine_sphere(e,1000,24);
    let item=engine_add(e,0,mesh,engine_material(e,0xdead70));
    frame(e);
    check_engine(item && engine_stat(e,ENGINE_PASSES)==69 && load64(engine_packet(e)+24)==256 &&
                 !load64(engine_packet(e)+168),"default post and shadow map without an unused studio probe");
    engine_set_material(e,item,engine_pbr(e,0xd99050,950,220,500,0,0));frame(e);
    let probe=load64(engine_packet(e)+168);let colour=pixel(e,48,48);
    check_engine(probe && load8(colour)>load8(colour+2) && !engine_stat(e,ENGINE_TRANSFORMS) &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES),"automatic studio reflections on a glossy surface");
    frame(e);check_engine(!engine_stat(e,ENGINE_UPLOAD_BYTES) && !engine_stat(e,ENGINE_SHADOW_UPDATES),
                          "automatic lighting reuses idle resources");
    if backend==ENGINE_GL {
        engine_limits(e,500,0,900000,60);frame(e);
        check_engine(engine_backend(e)==ENGINE_GL && !load64(engine_packet(e)+168) &&
                     engine_stat(e,ENGINE_BUDGET_STEPS)==1 && engine_stat(e,ENGINE_GPU_BYTES)<=900000 &&
                     engine_quality(e)==ENGINE_FULL,"drop optional probe before changing quality");
        frame(e);check_engine(!engine_stat(e,ENGINE_BUDGET_STEPS),"no idle probe retries");
        engine_limits(e,500,0,3000000,60);frame(e);
        check_engine(load64(engine_packet(e)+168)==probe && !engine_stat(e,ENGINE_GEOMETRY_BYTES),
                     "reuse automatic studio when memory is available again");
    }
    engine_clear_environment(e);engine_rotation(e,item,5000,0,0);frame(e);
    check_engine(!load64(engine_packet(e)+168),"explicit environment clear wins over automatic lighting");
    engine_effects(e,0,0,1000);frame(e);
    check_engine(engine_stat(e,ENGINE_PASSES)==4,"explicit pass selection replaces automatic effects");
    engine_close(e);return 1;
}
fn brushed_metal(backend) {
    let e=fixture(161,161,10,backend);
    engine_sun(e,0,0,1,0,35);
    let metal=engine_pbr(e,0xe8c06a,980,270,120,0,0);
    let u=engine_brush(e,metal,900);let v=engine_brush(e,metal,-900);
    check_engine(u && v && u!=v && engine_brush(e,u,-900)==v && engine_brush(e,v,0)==metal &&
                 !engine_brush(e,u,1001) && !engine_brush(e,engine_glass(e,14211214,1520,100,45),300),
                 "interned principal roughness directions and limits");
    let mesh=engine_plane(e,4800,4800,8,8);
    let plane=engine_add(e,0,mesh,u);engine_rotation(e,plane,90000,0,0);
    frame(e);let img=engine_rgba(e);
    let along=load8(img+4*(80*161+106));let across=load8(img+4*(106*161+80));
    engine_set_material(e,plane,v);frame(e);img=engine_rgba(e);
    if backend==ENGINE_GL {
        check_engine(along>across+70 && load8(img+4*(106*161+80))>load8(img+4*(80*161+106))+70,
                     "anisotropic GGX lobe rotates ninety degrees with the brush");
        check_engine(engine_stat(e,ENGINE_INSTANCE_BYTES)==80 && !engine_stat(e,ENGINE_TESTED) &&
                     !engine_stat(e,ENGINE_GEOMETRY_BYTES),"changing the brush only updates one instance");
    }else {
        check_engine(along==load8(img+4*(80*161+106)) && across==load8(img+4*(106*161+80)),
                     "software uses the same isotropic mean roughness");
    }
    let other=engine_add(e,0,mesh,u);engine_position(e,other,1800,0,-200);
    frame(e);check_engine(engine_stat(e,ENGINE_BATCHES)==1,"different brush directions remain instanced");
    engine_close(e);return 1;
}
fn sunlit_air(backend) {
    let e=fixture(128,96,10,backend);
    let white=engine_material(e,0xe9dbc8);
    let linen=engine_translucency(e,white,410);
    let black=engine_pbr(e,0x000000,0,900,0,1000,0);
    check_engine(linen && engine_translucency(e,linen,0)==white &&
        !engine_translucency(e,white,1001) && !engine_translucency(e,black,100) &&
        !engine_translucency(e,engine_glass(e,0xffffff,1400,300,5),200) &&
        !engine_pbr(e,0xffffff,0,600,0,-1,0),"thin diffuse transmission and invalid combinations");
    engine_effects(e,ENGINE_SHADOW,256,1000);engine_sun(e,0,0,-1,0,1200);
    let panel=engine_add(e,0,engine_plane(e,6400,4800,2,2),white);
    engine_rotation(e,panel,90000,0,0);frame(e);
    let dark=load8(pixel(e,64,48));engine_set_material(e,panel,linen);frame(e);
    check_engine(dark<5 && load8(pixel(e,64,48))>100 && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
                 !engine_stat(e,ENGINE_SHADOW_UPDATES),"backlit fabric keeps the original shadow caster");
    engine_set_material(e,panel,black);engine_sun(e,1,0,0,0,1800);engine_sun_colour(e,0xff8000);
    let screen=engine_add(e,0,engine_box(e,120,3000,7000),black);
    engine_position(e,screen,3800,1340,2500);frame(e);
    check_engine(!load8(pixel(e,64,72)) && !engine_haze(e,-1,0) && !engine_haze(e,100,901) &&
                 !engine_haze(e,1001,0) && engine_haze(e,160,50),"clear air and scattering bounds");
    frame(e);
    let sun=pixel(e,64,72);
    check_engine(load8(sun)>80 && load8(sun)>load8(sun+1) && !load8(sun+2) &&
                 load8(pixel(e,64,24))<5 && !engine_stat(e,ENGINE_SHADOW_UPDATES) &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES),"only unblocked air scatters the coloured sun");
    engine_haze(e,160,50);frame(e);check_engine(!engine_stat(e,ENGINE_DRAW_CALLS),"idle haze reuses the frame");
    let glow=load8(pixel(e,64,72));
    engine_profile(e,ENGINE_ADAPTIVE,16667);engine_interacting(e,1);frame(e);
    check_engine(load8(pixel(e,64,72))==glow && !engine_stat(e,ENGINE_SHADOW_UPDATES),
                 "an adaptive drag retains the haze and shadow map");
    engine_interacting(e,0);engine_profile(e,ENGINE_BALANCED,16667);frame(e);
    check_engine(!load8(pixel(e,64,72)),"explicit balanced quality skips the ray march");
    engine_profile(e,ENGINE_FULL,16667);engine_haze(e,0,50);frame(e);
    check_engine(!load8(pixel(e,64,72)),"disabling scattering restores the unlit wall");
    engine_close(e);return 1;
}
fn oblique_panel() {
    // At this focal length a single RGBA16F depth step spans several
    // pixels. Quantization must not turn a flat wall into a striped one.
    let e=fixture(208,256,4,ENGINE_GL);
    engine_effects(e,ENGINE_POST,0,1220);
    engine_camera(e,0,0,4760,0,0,0,9500000,40,12000);
    let g=engine_add(e,0,engine_box(e,3800,2900,30),engine_pbr(e,0x939393,0,800,0,1000,0));
    engine_rotation(e,g,3900,14900,0);
    engine_indirect(e,825,0,0);frame(e);
    let size=engine_width(e)*engine_height(e)*4;let reference=engine_buffer(size);
    en_copy(reference,engine_rgba(e),size);
    engine_indirect(e,825,1480,348);frame(e);
    let output=engine_rgba(e);let y=16;let peak=0;
    while y<240 {
        let x=16;
        while x<192 {
            let at=(y*208+x)*4;
            peak=en_max(peak,render__abs(load8(reference+at)-load8(output+at)));
            x=x+1;
        }
        y=y+1;
    }
    check_engine(peak<=1,"sloped plane cannot occlude itself at half-float precision");
    engine_buffer_free(reference,size);engine_close(e);return 1;
}
fn diffuse_contact() {
    let e=fixture(144,112,8,ENGINE_GL);
    check_engine(!engine_indirect(e,-1,0,0) && !engine_indirect(e,100001,0,0) &&
                 !engine_indirect(e,400,2001,0) && !engine_indirect(e,400,1000,1001),
                 "screen-space light limits");
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,256,1000);
    engine_camera(e,0,0,2000,0,0,0,2000000,40,12000);
    // A stepped wall. Only the near strip of the neutral, constant-radiance
    // face sees the red step inside the chosen world-space radius.
    let m=engine_pbr(e,0x959595,0,700,0,1000,0);
    let red=engine_pbr(e,0xe72112,0,700,0,1000,0);
    let wall=engine_add(e,0,engine_box(e,3800,2900,200),m);
    let block=engine_add(e,0,engine_box(e,960,2500,324),red);
    engine_position(e,wall,0,0,-100);engine_position(e,block,-480,0,162);
    engine_indirect(e,750,0,0);frame(e);
    let near=load8(pixel(e,74,56));let far=load8(pixel(e,131,56));
    engine_indirect(e,750,1450,0);frame(e);
    let occluded=load8(pixel(e,74,56));
    check_engine(occluded+12<near && load8(pixel(e,131,56))==far &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES) && !engine_stat(e,ENGINE_SHADOW_UPDATES),
                 "contact shadow is local and reuses geometry and light depth");
    engine_indirect(e,750,1450,900);frame(e);
    let p=pixel(e,74,56);
    check_engine(load8(p)>occluded+10 && load8(p)>load8(p+1)+8 && load8(pixel(e,131,56))==far,
                 "nearby warm occluder returns diffuse colour");
    engine_indirect(e,750,1450,900);frame(e);
    check_engine(!engine_stat(e,ENGINE_DRAW_CALLS),"identical indirect lighting reuses the image");
    engine_indirect(e,0,0,0);frame(e);
    engine_indirect(e,0,1300,440);frame(e);
    check_engine(!engine_stat(e,ENGINE_DRAW_CALLS),"zero radius restores the default filter");
    engine_close(e);return 1;
}
fn penumbra(backend) {
    let e=fixture(384,192,16,backend);
    check_engine(engine_ortho(e,0,0,0,0,0,-1,1250,5200) && engine_sun(e,1,0,1,10,500) &&
                 engine_effects(e,ENGINE_SHADOW,512,1000),"shadow receiver and side lighting");
    let plate=engine_add(e,0,engine_box(e,4600,2300,200),engine_material(e,0xf0f0f0));
    let caster=engine_add(e,0,engine_box(e,500,1300,100),engine_material(e,0x459ad3));
    engine_position(e,plate,0,0,-100);engine_position(e,caster,300,0,950);
    frame(e);
    let hard=load8(pixel(e,124,96));
    check_engine(hard<30 && !engine_sun_radius(e,-1) && !engine_sun_radius(e,501) &&
                 engine_sun_radius(e,110),"point sun shadow and bounded angular radius");
    frame(e);
    let soft=load8(pixel(e,124,96));
    check_engine(soft>hard+40 && soft<145 && load8(pixel(e,141,96))<30 &&
                 !engine_stat(e,ENGINE_SHADOW_UPDATES) && !engine_stat(e,ENGINE_INSTANCE_BYTES) &&
                 engine_stat(e,ENGINE_UPLOAD_BYTES)==256*(backend==ENGINE_GL),
                 "wider light softens edges without refreshing the map or geometry");
    // Keep the outside edge of the projected shadow fixed while moving
    // the caster 800 mm closer to the receiver along the light direction.
    engine_position(e,caster,-500,0,150);frame(e);
    check_engine(load8(pixel(e,124,96))<soft-30 && load8(pixel(e,114,96))>150,
                 "contact shadow stays sharp");
    let out=engine_buffer(384*192*4);
    check_engine(engine_expose(e,out,2,0,0,40) && load64(e+6896)==110,
                 "disk sampling restores the live sun radius");
    engine_buffer_free(out,384*192*4);engine_close(e);return 1;
}
fn irradiance() {
    let e=fixture(32,32,1,ENGINE_SOFTWARE);let data=alloc(24);
    en_vec(data,65536,262144,16384);
    check_engine(engine_environment(e,data,1,1),"flat HDR probe");
    let base=load64(load64(engine_packet(e)+168));let i=0;let error=0;
    while i<2048 {
        let tile=base+((256+i/64)*512+256+i%64)*4;let c=0;
        while c<3 {
            error=en_max(error,render__abs(load8(base+c)-load8(tile+c)));c=c+1;
        }
        i=i+1;
    }
    check_engine(error<=1 && load8(base+1)>load8(base)*19/10 && load8(base)>load8(base+2)*19/10,
                 "cosine convolution preserves uniform radiance at every latitude");
    let level=1;
    while level<=7 {
        let w=512>>en_min(level,3);
        let tile=base+((512-w)*512+en_max(level-3,0)*64)*4;
        let y=0;
        while y<w/2 {
            let x=0;
            while x<w {
                check_probe(tile+2048*y+x*4,base);x=x+1;
            }
            y=y+1;
        }
        level=level+1;
    }
    let image=alloc(1024*24);
    en_vec(image,4194304,0,131072);
    en_probe_source(data,0,0,image,1024,1);
    check_engine(load8(data)==255 && !load8(data+1) && load8(data+2)==load8(base),
                 "one bright texel survives downsampling before clipping");
    // Narrow white card facing +X. A half-turn error in the convolution
    // can go unnoticed with uniform panoramas or a symmetric environment.
    render__view_zero(image,1024*24);i=0;
    while i<8 {
        en_vec(image+(i*16+7)*24,1048576,1048576,1048576);
        en_vec(image+(i*16+8)*24,1048576,1048576,1048576);i=i+1;
    }
    check_engine(engine_environment(e,image,16,8),"directional HDR probe");
    base=load64(load64(engine_packet(e)+168));level=1;
    let peak=255;
    while level<=7 {
        let w=512>>en_min(level,3);
        let tile=base+((512-w)*512+en_max(level-3,0)*64)*4;
        let row=tile+w/4*2048;let middle=load8(row+w*2);
        check_engine(middle>load8(row)+40 && middle<=peak+2 && load8(row)==load8(row+4*(w-1)) &&
                     load8(tile)==load8(tile+4*(w/3)),"GGX lobe keeps direction, seam, pole and energy trend");
        peak=middle;level=level+1;
    }
    check_engine(peak<145,"rough lobe broadens the bright source");
    syscall(11,image,1024*24,0,0,0,0);syscall(11,data,24,0,0,0,0);
    engine_close(e);return 1;
}
fn check_probe(p,base) {
    h_assert(en_equal(p,base,4),"GGX convolution must preserve constant radiance");
    return 1;
}
fn sky(backend) {
    let e=fixture(96,64,3,backend);let data=alloc(96);
    en_vec(data,65536,0,0);en_vec(data+24,0,0,65536);
    en_vec(data+48,131072,0,0);en_vec(data+72,0,0,131072);
    check_engine(engine_environment(e,data,2,2) && engine_sky(e,0,0,1000) &&
                 !engine_sky(e,0,1001,10) && !engine_sky(e,0,0,-1),"sky controls");
    frame(e);let first=pixel(e,48,20);
    check_engine(load8(first)>140 && load8(first+2)<5 && !engine_pick(e,48,20) &&
                 engine_stat(e,ENGINE_PASSES)==256 && engine_stat(e,ENGINE_DRAW_CALLS)==1,
                 "panorama renders without geometry");
    let darker=load8(first);check_engine(load8(pixel(e,48,54))>darker,"sky latitude orientation");
    engine_sky(e,-180000,0,1000);frame(e);
    let second=pixel(e,48,20);
    check_engine(load8(second)<5 && load8(second+2)==darker && !engine_stat(e,ENGINE_TEXTURE_BYTES),
                 "rotate environment without another texture upload");
    engine_effects(e,ENGINE_POST,0,1000);engine_sky(e,180000,900,500);frame(e);
    check_engine(load8(pixel(e,48,20)+2)>90 && engine_stat(e,ENGINE_PASSES)==320,
                 "filtered sky precedes the HDR resolve");
    engine_effects(e,0,0,1000);engine_background(e,0x231c17);engine_clear_environment(e);frame(e);
    check_engine(load8(pixel(e,48,20))==35 && !engine_stat(e,ENGINE_PASSES),"restore plain background");
    syscall(11,data,96,0,0,0,0);engine_close(e);return 1;
}
fn texture_filtering(backend) {
    let e=fixture(128,96,4,backend);
    let data=engine_buffer(64*64*4);let i=0;
    while i<4096 {
        let value=0xff000000;if (i+i/64)&1 {value=0xffffffff;}
        let p=data+i*4;store8(p,value);store8(p+1,value);store8(p+2,value);store8(p+3,255);i=i+1;
    }
    let tex=engine_texture(e,data,64,64);let map=en_tex(e,tex);
    check_engine(load64(map+40)==7 && load64(map+48)==21844,"mip chain bytes including 1x1");
    let material=engine_surface(e,0xffffff,255,tex,1000,0);
    let item=engine_add(e,0,engine_plane(e,1280,1280,1,1),material);
    engine_rotation(e,item,90000,0,0);frame(e);
    let budget=engine_stat(e,ENGINE_GPU_BYTES);
    if backend==ENGINE_GL {
        check_engine(engine_stat(e,ENGINE_TEXTURE_BYTES)==16384 && budget==128*96*8+4*80+9*256+32+5+21844+6*32 &&
                     !load64(map+56),"GPU mip allocation and base-only transfer");
    }else {
        check_engine(load64(map+56) && load64(map+64)==6*40+21844-16384 && !budget,
                     "smaller software levels are allocated once on minification");
    }
    let p=engine_rgba(e);let y=42;let low=255;let high=0;
    while y<54 {
        let x=58;
        while x<70 {
            let value=load8(p+(y*128+x)*4);
            low=en_min(low,value);high=en_max(high,value);x=x+1;
        }
        y=y+1;
    }
    check_engine(low>80 && high<220 && high-low<8,"checkerboard minification suppresses moire");
    if backend==ENGINE_GL {
        engine_limits(e,0,0,budget-1,0);check_engine(!engine_render(e),"strict texture budget includes mip levels");
        engine_limits(e,0,0,budget,0);frame(e);
        check_engine(!engine_stat(e,ENGINE_TEXTURE_BYTES),"mip texture survives budget retry");
    }else {
        let levels=load64(map+56);
        engine_position(e,item,22,0,-12);frame(e);
        check_engine(levels==load64(map+56) && load8(load64(levels+5*40))==128,
                     "software filtering reuses a complete, stable pyramid");
        // A single bright texel at the far end of an odd one-pixel row.
        render__view_zero(data,12);store8(data+8,255);
        let odd=en_tex(e,engine_texture(e,data,3,1));
        check_engine(!load64(odd+56) && load8(load64(en_sw_pyramid(odd)))==85,
                     "software level includes the unpaired last texel");
        let filtered=en_sw_filter(odd,en_mat(e,material),666667,0,data);
        check_engine(load8(filtered)==127,"bilinear software colour between texel centres");
    }
    engine_buffer_free(data,64*64*4);engine_close(e);return 1;
}
// Check the host conversion and allocation guards without opening HSA.
fn preview_host() {
    let c=alloc(560);let ptr=alloc(688);
    store64(c,ptr);store64(c+8,65536);store64(c+16,8192);store64(c+24,4096);store64(c+104,4096);
    store64(c+520,12288);store64(c+336,33);store64(ptr+512,8192+1136);
    check_engine(raster_device_bytes(c)==16384 && raster_upload_bytes(c)==1152 &&
                 !raster_device_limit(c,8192) && raster_device_limit(c,16384) &&
                 !raster__reserve_gpu(c,c+32,128),"device-only page budget and scene lookup table");
    let e=fixture(64,64,8,ENGINE_SOFTWARE);let w=scene_new(8,8,5);
    frame(e);check_engine(en_rdna_capable(e),"empty preview scene");
    check_engine(engine_softbox(e,1,0,3500,0,0,0,0,1100,600,0,0xffffff,5000,350) &&
                 !en_rdna_capable(e),"area lights request a supporting device");
    let vertices=alloc(96);let tmp=alloc(208);
    engine_vertex(vertices,0,-500,-500,0,0,0,1000,0,0);
    engine_vertex(vertices,1,500,-500,0,0,0,1000,1000,0);
    engine_vertex(vertices,2,0,500,0,0,0,1000,500,1000);
    let mesh=engine_mesh(e,vertices,3);let a=en_mesh(e,mesh);
    let id=engine_add(e,0,mesh,engine_material(e,0x444444));
    check_engine(en_rdna_triangles(a,tmp,tmp+80) && load64(tmp)== -32768 &&
        load64(tmp+80+16)==65536 && load64(tmp+80+72+32)==32768 && en_rdna_storage(a,0)==8192,
        "preview Q16 vertex, normal, uv and page aligned buffers");
    engine_sun_colour(e,0xff4000);let i=0;
    while i<4 {engine_emitter(e,i,i*1000,0,0,0x00ff00,2000,250,1000);i=i+1;}
    frame(e);
    check_engine(en_rdna_capable(e) && en_rdna_camera(w,e+1024) && load64(w+16)==327680 &&
        en_rdna_lights(e,w) && load64(w+256)==5 && load64(load64(w+576)+32)==sc_rgb(4096,1028,0) &&
        load64(load64(w+576)+4*80+8)==196608 && load64(load64(w+576)+4*80+48)==16384,
        "preview camera, tinted sun and four finite lamps");
    engine_limits(e,0,0,20480,60);frame(e);
    check_engine(!en_rdna_budget(e,c,w),"preview refuses insufficient working set before upload");
    engine_limits(e,0,0,1048576,60);frame(e);
    check_engine(en_rdna_budget(e,c,w) && load64(c+552)==1048576-8192,"reserve the asset pages before raster growth");
    engine_effects(e,ENGINE_POST,0,1000);frame(e);
    check_engine(!en_rdna_capable(e),"HDR post uses a supporting backend");
    engine_effects(e,0,0,1000);engine_set_material(e,id,engine_pbr(e,0xcc4422,30,300,120,0,0));frame(e);
    check_engine(!en_rdna_capable(e),"clearcoat uses a supporting backend");
    scene_drop(w);engine_close(e);return 1;
}
fn photo_policy(backend) {
    let e=fixture(64,48,8,backend);let top=canopy(e);let bytes=64*48*4;let out=engine_buffer(bytes);
    check_engine(out && engine_expose(e,out,8,0,0,8) && engine_photo_method(e)==ENGINE_RASTERIZED &&
                 engine_photo_reason(e)==ENGINE_PHOTO_PINNED && !engine_photo_bounces(e),
                 "an explicit viewport device also pins still rendering");
    check_engine(engine_expose(e,out,ENGINE_AUTO,0,0,8) && engine_photo_method(e)==ENGINE_RASTERIZED &&
                 engine_stat(e,ENGINE_SAMPLES)==engine_photo_samples(e) && engine_photo_reason(e)==ENGINE_PHOTO_PINNED,
                 "automatic sampling follows the chosen raster device");
    render__view_zero(out,bytes);
    check_engine(engine_photo_sample(e,0,0,2,0,0,8) && engine_position(e,top,0,812,0) &&
                 !engine_photo_sample(e,out,1,2,0,0,8) && !load8(out+3) && !load64(e+8000),
                 "an edit cancels a static raster exposure without publishing a partial image");
    check_engine(engine_photo_sample(e,0,0,2,0,0,8) && !engine_photo_sample(e,out,1,2,0,0,9) &&
                 engine_photo_sample(e,0,0,2,0,0,8) && !engine_shutter_sample(e,out,1,2,0,0,8),
                 "an unfinished still cannot change its lens or become a moving exposure");
    check_engine(engine_photo_sample(e,0,0,2,0,0,8) && engine_photo_sample(e,out,1,2,0,0,8) &&
                 load8(out+3)==255 && engine_photo_method(e)==ENGINE_RASTERIZED && !load64(e+8112),
                 "a complete static raster exposure releases its scene revision");
    check_engine(engine_shutter_sample(e,0,0,2,0,0,0) && engine_shutter_sample(e,out,1,2,0,0,0) &&
                 engine_photo_method(e)==ENGINE_RASTERIZED && engine_photo_reason(e)==ENGINE_PHOTO_MOTION,
                 "moving poses keep their shutter semantics");
    engine_close(e);engine_buffer_free(out,bytes);return 1;
}
fn film_layout() {
    let c=engine_buffer(1536);
    check_engine(c && en_film_layout(c,1152,720,524288) && load64(c+1232)==2,
                 "split the sensor into two balanced tiles without a leftover strip");
    let index=0;
    while index<72 {
        let w=1+(index*2297)%4096;let h=1+(index*491)%3000;
        let limit=4096+(index*7873)%524288;
        let n=en_film_layout(c,w,h,limit);
        let dx=load64(c+1264);let dy=load64(c+1272);
        let ok=n && n<=limit && dx && dy;let x=0;let y=0;
        while ok && x<w {
            let span=en_min(w,x+dx+en_film_guard)-en_max(0,x-en_film_guard);
            ok=span<=load64(c+1104);x=x+dx;
        }
        while ok && y<h {
            let span=en_min(h,y+dy+en_film_guard)-en_max(0,y-en_film_guard);
            ok=span<=load64(c+1112);y=y+dy;
        }
        check_engine(ok && n==load64(c+1104)*load64(c+1112) &&
                     load64(c+1232)==(x/dx)*(y/dy),"every guarded crop fits its allocation");
        index=index+1;
    }
    check_engine(!en_film_layout(c,1024,512,1),"reject a budget smaller than one guarded tile");
    engine_buffer_free(c,1536);return 1;
}
// Check each embedded code object without opening any graphics device.
// Comparing the uncompressed bytes avoids depending on a zlib version.
fn film_bundle(compiler) {
    let raw=en_film_unpack();check_engine(raw,"unpack film kernels");
    let p=raw;let end=p+en_film_raw_bytes;let count=0;
    while p+16<=end {
        let name=en_film_module_name(load64(p));let n=load64(p+8);p=p+16;
        check_engine(name && n>0 && n<=end-p,"valid film record");
        let source=h_cat3("libs/render/path/",name,".flex");
        let dest=h_cat3("build/render/film-",name,".hsaco");
        h_ok(h_args(compiler,"--target","rdna-gfx1201",source,"-o",dest));
        let compiled=h_read(dest);
        check_engine(h_file_size==n && en_equal(p,compiled,n),h_cat("stale film kernel ",name));
        p=p+((n+7)& -8);count=count+1;
    }
    check_engine(p==end && count==en_film_module_count,"complete film bundle");
    en_release(raw,en_film_raw_bytes);return 1;
}
// Exercise either native tracer, including glass. Compare actual tiled
// dispatches down to each boundary byte.
fn film_device(rays) {
    let e=engine_create(160,90,16,ENGINE_AUTO);check_engine(e,"open film scene");
    let top=canopy(e);ceiling_light(e);
    check_engine(engine_photo_samples(e)==64 && load64(load64(e+64)+120) &&
                 !engine_stat(e,ENGINE_TRANSFORMS),"choosing a photo method leaves dirty poses pending");
    frame(e);
    check_engine(engine_photo_samples(e)==64,"native AUTO recommends a converged still");
    let bytes=160*90*4;let a=engine_buffer(bytes);let b=engine_buffer(bytes);
    let preview=engine_backend(e);let resident=engine_stat(e,ENGINE_RESIDENT_BYTES);
    let pixels=engine_rgba(e);check_engine(pixels,"preview readback before photography");en_copy(b,pixels,bytes);
    check_engine(engine_expose(e,a,ENGINE_AUTO,13,4010,5) && engine_photo_method(e)==ENGINE_PATH_TRACED &&
                 engine_stat(e,ENGINE_SAMPLES)==64 && engine_photo_bounces(e)==5 && !engine_photo_reason(e),
                 "one automatic exposure selects both path tracing and the quality budget");
    check_engine(engine_expose(e,a,8,13,4010,5) && engine_photo_method(e)==ENGINE_PATH_TRACED &&
                 engine_backend(e)==preview && engine_photo_bounces(e)==3 && engine_photo_tiles(e)==1,
                 "AUTO upgrades stills while retaining the interactive device");
    if rays {
        check_engine(h_equal(engine_photo_method_name(e),"Vulkan path tracing") &&
                     engine_stat(e,ENGINE_DISPATCHES)==8+en_ray_film_passes-1 &&
                     engine_stat(e,ENGINE_AS_BUILDS)==4,"hardware camera samples followed by one film resolve");
    }
    pixels=engine_rgba(e);check_engine(pixels && en_equal(b,pixels,bytes),"the traced still preserves the last preview");
    let peak=engine_stat(e,ENGINE_GPU_BYTES);
    check_engine(engine_stat(e,ENGINE_INSTANCES)==6 && engine_stat(e,ENGINE_TRIANGLES)==72 &&
                 engine_stat(e,ENGINE_RESIDENT_BYTES)==resident && peak>resident &&
                 engine_stat(e,ENGINE_SAMPLES)==8 && engine_stat(e,ENGINE_UPLOAD_BYTES)==
                 engine_stat(e,ENGINE_GEOMETRY_BYTES)+engine_stat(e,ENGINE_TEXTURE_BYTES)+
                 engine_stat(e,ENGINE_INSTANCE_BYTES)+engine_stat(e,ENGINE_UNIFORM_BYTES),
                 "photo counters distinguish transient memory and instanced geometry");
    let tiled=resident+2000000;
    // The compact Vulkan film may fit the whole sensor in under 1 MiB.
    // Remove a quarter of its working pixels to force the same tile test.
    if engine_stat(e,ENGINE_DISPATCHES) {tiled=peak-160*90*13;}
    engine_limits(e,0,0,tiled,60);
    check_engine(engine_expose(e,b,8,13,4010,5) && engine_photo_tiles(e)>1 &&
                 engine_stat(e,ENGINE_GPU_BYTES)<=tiled && en_equal(a,b,bytes),
                 "bounded film tiles preserve full camera sampling and denoising across seams");
    render__view_zero(b,bytes);let j=0;
    while j<8 {
        check_engine(engine_photo_sample(e,b,j,8,13,4010,5) && (j==7 || !load8(b+3)),
                     "a pending static photo never publishes a partial tile");
        j=j+1;
    }
    check_engine(engine_photo_method(e)==ENGINE_PATH_TRACED && en_equal(a,b,bytes) && !load64(e+8064),
                 "interruptible stills use the identical tracer and release their working set");
    check_engine(engine_photo_sample(e,0,0,8,0,0,0) && load64(e+8064),"start film before reducing the budget");
    engine_limits(e,0,0,resident+100000,60);j=1;
    while j<8 {
        check_engine(engine_photo_sample(e,b,j,8,0,0,0),"continue an exposure under the reduced budget");
        j=j+1;
    }
    check_engine(engine_photo_method(e)==ENGINE_RASTERIZED && engine_photo_reason(e)==ENGINE_PHOTO_MEMORY &&
                 !load64(e+8064) && engine_stat(e,ENGINE_SAMPLES)==8,"restart the whole still after a budget reduction");
    engine_limits(e,0,0,peak,60);
    check_engine(engine_photo_sample(e,0,0,8,0,0,0) && load64(e+8064),"start a live film exposure");
    engine_position(e,top,0,801,0);
    check_engine(!engine_photo_sample(e,0,1,8,0,0,0) && !load64(e+8064),"edits cancel an unfinished film");
    check_engine(engine_photo_sample(e,0,0,8,0,0,0),"restart film");frame(e);
    check_engine(!load64(e+8064) && !load64(e+8000) && engine_backend(e)==preview,
                 "interactive redraw cancels film without replacing the device");
    engine_position(e,top,0,800,0);engine_flags(e,top,ENGINE_NO_SHADOW);
    check_engine(engine_expose(e,b,8,13,4010,5) && engine_photo_method(e)==ENGINE_PATH_TRACED &&
                 engine_stat(e,ENGINE_TRANSFORMS)==1 && load8(b+(59*160+80)*4)>load8(a+(59*160+80)*4)+60,
                 "front of panel lights the floor and the top blocks the real shadow rays");
    engine_flags(e,top,ENGINE_SELECTED);
    check_engine(engine_photo_samples(e)<64,"selection excludes film from the suggested sample count");
    check_engine(engine_expose(e,b,8,0,0,0) && engine_photo_method(e)==ENGINE_RASTERIZED &&
                 engine_photo_reason(e)==ENGINE_PHOTO_FEATURES,"selection overlays stay visible on a supporting device");
    engine_flags(e,top,0);frame(e);
    engine_limits(e,0,0,engine_stat(e,ENGINE_RESIDENT_BYTES)+100000,60);
    check_engine(engine_photo_samples(e)<64,"photo recommendations include preview residency and memory policy");
    let recommended=engine_photo_samples(e);
    check_engine(engine_expose(e,b,ENGINE_AUTO,0,0,0) && engine_photo_reason(e)==ENGINE_PHOTO_MEMORY &&
                 engine_photo_method(e)==ENGINE_RASTERIZED && engine_stat(e,ENGINE_SAMPLES)==recommended,
                 "when tracing does not fit, AUTO uses the raster sample budget");
    check_engine(engine_expose(e,b,8,0,0,0) && engine_photo_method(e)==ENGINE_RASTERIZED &&
                 engine_photo_reason(e)==ENGINE_PHOTO_MEMORY && engine_stat(e,ENGINE_SAMPLES)==8 && !load64(e+8064),
                 "insufficient film memory falls back without leaking a tile");
    engine_limits(e,0,0,0,60);
    check_engine(engine_expose(e,b,8,13,4010,5) && en_equal(a,b,bytes),
                 "the next photo upgrades again with the same retained scene");
    let wood=load64(en_node(e,top)+48);let floor=(59*160+80)*4;
    check_engine(engine_set_material(e,top,engine_glass(e,0x24ff4c,1520,0,80)) &&
                 engine_expose(e,b,16,0,0,0) && engine_photo_method(e)==ENGINE_PATH_TRACED &&
                 load8(b+floor+1)>load8(a+floor+1)+40 && load8(b+floor+1)>load8(b+floor)+40,
                 "a tinted glass pane passes coloured panel light to the floor");
    let blocker=engine_add(e,0,engine_box(e,2500,70,2000),wood);engine_position(e,blocker,0,1610,0);
    check_engine(engine_expose(e,b,16,0,0,0) && load8(b+floor+1)<load8(a+floor+1)+30,
                 "an opaque object beyond a glass pane still blocks the direct connection");
    engine_remove(e,blocker);engine_set_material(e,top,wood);
    // The background is independent of the ambient intensity. A mirror
    // uses geometric rays even when the preview has no reflection target.
    check_engine(engine_studio(e) && engine_sky(e,83000,0,1200) && engine_reflector(e,1,50,960) &&
                 engine_expose(e,a,8,0,0,0) && engine_photo_method(e)==ENGINE_PATH_TRACED,
                 "a rotated panorama and a horizontal reflector retain film mode");
    engine_sky(e,256000,740,1200);
    check_engine(engine_expose(e,b,8,0,0,0) && engine_photo_method(e)==ENGINE_PATH_TRACED &&
                 !en_equal(a,b,160*8*4),"the sky follows yaw and blur with zero ambient power");
    engine_buffer_free(a,bytes);engine_buffer_free(b,bytes);engine_close(e);return 1;
}
fn suite(backend) {
    external_pacing(backend);
    first_person(backend);tracking(backend);motion(backend);retained_casters(backend);small_casters(backend);
    diffuse_shadows(backend);photo_policy(backend);
    visibility(backend);instancing(backend);articulated(backend);layers(backend);clipping(backend);mapped_surfaces(backend);
    light_changes(backend);display_detail(backend);dense_detail(backend);automatic_lighting(backend);brushed_metal(backend);
    sunlit_air(backend);penumbra(backend);sky(backend);studio_backdrop(backend);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);hierarchy();shutter_times();policies();irradiance();preview_host();software_fast_path();software_filters();rounded_edges();turned_normals();detail_seams();
    desktop_profiles();fps_walking();ray_bundle();film_layout();texture_filtering(ENGINE_SOFTWARE);suite(ENGINE_SOFTWARE);check_destructible_scene(ENGINE_SOFTWARE);
    let i=1;let gpu=0;let window=0;let rays=0;let film=0;let rdna=0;
    while i<argc {
        let arg=load64(argv+i*8);
        if h_equal(arg,"--gpu") {gpu=1;}
        if h_equal(arg,"--check-film") && i+1<argc {i=i+1;film_bundle(load64(argv+i*8));}
        if h_equal(arg,"--film") {film=1;}
        if h_equal(arg,"--rays") {rays=1;}
        if h_equal(arg,"--rdna") {rdna=1;}
        if h_equal(arg,"--window") {window=1;}
        if h_equal(arg,"--benchmark") {gpu=1;benchmark_gpu=1;}
        i=i+1;
    }
    if film || rays {film_device(rays);}
    if gpu {suite(ENGINE_GL);check_destructible_scene(ENGINE_GL);check_programs();check_program_lighting();diffuse_contact();oblique_panel();memory_policy();texture_filtering(ENGINE_GL);independent_devices();adaptive_mirror();}
    if rdna {check_destructible_scene(ENGINE_RDNA);}
    if window {desktop_canvas(0);desktop_canvas(1);window_scene(ENGINE_GL);window_scene(ENGINE_SOFTWARE);}
    if rays {ray_device(window);}
    h_print(1,h_cat3("retained renderer: ",h_int(checks)," checks passed\n"));return 0;
}
