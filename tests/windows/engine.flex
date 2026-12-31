import "engine";

fn check_capture(e,path) {
    h_assert(engine_capture(e,path),"PNG capture");
    let data=h_read(path);let size=h_file_size;
    let ctx=image_context_scalar();let image=image_decode(ctx,data,size);
    let bytes=engine_width(e)*engine_height(e)*4;
    h_assert(image && image_width(image)==engine_width(e) && image_height(image)==engine_height(e) &&
             bytes_common_prefix(image_pixels(image),engine_rgba(e),bytes)==bytes,
             "saved PNG matches the rendered frame");
    image_free(image);image_context_free(ctx);return 1;
}

fn main(argc,argv) {
    let e=engine_create(96,80,4,ENGINE_AUTO);
    h_assert(e && (engine_backend(e)==ENGINE_GL || engine_backend(e)==ENGINE_SOFTWARE),"Windows AUTO device");
    engine_profile(e,ENGINE_FULL,16667);
    engine_effects(e,ENGINE_OCCLUSION,128,1000);
    let id=engine_add(e,0,engine_box(e,900,900,900),engine_material(e,0xf5c03a));
    h_assert(id && engine_render(e) && engine_pick(e,48,40)==id,"retained scene and picking");
    let pixels=engine_rgba(e);
    h_assert(pixels && (load64(pixels)&0xffffff)!=(load64(pixels+4*(40*96+48))&0xffffff),"box readback");
    h_assert(engine_render(e) && !engine_stat(e,ENGINE_TRANSFORMS) &&
             !engine_stat(e,ENGINE_PACKED_BYTES),"idle scene");
    h_assert(engine_position(e,id,100,0,0) && engine_render(e) &&
             engine_stat(e,ENGINE_TRANSFORMS)==1 && engine_stat(e,ENGINE_PACKED_BYTES)==80,"one moving box");
    let i=1;
    while i<argc {
        let arg=load64(argv+i*8);
        if h_equal(arg,"--gl") {h_assert(engine_backend(e)==ENGINE_GL,"OpenGL 4.5 required");}
        else {check_capture(e,arg);}
        i=i+1;
    }
    h_assert(engine_load_model(e,0,"tests\\assets\\fixtures\\concave.obj") && engine_count(e)==4,"Windows OBJ sidecar");
    h_print(1,"Windows engine passed\n");
    engine_close(e);gui_quit();return 0;
}
