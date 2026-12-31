// The same application functions compile into desktop GLSL, GLSL ES and
// WGSL. The first layer reads an image, two retained instances cover part
// of it, then the final layer samples the scene with red and blue swapped.
struct PaintVertex { position: vec4f, uv: vec2f }
struct PaintPixel { color: vec4f, depth: f32 }
struct PaintDraw { variant: vec4i, transform: mat4f }
uniform paintDraw: PaintDraw binding(8);
texture paintScene binding(1);
fn paintCorner(vertex_index: u32) -> PaintVertex {
    let uv=vec2f(select(0.0,2.0,vertex_index==1u),select(0.0,2.0,vertex_index==2u));
    return PaintVertex(vec4f(uv*2.0-1.0,0.0,1.0),uv);
}
fn paintPaper(p: PaintVertex, tone: Uniform<vec4f>, ink: Texture2D) -> PaintPixel {
    let red=texture_load(ink,vec2i(1,0),0).r;
    return PaintPixel(vec4f(red,p.uv.y,0.0,1.0)*tone,0.85);
}
fn paintMark(pos: vec3f, normal: vec3f, tint: vec4f, tag: f32, origin: vec4f, bearing: vec4f) -> vec4f {
    return vec4f(origin.xy+pos.xy*origin.w,0.0,1.0);
}
fn paintGreen() -> vec4f {
    return vec4f(0.0,1.0,f32(paintDraw.variant.x)*0.25,1.0);
}
fn paintSwap(p: PaintVertex) -> vec4f {
    let uv=p.uv;
    if origin_top_left() {uv.y=1.0-uv.y;}
    let c=sample_level(paintScene,uv,0.0);
    return vec4f(c.bgr,1.0);
}

// Test-owned backing stores stay alive across recovery and reattachment.
fn paint_init(e,s){
    if !engine_passes(e) || !engine_camera(e,0,0,3000,0,0,0,1400000,10,20000) {return 0;}
    let paper=engine_pipeline(e,paintCorner,paintPaper);
    let mark=engine_pipeline(e,paintMark,paintGreen);
    let finish=engine_pipeline(e,paintCorner,paintSwap);
    let tone=s+64;en_f4(tone,2,1,2,2,2);
    let ink=s+80;store8(ink+1,192);
    if !engine_block(e,0,tone,16) || !engine_image(e,0,ink,3,2,1,0) || !engine_scene_image(e,1) {return 0;}
    let vertices=s+96;
    en_f4(vertices,-2,-2,0,0,10);en_f4(vertices+32,2,-2,0,0,10);en_f4(vertices+64,0,2,0,0,10);
    let indices=s+192;store8(indices+2,1);store8(indices+4,2);
    let screen=engine_geometry(e,ENGINE_GENERATED,0,3,0,0,0,0);
    let triangle=engine_geometry(e,ENGINE_XYZ_NORMAL_RGBA_TAG,vertices,3,indices,3,2,300);
    let group=engine_group(e,0);
    let background=engine_drawable(e,0,paper,screen,0,ENGINE_WRITE|ENGINE_TEST,0);
    let a=engine_drawable(e,group,mark,triangle,1,ENGINE_WRITE|ENGINE_TEST,1);
    let b=engine_drawable(e,group,mark,triangle,1,ENGINE_WRITE|ENGINE_TEST,1);
    let output=engine_drawable(e,0,finish,screen,2,ENGINE_OUTPUT,0);
    if !group || !engine_flags(e,background,ENGINE_NO_CULL) || !engine_flags(e,output,ENGINE_NO_CULL) ||
       !engine_position(e,a,-500,0,0) || !engine_position(e,b,500,0,0) ||
       !engine_instance(e,a,ENGINE_UPRIGHT,1,0) || !engine_instance(e,b,ENGINE_UPRIGHT,2,0) {return 0;}
    en_vec(s,a,b,group);en_vec(s+24,screen,triangle,background);store64(s+48,output);
    return 1;
}

// Two adjacent planes. Left uses the zero-shader helper, right a typed
// game material. Sunlight from +X projects a small blocker onto the left.
fn testLitPixel(v: EngineVertex) -> vec4f {
    return vec4f(engine_lit(v.world,v.normal,v.colour,0.82,0.0),1.0);
}
fn testGlowPixel(v: EngineVertex) -> vec4f {
    let light=engine_material_radiance(v);
    return vec4f(engine_display(light + vec3f(0.0,1.8,0.0)),1.0);
}
fn paint_glow(e,node){
    let program=engine_pipeline(e,engine_uv_vertex,testGlowPixel);
    return program && engine_surface_shader(e,node,program);
}
fn paint_lighting(e,s){
    if !engine_passes(e) || !engine_camera(e,0,0,3000,0,0,0,1500000,10,20000) ||
       !engine_effects(e,ENGINE_SHADOW,512,1000) || !engine_sun(e,1,0,1,240,900) ||
       !engine_sun_radius(e,35) {return 0;}
    let v=s+32;let i=0;
    while i<6 {
        let p=v+i*32;
        let x= -1200;let y= -1200;
        if i==1 || i==2 || i==4 {x=1200;}
        if i==2 || i==4 || i==5 {y=1200;}
        en_f4(p,x,y,0,0,1000);render_float(p+16,0,1);render_float(p+20,1,1);
        store8(p+24,148);store8(p+25,148);store8(p+26,148);store8(p+27,255);
        i=i+1;
    }
    let mesh=engine_geometry(e,ENGINE_XYZ_NORMAL_RGBA_TAG,v,6,0,0,0,1800);
    let matte=engine_material(e,0xffffff);
    let left=engine_lit_mesh(e,0,mesh,matte,0);
    let right=engine_drawable(e,0,engine_pipeline(e,engine_mesh_vertex,testLitPixel),mesh,0,ENGINE_TEST|ENGINE_WRITE,0);
    // The usual engine_add path and ordinary UV primitives share the
    // scene with the application-owned coloured vertices above.
    let caster=engine_add(e,0,engine_box(e,2400,2400,32),matte);
    en_vec(s,left,right,caster);store64(s+24,mesh);
    return left && right && caster && engine_position(e,left,-1200,0,0) &&
           engine_position(e,right,1200,0,0) && engine_scale(e,caster,250) &&
           engine_position(e,caster,-300,0,900);
}
fn paint_tile(e,v,rgba) {
    let word=rgba|(rgba<<32);
    store64(v,word);store64(v+8,word);
    return engine_texture(e,v,2,2);
}
fn paint_maps(e,caster,blue) {
    let v=engine_buffer(16);if !v {return 0;}
    let rgba=0xff1616f0;if blue {rgba=0xfff06216;}
    let albedo=paint_tile(e,v,rgba);let normal=paint_tile(e,v,0xffff8080);
    let orm=paint_tile(e,v,0xff13daff);engine_buffer_free(v,16);
    let m=engine_pbr(e,0xffffff,120,670,0,0,albedo);
    m=engine_brush(e,engine_maps(e,m,normal,orm),130);
    return albedo && normal && orm && engine_set_material(e,caster,m);
}
