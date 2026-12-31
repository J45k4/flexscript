import "programs.flex";

fn check_programs(){
    let soft=fixture(160,120,16,ENGINE_SOFTWARE);
    check_engine(!engine_passes(soft),"no programmable device in software mode");
    engine_close(soft);
    let e=fixture(160,120,16,ENGINE_GL);let s=engine_buffer(200);
    check_engine(paint_init(e,s),"create typed scene");
    let a=load64(s);let b=load64(s+8);let group=load64(s+16);
    let screen=load64(s+24);let triangle=load64(s+32);
    check_engine(!engine_passes(e) && !engine_box(e,400,200,100) && !engine_add(e,0,triangle,1),"only one scene layout");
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
