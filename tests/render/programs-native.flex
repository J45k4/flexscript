import "programs.flex";

fn check_programs(){
    let soft=fixture(160,120,16,ENGINE_SOFTWARE);
    check_engine(!engine_passes(soft),"no programmable device in software mode");
    engine_close(soft);
    let e=fixture(160,120,16,ENGINE_GL);let s=engine_buffer(200);
    check_engine(paint_init(e,s),"create typed scene");
    let a=load64(s);let b=load64(s+8);let group=load64(s+16);
    let screen=load64(s+24);let triangle=load64(s+32);
    check_engine(!engine_passes(e) && !engine_add(e,0,screen,1) && !engine_lit_mesh(e,0,screen,1,1),
                 "a screen triangle has no lighting attributes");
    check_engine(!engine_draw_range(e,a,6,1) && !engine_draw_range(e,a,3,2) && !engine_set_mesh(e,a,screen) &&
                 !engine_instance(e,a,ENGINE_TILE4,0,0) && !engine_draw_distance(e,a,0,400,screen,0),"reject mismatched geometry");
    check_engine(!engine_block(e,0,s,32) && !engine_block(e,8,s,16) && !engine_image(e,1,s,1,1,4,0) &&
                 !engine_image_rows(e,0,1,2) && !engine_scene_image(e,2),"validate block size and immutable sampler slots");
    store8(s+196,3);
    check_engine(!engine_geometry(e,ENGINE_XYZ_NORMAL_RGBA_TAG,s+96,3,s+192,3,2,300),"index bounds");
    store8(s+196,2);
    frame(e);
    check_engine(engine_stat(e,ENGINE_DRAW_CALLS)==3 && engine_stat(e,ENGINE_INSTANCES)==4 &&
                 engine_stat(e,ENGINE_GEOMETRY_BYTES)==102 && engine_stat(e,ENGINE_INSTANCE_BYTES)==64 &&
                 engine_stat(e,ENGINE_TEXTURE_BYTES)==6,"coalesce both transformed instances");
    let top=pixel(e,80,10);let bottom=pixel(e,80,109);let left=pixel(e,40,60);
    check_engine(load8(top)==0 && load8(top+2)==192 && load8(top+1)>100 && load8(bottom+1)<20 &&
                 load8(left)>61 && load8(left)<67 && load8(left+1)==255 && load8(left+2)==0,"typed fragment depth, image, variant and post pass");
    let rgb=engine_buffer(160*120*3);
    check_engine(!engine_read_rgb8(e,rgb,32) && engine_read_rgb8(e,rgb,160*120*3) &&
                 en_equal(rgb+(109*160+80)*3,top,3),"RGB recording matches the retained output attachment");
    engine_buffer_free(rgb,160*120*3);
    check_engine(engine_block(e,0,s+64,16),"unchanged uniform");
    frame(e);
    check_engine(!engine_stat(e,ENGINE_DRAW_CALLS) && !engine_stat(e,ENGINE_UPLOAD_BYTES) &&
                 !engine_stat(e,ENGINE_TRANSFORMS),"settled frame reuses the attachment");
    check_engine(engine_position(e,b,0,0,0),"move right-hand mark");
    frame(e);
    check_engine(engine_stat(e,ENGINE_TRANSFORMS)==1 && engine_stat(e,ENGINE_INSTANCE_BYTES)==32 &&
                 engine_stat(e,ENGINE_UPLOAD_BYTES)==32 &&
                 load8(pixel(e,80,60)+1)==255 && load8(pixel(e,120,60)+2)==192,"one mover without geometry upload");
    store8(s+81,112);
    check_engine(engine_image_rows(e,0,0,1),"edit one row");frame(e);
    check_engine(engine_stat(e,ENGINE_UPLOAD_BYTES)==3 && load8(pixel(e,80,10)+2)==112,"odd-width texture subimage");
    check_engine(engine_flags(e,group,ENGINE_HIDDEN),"hide instanced layer");frame(e);
    check_engine(engine_stat(e,ENGINE_VISIBLE)==2 && load8(pixel(e,80,60)+2)==112,"shared hierarchy hides both marks");
    check_engine(engine_flags(e,group,0) && engine_position(e,a,-50000,0,0),"move first mark off screen");
    frame(e);
    check_engine(engine_stat(e,ENGINE_VISIBLE)==3 && engine_stat(e,ENGINE_CULLED)==1 &&
                 load8(pixel(e,80,60)+1)==255 && !engine_pick(e,80,60),"shared frustum, no stock picking on GPU geometry");
    check_engine(engine_recover(e),"recreate device from retained descriptors");frame(e);
    check_engine(engine_stat(e,ENGINE_GEOMETRY_BYTES)==102 && load8(pixel(e,80,60)+1)==255 &&
                 load8(pixel(e,80,10)+2)==112,"recovery restores current data");
    check_engine(engine_resize(e,192,144),"resize programmable attachments");frame(e);
    check_engine(!engine_stat(e,ENGINE_GEOMETRY_BYTES) && load8(pixel(e,96,72)+1)==255,"resized without rebuilding geometry");
    let shot=engine_buffer(192*144*4);
    check_engine(engine_photo_samples(e)==1 && !engine_expose(e,shot,4,0,0,0) &&
                 engine_expose(e,shot,ENGINE_AUTO,0,0,0) && en_equal(shot,engine_rgba(e),192*144*4),
                 "an automatic capture saves the programmable image without a stock lens pass");
    engine_buffer_free(shot,192*144*4);
    engine_close(e);engine_buffer_free(s,200);return 1;
}

