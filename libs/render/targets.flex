// Native GL. Color targets own their color texture and a fallback depth/stencil buffer.
fn render_hdr_target(d,w,h) {
    if !render_live(d) || render_is_webgpu(d) {return gui__fail("HDR targets require native GL");}
    return render__make_color_fbo(d,w,h,0x881a);
}
// Replace depth/stencil with a borrowed depth target for the opaque pass.
// Detach before sampling the depth texture while drawing into the color target.
fn render_color_depth(color,depth) {
    if !color || !load64(color+16) || color==depth {return 0;}
    let d=load64(color);if !render_live(d) {return 0;}
    if depth && (load64(depth)!=d || !load64(depth+16) || load64(depth+24)!=load64(color+24) || load64(depth+32)!=load64(color+32)) {return gui__fail("Incompatible depth attachment");}
    render_gl(d,"glBindFramebuffer",0x8d40,load64(color+16),0,0,0,0);
    if depth {
        render_gl(d,"glFramebufferRenderbuffer",0x8d40,0x821a,0x8d41,0,0,0);
        render_gl(d,"glFramebufferTexture2D",0x8d40,0x8d00,0x0de1,load64(depth+8),0,0);
    }else {
        render_gl(d,"glFramebufferRenderbuffer",0x8d40,0x821a,0x8d41,load64(color+40),0,0);
    }
    return render_gl(d,"glCheckFramebufferStatus",0x8d40,0,0,0,0,0)==0x8cd5;
}

// Attach a second, borrowed color texture for fragment output location 1.
// Passing zero restores the single-output configuration.
fn render_color_aux(color,aux) {
    if !color || !load64(color+16) || color==aux {return 0;}
    let d=load64(color);if !render_live(d) {return 0;}
    let id=0;
    if aux {
        if load64(aux)!=d || !load64(aux+16) || load64(aux+24)!=load64(color+24) || load64(aux+32)!=load64(color+32) {return 0;}
        id=render_target_texture(aux);
    }
    let fbo=load64(color+16);
    render_gl(d,"glNamedFramebufferTexture",fbo,0x8ce1,id,0,0,0);
    let list=load64(d+24);gui__put32(list,0x8ce0);gui__put32(list+4,0x8ce1);
    render_gl(d,"glNamedFramebufferDrawBuffers",fbo,1+(id!=0),list,0,0,0);
    return render_gl(d,"glCheckNamedFramebufferStatus",fbo,0x8d40,0,0,0,0)==0x8cd5;
}

// Tightly packed, repeating R8 volume. The 4-byte alignment also works with
// the default GL unpack state. Caller supplies side^3 bytes.
fn render_volume_r8(d,side,data,bytes) {
    if !render_live(d) || render_is_webgpu(d) || !data || side<4 || side>512 || side%4 || bytes<side*side*side {return 0;}
    let word=load64(d+24);gui__put32(word,0);
    render_gl(d,"glCreateTextures",0x806f,1,word,0,0,0);
    let tex=render_track(d,4,gui__u32(word));if !tex {return 0;}
    render_gl(d,"glTextureStorage3D",tex,1,0x8229,side,side,side);
    render_gl(d,"glTextureParameteri",tex,0x2801,0x2601,0,0,0);
    let args=gui__zero(alloc(88),88);store64(args,tex);
    store64(args+40,side);store64(args+48,side);store64(args+56,side);
    store64(args+64,0x1903);store64(args+72,0x1401);store64(args+80,data);
    let state=alloc(64);render__tight_pixels(d,state,0,0);
    // 3D uploads also honor UNPACK_IMAGE_HEIGHT and UNPACK_SKIP_IMAGES.
    render_gl(d,"glGetIntegerv",0x806e,word,0,0,0,0);let image_height=gui__u32(word);
    render_gl(d,"glGetIntegerv",0x806d,word,0,0,0,0);let skip_images=gui__u32(word);
    render_gl(d,"glPixelStorei",0x806e,0,0,0,0,0);
    render_gl(d,"glPixelStorei",0x806d,0,0,0,0,0);
    let result=ffi_call_words(gui_gl_cached_proc(load64(d),"glTextureSubImage3D"),args);
    render_gl(d,"glPixelStorei",0x806e,image_height,0,0,0,0);
    render_gl(d,"glPixelStorei",0x806d,skip_images,0,0,0,0);
    render__tight_pixels(d,state,0,1);syscall(11,state,64,0,0,0,0);syscall(11,args,88,0,0,0,0);
    if result== -10001 || result== -10002 || result== -10003 {render_texture_close(d,tex);return 0;}
    return tex;
}