fn check_program_lighting(){
    let e=fixture(160,120,16,ENGINE_GL);let s=engine_buffer(224);
    check_engine(paint_lighting(e,s),"built-in and custom lit planes");
    let left=load64(s);let right=load64(s+8);let caster=load64(s+16);
    check_engine(!engine_instance(e,left,ENGINE_UPRIGHT,0,0) &&
                 !engine_surface_shader(e,right,0) && !engine_surface_shader(e,left,65) &&
                 !engine_shadow_shader(e,left,65) && !engine_shadow_region(e,0,0,0,-1),
                 "reject incompatible caster and material layouts");
    frame(e);
    let dark=load8(pixel(e,44,60));let lit=load8(pixel(e,116,60));
    check_engine(dark<65 && lit>135 && engine_stat(e,ENGINE_DRAW_CALLS)==5 &&
                 engine_stat(e,ENGINE_SHADOW_UPDATES)==1,"soft key shadow and custom surface");
    frame(e);
    check_engine(!engine_stat(e,ENGINE_UPLOAD_BYTES) && !engine_stat(e,ENGINE_DRAW_CALLS) &&
                 !engine_stat(e,ENGINE_SHADOW_UPDATES),"idle lights and cached depth");
    engine_flags(e,caster,ENGINE_NO_SHADOW);frame(e);
    check_engine(load8(pixel(e,44,60))>135 && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
                 engine_stat(e,ENGINE_SHADOW_UPDATES),"disable casting without replacing geometry");
    engine_emitter(e,1,1200,0,800,0xff0802,1800,120,600);frame(e);
    let hot=pixel(e,116,60);
    check_engine(load8(hot)>lit+35 && load8(hot+1)<lit+15 && load8(pixel(e,44,60))<lit+10 &&
                 !engine_stat(e,ENGINE_SHADOW_UPDATES) && engine_stat(e,ENGINE_UPLOAD_BYTES)==544,
                 "one local light changes only the frame block and nearby pixels");
    check_engine(engine_softbox(e,1,1200,0,800,1200,0,0,460,340,0,0x0545ff,1800,800),
                 "replace a point source with an aimed rectangle");frame(e);
    let cool=pixel(e,116,60);
    check_engine(load8(cool+2)>load8(cool)+45 && !engine_stat(e,ENGINE_SHADOW_UPDATES) &&
                 engine_stat(e,ENGINE_UPLOAD_BYTES)==544,"softbox direction, area and colour reach the shader");
    engine_emitter(e,1,0,0,0,0,0,0,0);engine_flags(e,caster,0);
    engine_sun(e,-1,0,1,240,900);frame(e);
    check_engine(load8(pixel(e,44,60))>135 && load8(pixel(e,98,60))<65 &&
                 engine_stat(e,ENGINE_SHADOW_UPDATES),"sun direction moves shadow onto custom shader");
    check_engine(engine_studio(e),"bind lighting atlas");frame(e);
    check_engine(engine_stat(e,ENGINE_TEXTURE_BYTES)==1048576 && load8(pixel(e,44,60))>160,
                 "studio probe contributes to reflected light");
    check_engine(paint_maps(e,caster,0),"bind albedo, normal and ORM");frame(e);
    let tint=pixel(e,67,60);
    check_engine(load8(tint)>load8(tint+2)+80 && engine_stat(e,ENGINE_TEXTURE_BYTES)==48 &&
                 !engine_stat(e,ENGINE_SHADOW_UPDATES),"material maps share cached depth");
    check_engine(paint_maps(e,caster,1),"swap the albedo map");frame(e);
    tint=pixel(e,67,60);
    check_engine(load8(tint+2)>load8(tint)+80 && engine_stat(e,ENGINE_TEXTURE_BYTES)==16 &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES),"retain the other two maps");
    let base=load8(tint+1);let blueMap=load8(tint+2);
    check_engine(paint_glow(e,caster),"apply a custom finish to an existing UV mesh");frame(e);
    tint=pixel(e,67,60);
    check_engine(load8(tint+1)>base+80 && load8(tint+2)==blueMap &&
                 !engine_stat(e,ENGINE_UPLOAD_BYTES) && !engine_stat(e,ENGINE_SHADOW_UPDATES),
                 "effect retains all maps, geometry and depth");
    check_engine(engine_surface_shader(e,caster,0),"restore stock material");frame(e);
    check_engine(load8(pixel(e,67,60)+1)==base && !engine_stat(e,ENGINE_SHADOW_UPDATES),
                 "restore the original colour and reuse its shadow");
    check_engine(engine_sky(e,90000,0,0) && engine_tint(e,left,0x33a0ff),"edit probe yaw and tint");frame(e);
    let blue=pixel(e,44,60);
    check_engine(load8(blue)+60<load8(blue+2) && !engine_stat(e,ENGINE_TEXTURE_BYTES) &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES),"edit a material without reuploading the atlas");
    check_engine(engine_set_material(e,left,engine_pbr(e,0xffffff,800,200,600,0,0)) &&
                 engine_tint(e,left,-1) && engine_shadow_region(e,0,0,0,2800),"polished metal and local shadow volume");
    frame(e);let sample=load8(pixel(e,44,60));
    check_engine(engine_recover(e),"recreate a lit device");frame(e);
    check_engine(load8(pixel(e,44,60))==sample && engine_stat(e,ENGINE_SHADOW_UPDATES) &&
                 engine_stat(e,ENGINE_TEXTURE_BYTES)==1048576+48,"lights, maps, depth and probe survive device loss");
    engine_clear_environment(e);engine_effects(e,0,0,350);frame(e);
    check_engine(!load64(engine_packet(e)+24) && engine_stat(e,ENGINE_DRAW_CALLS)==3 &&
                 load8(pixel(e,116,60))<120,"disable shadows and lower exposure");
    engine_close(e);engine_buffer_free(s,224);
    return check_program_defaults();
}

fn check_program_defaults(){
    // No effects, sun or probe calls. Use the same primitives, material
    // and transforms as a stock scene, with custom layers enabled.
    let e=engine_create(192,144,16,ENGINE_GL);
    check_engine(e && engine_passes(e),"default programmable scene");
    let sphere=engine_sphere(e,1140,48);let metal=engine_pbr(e,0xaac6e8,880,240,240,0,0);
    let group=engine_group(e,0);let ball=engine_add(e,group,sphere,metal);
    let v=engine_buffer(96);
    check_engine(ball && engine_sphere(e,1140,48)==sphere && !engine_stream(e,sphere,v,3,1),
                 "owned UV mesh keeps its identity and storage");
    check_engine(!engine_set_material(e,ball,engine_surface(e,0x444444,90,0,0,0)),
                 "unsupported blend cannot silently replace an opaque finish");
    frame(e);
    check_engine(engine_stat(e,ENGINE_TEXTURE_BYTES)==1048576 && engine_stat(e,ENGINE_SHADOW_UPDATES)==1 &&
                 engine_stat(e,ENGINE_DRAW_CALLS)==2 && load8(pixel(e,96,72)+2)>48,
                 "default metal gets the studio and shadow map");
    frame(e);
    check_engine(!engine_stat(e,ENGINE_UPLOAD_BYTES) && !engine_stat(e,ENGINE_DRAW_CALLS),
                 "automatic studio settles");
    check_engine(engine_sun(e,-4,8,5,260,0),"turn off the sun");frame(e);
    check_engine(!load64(engine_packet(e)+24) && !engine_stat(e,ENGINE_SHADOW_UPDATES),
                 "turning off a stationary sun releases its map");
    check_engine(engine_sun(e,-4,8,5,260,760),"restore the sun");frame(e);
    check_engine(engine_stat(e,ENGINE_SHADOW_UPDATES) && !engine_stat(e,ENGINE_TEXTURE_BYTES),
                 "restore depth without reloading the studio");
    engine_vertex(v,0,-800,-800,0,0,0,1000,0,0);engine_vertex(v,1,800,-800,0,0,0,1000,1000,0);
    engine_vertex(v,2,0,800,0,0,0,1000,500,1000);
    let mesh=engine_dynamic_mesh(e,v,3);
    check_engine(mesh && engine_set_mesh(e,ball,mesh),"compatible UV geometry swap");frame(e);
    engine_vertex(v,2,400,800,0,0,0,1000,500,1000);
    check_engine(engine_update_mesh(e,mesh,v,3),"update a dynamic UV mesh");frame(e);
    check_engine(engine_stat(e,ENGINE_GEOMETRY_BYTES)==96 && engine_stat(e,ENGINE_SHADOW_UPDATES),
                 "only the changed primitive and depth refresh");
    check_engine(engine_remove(e,group),"remove all casters");frame(e);
    check_engine(!load64(engine_packet(e)+24) && !engine_stat(e,ENGINE_DRAW_CALLS),
                 "a removed subtree retains no depth programs");
    engine_close(e);engine_buffer_free(v,96);return check_program_parity();
}

// Changing only the scene mode should leave the opaque material intact.
// Compare the sphere's interior, avoiding driver-specific edge coverage.
fn check_program_parity(){
    let bytes=160*120*3;let both=engine_buffer(2*bytes);
    check_engine(both,"material comparison buffers");
    let pass=0;
    while pass<2 {
        let e=fixture(160,120,16,ENGINE_GL);
        check_engine((!pass || engine_passes(e)) && engine_effects(e,0,0,1000) &&
                     engine_camera(e,0,350,3800,0,0,0,3100000,30,64000) && engine_studio(e) &&
                     engine_softbox(e,1,1200,0,2000,0,0,0,460,340,0,0x0545ff,4300,800),
                     "same camera, probe, sun and softbox in either renderer");
        let mat=engine_pbr(e,0x9caabb,580,260,680,0,0);
        check_engine(engine_add(e,0,engine_sphere(e,930,72),mat),"coated sphere");frame(e);
        check_engine(engine_read_rgb8(e,both+pass*bytes,bytes),"read the material comparison");
        engine_close(e);pass=pass+1;
    }
    let error=0;let total=0;let y=34;
    while y<86 {
        let at=both+(y*160+54)*3;let end=at+52*3;
        while at<end {
            let a=load8(at);let b=load8(at+bytes);
            total=total+a;error=error+render__abs(a-b);at=at+1;
        }
        y=y+1;
    }
    check_engine(total>52*52*3*75 && error<52*52*3,"stock and programmable lighting agree within one level on average");
    engine_buffer_free(both,bytes*2);return 1;
}
