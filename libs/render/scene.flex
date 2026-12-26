import "../../lib/ffi-words.flex";
// Materials own arbitrary shader programs. Pass 0 = opaque, 1 = alpha, 2 =
// depth-only. A depth variant may use its own vertex shader for deformation.
fn render_material(d,vertex,fragment) {
    let program=render_program(d,vertex,fragment);if !program {return 0;}
    let m=gui__zero(alloc(72),72);store64(m,d);store64(m+8,program);store64(m+32,1);store64(m+48,1);store64(m+56,1);return m;
}
fn render_depth_variant(m,vertex,fragment) {
    if !m || !load64(m+8) {return gui__fail("Material is closed");}
    let p=render_program(load64(m),vertex,fragment);if !p {return 0;}
    if load64(m+16) {render_delete(load64(m),1,load64(m+16));}store64(m+16,p);return 1;
}
fn render_material_state(m,alpha,cull) {
    if !m || !load64(m+8) {return 0;}store64(m+24,alpha!=0);store64(m+32,cull!=0);return 1;
}
// Native blend factors for transparent pass 1. Legacy material_state selects straight alpha.
fn render_material_blend(m,mode) {
    if !m || !load64(m+8) || mode<0 || mode>3 {return 0;}
    if mode>1 && render_is_webgpu(load64(m)) {return gui__fail("Extended blending needs native GL");}
    store64(m+24,mode);return 1;
}
fn render_material_depth(m,test,write) {
    if !m || !load64(m+8) {return 0;}store64(m+48,test!=0);store64(m+56,write!=0);return 1;
}
fn render_material_bind(m,pass) {
    if !m || !load64(m+8) || pass<0 || pass>2 {return gui__fail("Invalid material pass");}
    let d=load64(m);if !render_live(d) {return 0;}
    let p=load64(m+8);if pass==2 {p=load64(m+16);if !p {return gui__fail("Material has no depth shader variant");}}
    if render_is_webgpu(d) {
        render__wgpu_call("wgpu_bind_program",load64(d+56),p,0,0,0,0);
        render__wgpu_call("wgpu_state",load64(d+56),1,load64(m+48),0,0,0);
        render__wgpu_call("wgpu_state",load64(d+56),4,load64(m+32),0,0,0);
        if pass==1 && load64(m+24) {
            render__wgpu_call("wgpu_state",load64(d+56),0,1,0,0,0);
            render__wgpu_call("wgpu_state",load64(d+56),2,0,0,0,0);
        }else {
            render__wgpu_call("wgpu_state",load64(d+56),0,0,0,0,0);
            render__wgpu_call("wgpu_state",load64(d+56),2,load64(m+56),0,0,0);
        }
        return 1;
    }
    render_gl(d,"glUseProgram",p,0,0,0,0,0);
    if load64(m+48) {render_gl(d,"glEnable",0x0b71,0,0,0,0,0);}else {render_gl(d,"glDisable",0x0b71,0,0,0,0,0);}
    if load64(m+32) {render_gl(d,"glEnable",0x0b44,0,0,0,0,0);}else {render_gl(d,"glDisable",0x0b44,0,0,0,0,0);}
    if pass==1 && load64(m+24) {
        let src=0x0302;let dst=0x0303;
        if load64(m+24)==2 {dst=1;}
        if load64(m+24)==3 {src=1;}
        render_gl(d,"glEnable",0x0be2,0,0,0,0,0);render_gl(d,"glBlendFunc",src,dst,0,0,0,0);render_gl(d,"glDepthMask",0,0,0,0,0,0);
    }else {render_gl(d,"glDisable",0x0be2,0,0,0,0,0);render_gl(d,"glDepthMask",load64(m+56),0,0,0,0,0);}return 1;
}
fn render_fullscreen(m,pass) {
    if !render_material_bind(m,pass) {return 0;}
    let d=load64(m);let vao=load64(d+48);
    if !vao {vao=render_array(d);if !vao {return 0;}store64(d+48,vao);}
    return render_draw(d,vao,4,0,3);
}
fn render_uniform(m,pass,name) {
    if !m || !load64(m+8) || pass<0 || pass>2 {return -1;}
    let p=load64(m+8);if pass==2 {p=load64(m+16);}if !p {return -1;}
    let result=render_gl(load64(m),"glGetUniformLocation",p,name,0,0,0,0)&4294967295;
    if result==4294967295 {return -1;}return result;
}
fn render_matrix(m,pass,name,matrix) {
    if !matrix || !render_material_bind(m,pass) {return 0;}
    let location=render_uniform(m,pass,name);if location<0 {return gui__fail("Required matrix uniform is missing");}
    render_gl(load64(m),"glUniformMatrix4fv",location,1,0,matrix,0,0);return 1;
}
fn render_texture(m,pass,name,unit,target,texture) {
    if unit<0 || unit>15 || !render_material_bind(m,pass) {return 0;}
    let d=load64(m);
    if render_is_webgpu(d) {
        render__wgpu_call("wgpu_bind_texture",load64(d+56),unit,texture,0,0,0);
        return 1;
    }
    let location=render_uniform(m,pass,name);if location<0 {return gui__fail("Required texture uniform is missing");}
    render_gl(d,"glActiveTexture",0x84c0+unit,0,0,0,0,0);
    render_gl(d,"glBindTexture",target,texture,0,0,0,0);render_gl(d,"glUniform1i",location,unit,0,0,0,0);return 1;
}
// Named uniform blocks work with compiler-generated sw_blockN names and with
// caller-written GLSL. Storage is reused by binding across material variants.
fn render_block_update(m,pass,name,binding,data,bytes) {
    if !m || !load64(m+8) || pass<0 || pass>2 || !data || binding<0 || binding>31 || bytes<1 || bytes>65536 {return 0;}
    let d=load64(m);if !render_live(d) {return 0;}
    let program=load64(m+8);if pass==2 {program=load64(m+16);if !program {return 0;}}
    if render_is_webgpu(d) {
        render__wgpu_call("wgpu_bind_program",load64(d+56),program,0,0,0,0);
        render__wgpu_call("wgpu_bind_block",load64(d+56),binding,data,bytes,0,0);
        return 1;
    }
    render_gl(d,"glUseProgram",program,0,0,0,0,0);
    let index=render_gl(d,"glGetUniformBlockIndex",program,name,0,0,0,0)&4294967295;
    if index==4294967295 {return gui__fail("Required uniform block is missing");}
    let required=load64(d+24);render_gl(d,"glGetActiveUniformBlockiv",program,index,0x8a40,required,0,0);
    if bytes<gui__u32(required) {return gui__fail("Uniform block data is too small");}
    let block=load64(m+40);while block && load64(block)!=binding {block=load64(block+24);}
    if !block {
        let buffer=render_buffer(d);if !buffer {return 0;}block=alloc(32);
        store64(block,binding);store64(block+8,buffer);store64(block+16,0);store64(block+24,load64(m+40));store64(m+40,block);
    }
    if !render_upload(d,load64(block+8),0x8a11,bytes,data,0x88e8) {return 0;}store64(block+16,bytes);
    render_gl(d,"glUniformBlockBinding",program,index,binding,0,0,0);render_gl(d,"glBindBufferBase",0x8a11,binding,load64(block+8),0,0,0);return 1;
}
fn render_block(m,pass,name,binding,data,bytes) {
    if !data || binding<0 || binding>31 || bytes<1 || bytes>65536 || !render_material_bind(m,pass) {return 0;}
    return render_block_update(m,pass,name,binding,data,bytes);
}
fn render_mesh(d,stride,attributes,count) {
    let vao=render_array(d);if !vao {return 0;}let buffer=render_buffer(d);
    if !buffer || !render_layout(d,vao,buffer,stride,attributes,count) {render_delete(d,3,vao);if buffer {render_delete(d,2,buffer);}return 0;}
    let m=gui__zero(alloc(48),48);store64(m,d);store64(m+8,vao);store64(m+16,buffer);store64(m+24,stride);return m;
}
fn render_colored_mesh(d) {
    let attrs=gui__zero(alloc(96),96);
    store64(attrs+8,3);store64(attrs+16,0x1406);
    store64(attrs+48,1);store64(attrs+56,4);store64(attrs+64,0x1401);
    store64(attrs+72,1);store64(attrs+80,12);
    let m=render_mesh(d,16,attrs,2);
    syscall(11,attrs,96,0,0,0,0);
    return m;
}
fn render_shaded_mesh(d) {
    let attrs=gui__zero(alloc(144),144);
    store64(attrs+8,3);store64(attrs+16,0x1406);
    store64(attrs+48,1);store64(attrs+56,4);store64(attrs+64,0x1401);
    store64(attrs+72,1);store64(attrs+80,12);
    store64(attrs+96,2);store64(attrs+104,3);store64(attrs+112,0x1406);
    store64(attrs+128,16);
    let m=render_mesh(d,28,attrs,3);
    syscall(11,attrs,144,0,0,0,0);
    return m;
}
fn render_mesh_upload(mesh,data,vertices,usage) {
    if !mesh || !load64(mesh+8) || vertices<0 || vertices>134217728/load64(mesh+24) || (vertices && !data) {return gui__fail("Invalid mesh upload");}
    if !render_upload(load64(mesh),load64(mesh+16),0x8892,vertices*load64(mesh+24),data,usage) {return 0;}
    store64(mesh+32,vertices);return 1;
}
fn render_mesh_draw_mode(mesh,material,pass,mode,first,count) {
    if !mesh || !material || load64(mesh)!=load64(material) || mode<0 || mode>6 || first<0 || count<0 || first>load64(mesh+32) || count>load64(mesh+32)-first {return gui__fail("Invalid mesh draw range or material device");}
    if !render_material_bind(material,pass) {return 0;}return render_draw(load64(mesh),load64(mesh+8),mode,first,count);
}
fn render_mesh_draw(mesh,material,pass,first,count) {
    return render_mesh_draw_mode(mesh,material,pass,4,first,count);
}
fn render_mesh_close(mesh) {
    if !mesh || !load64(mesh+8) {return 1;}render_delete(load64(mesh),3,load64(mesh+8));render_delete(load64(mesh),2,load64(mesh+16));store64(mesh+8,0);return 1;
}
fn render_material_close(m) {
    if !m || !load64(m+8) {return 1;}render_delete(load64(m),1,load64(m+8));if load64(m+16) {render_delete(load64(m),1,load64(m+16));}
    let b=load64(m+40);while b {let next=load64(b+24);render_delete(load64(m),2,load64(b+8));syscall(11,b,32,0,0,0,0);b=next;}
    store64(m+8,0);store64(m+16,0);store64(m+40,0);return 1;
}
// Depth target: device, texture, framebuffer, width, height. Uses a regular
// depth sampler, so custom shaders choose comparison and filtering themselves.
fn render_depth_target(d,width,height) {
    if width<1 || height<1 || width>8192 || height>8192 || !render_live(d) {return gui__fail("Invalid depth target dimensions");}
    let p=load64(d+24);gui__put32(p,0);render_gl(d,"glGenTextures",1,p,0,0,0,0);let texture=render_track(d,4,gui__u32(p));if !texture {return 0;}
    render_gl(d,"glBindTexture",0x0de1,texture,0,0,0,0);
    // glTexImage2D has nine arguments, supplied through the portable word FFI.
    let args=gui__zero(alloc(88),88);store64(args,0x0de1);store64(args+16,0x81a6);store64(args+24,width);store64(args+32,height);store64(args+48,0x1902);store64(args+56,0x1405);
    let function=gui_gl_cached_proc(load64(d),"glTexImage2D");let result=ffi_call_words(function,args);syscall(11,args,88,0,0,0,0);
    if result== -10001 || result== -10002 || result== -10003 {render_delete(d,4,texture);return gui__fail("Depth target allocation FFI failed");}
    render_gl(d,"glTexParameteri",0x0de1,0x2801,0x2600,0,0,0);render_gl(d,"glTexParameteri",0x0de1,0x2800,0x2600,0,0,0);
    render_gl(d,"glTexParameteri",0x0de1,0x2802,0x812f,0,0,0);render_gl(d,"glTexParameteri",0x0de1,0x2803,0x812f,0,0,0);
    gui__put32(p,0);render_gl(d,"glGenFramebuffers",1,p,0,0,0,0);let fbo=render_track(d,5,gui__u32(p));
    render_gl(d,"glBindFramebuffer",0x8d40,fbo,0,0,0,0);render_gl(d,"glFramebufferTexture2D",0x8d40,0x8d00,0x0de1,texture,0,0);
    render_gl(d,"glDrawBuffer",0,0,0,0,0,0);render_gl(d,"glReadBuffer",0,0,0,0,0,0);
    let complete=render_gl(d,"glCheckFramebufferStatus",0x8d40,0,0,0,0,0)==0x8cd5;render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
    if !complete {render_delete(d,5,fbo);render_delete(d,4,texture);return gui__fail("Depth framebuffer is incomplete");}
    let t=alloc(40);store64(t,d);store64(t+8,texture);store64(t+16,fbo);store64(t+24,width);store64(t+32,height);return t;
}
// Color + 24-bit depth/stencil FBO target compatible with render_begin and render_target_texture.
// Layout: device, texture, fbo, width, height, depth_rb, owns_texture.
fn render__make_color_fbo(d,width,height,format) {
    return render__make_fbo(d,width,height,format,1);
}
fn render__make_fbo(d,width,height,format,depth) {
    let owns_tex=format!=0;
    if width<1 || height<1 || width>8192 || height>8192 || !render_live(d) {return gui__fail("Invalid color target dimensions");}
    let p=load64(d+24);let tex=0;
    if owns_tex {
        gui__put32(p,0);render_gl(d,"glGenTextures",1,p,0,0,0,0);
        tex=render_track(d,4,gui__u32(p));if !tex {return 0;}
        render_gl(d,"glGetIntegerv",0x8069,p,0,0,0,0);let prev=gui__u32(p);
        render_gl(d,"glBindTexture",0x0de1,tex,0,0,0,0);
        render_gl(d,"glTexStorage2D",0x0de1,1,format,width,height,0);
        render_gl(d,"glTexParameteri",0x0de1,0x2801,0x2601,0,0,0);
        render_gl(d,"glTexParameteri",0x0de1,0x2800,0x2601,0,0,0);
        render_gl(d,"glTexParameteri",0x0de1,0x2802,0x812f,0,0,0);
        render_gl(d,"glTexParameteri",0x0de1,0x2803,0x812f,0,0,0);
        render_gl(d,"glBindTexture",0x0de1,prev,0,0,0,0);
    }
    let drb=0;
    if depth {
        gui__put32(p,0);render_gl(d,"glGenRenderbuffers",1,p,0,0,0,0);
        drb=render_track(d,6,gui__u32(p));
        render_gl(d,"glBindRenderbuffer",0x8d41,drb,0,0,0,0);
        render_gl(d,"glRenderbufferStorage",0x8d41,0x88f0,width,height,0,0);
        render_gl(d,"glBindRenderbuffer",0x8d41,0,0,0,0,0);
    }
    gui__put32(p,0);render_gl(d,"glGenFramebuffers",1,p,0,0,0,0);
    let fbo=render_track(d,5,gui__u32(p));
    render_gl(d,"glBindFramebuffer",0x8d40,fbo,0,0,0,0);
    if drb {render_gl(d,"glFramebufferRenderbuffer",0x8d40,0x821a,0x8d41,drb,0,0);}
    if owns_tex {
        render_gl(d,"glFramebufferTexture2D",0x8d40,0x8ce0,0x0de1,tex,0,0);
        if render_gl(d,"glCheckFramebufferStatus",0x8d40,0,0,0,0,0)!=0x8cd5 {
            render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
            render_delete(d,5,fbo);if drb {render_delete(d,6,drb);}render_delete(d,4,tex);
            return gui__fail("Color framebuffer is incomplete");
        }
    }
    render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
    let t=alloc(56);
    store64(t,d);store64(t+8,tex);store64(t+16,fbo);store64(t+24,width);store64(t+32,height);
    store64(t+40,drb);store64(t+48,owns_tex!=0);
    return t;
}
fn render_color_target(d,width,height) {
    return render__make_color_fbo(d,width,height,0x8058);
}
// A data field is an RGBA8 target without a depth buffer. Each dispatch
// overwrites its rectangle, so the unused part need not be cleared.
fn render_field(d,w,h) {return render__make_fbo(d,w,h,0x8058,0);}
fn render_field_begin(t,w,h) {
    if !t || !load64(t+16) || w<1 || h<1 || w>load64(t+24) || h>load64(t+32) {return 0;}
    let d=load64(t);
    render_gl(d,"glBindFramebuffer",0x8d40,load64(t+16),0,0,0,0);
    render_gl(d,"glViewport",0,0,w,h,0,0);
    return 1;
}
// Supply 128 scratch bytes for repeated updates without per-frame mapping.
fn render_field_upload(t,w,h,data,bytes,args) {
    if !t || !load64(t+8) || w<1 || h<1 || w>load64(t+24) || h>load64(t+32) ||
       !data || !args || bytes<w*h*4 {return 0;}
    let d=load64(t);let word=load64(d+24);
    let upload=gui_gl_cached_proc(load64(d),"glTexSubImage2D");
    if !upload {return 0;}
    render_gl(d,"glGetIntegerv",0x8069,word,0,0,0,0);
    let old=gui__u32(word);
    render_gl(d,"glBindTexture",0x0de1,load64(t+8),0,0,0,0);
    render__tight_pixels(d,args+88,0,0);
    gui__zero(args,88);
    store64(args,0x0de1);store64(args+32,w);store64(args+40,h);
    store64(args+48,0x1908);store64(args+56,0x1401);store64(args+64,data);
    let result=ffi_call_words(upload,args);
    render__tight_pixels(d,args+88,0,1);
    render_gl(d,"glBindTexture",0x0de1,old,0,0,0,0);
    return result!= -10001 && result!= -10002 && result!= -10003;
}
fn render_external_fbo(d,width,height) {
    return render__make_color_fbo(d,width,height,0);
}
fn render_external_attach(t,gl_texture) {
    if !t || !load64(t+16) || !gl_texture {return 0;}
    let d=load64(t);if !render_live(d) {return 0;}
    render_gl(d,"glBindFramebuffer",0x8d40,load64(t+16),0,0,0,0);
    render_gl(d,"glFramebufferTexture2D",0x8d40,0x8ce0,0x0de1,gl_texture,0,0);
    let complete=render_gl(d,"glCheckFramebufferStatus",0x8d40,0,0,0,0,0)==0x8cd5;
    render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
    if !complete {return gui__fail("External texture framebuffer is incomplete");}
    store64(t+8,gl_texture);return 1;
}
fn render_color_target_close(t) {
    if !t || !load64(t+16) {return 1;}
    let d=load64(t);
    render_delete(d,5,load64(t+16));
    if load64(t+40) {render_delete(d,6,load64(t+40));}
    if load64(t+48) && load64(t+8) {render_delete(d,4,load64(t+8));}
    store64(t+8,0);store64(t+16,0);store64(t+40,0);return 1;
}
fn render_blit_target(d,src_target,sx,sy,sw,sh,dst_target,dx,dy,dw,dh) {
    if !render_live(d) || sw<1 || sh<1 || dw<1 || dh<1 {return 0;}
    if render_is_webgpu(d) {return 1;}
    let blit=gui_gl_cached_proc(load64(d),"glBlitFramebuffer");
    if !blit {return gui__fail("glBlitFramebuffer unavailable");}
    let src_fbo=0;let dst_fbo=0;
    if src_target {
        if load64(src_target)!=d || !load64(src_target+16) {return gui__fail("Invalid blit source target");}
        src_fbo=load64(src_target+16);
    }else {
        render__msaa_resolve(d);
    }
    if dst_target {
        if load64(dst_target)!=d || !load64(dst_target+16) {return gui__fail("Invalid blit destination target");}
        dst_fbo=load64(dst_target+16);
    }
    render_gl(d,"glBindFramebuffer",0x8ca8,src_fbo,0,0,0,0);
    render_gl(d,"glBindFramebuffer",0x8ca9,dst_fbo,0,0,0,0);
    let args=gui__zero(alloc(88),88);
    store64(args,sx);store64(args+8,sy);store64(args+16,sx+sw);store64(args+24,sy+sh);
    store64(args+32,dx);store64(args+40,dy);store64(args+48,dx+dw);store64(args+56,dy+dh);
    store64(args+64,0x4000);store64(args+72,0x2601);
    let res=ffi_call_words(blit,args);
    syscall(11,args,88,0,0,0,0);
    render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
    return res!= -10001 && res!= -10002 && res!= -10003;
}
fn render__msaa_ensure(d,width,height) {
    let samples=load64(d+72);
    if samples<=1 || render_is_webgpu(d) || load64(d+64) {return 0;}
    let fbo=load64(d+80);
    if fbo && load64(d+104)==width && load64(d+112)==height {return fbo;}
    let old_crb=load64(d+88);if old_crb {render_delete(d,6,old_crb);store64(d+88,0);}
    let old_drb=load64(d+96);if old_drb {render_delete(d,6,old_drb);store64(d+96,0);}
    let p=load64(d+24);
    if !fbo {
        gui__put32(p,0);render_gl(d,"glGenFramebuffers",1,p,0,0,0,0);
        fbo=render_track(d,5,gui__u32(p));store64(d+80,fbo);
    }
    gui__put32(p,0);render_gl(d,"glGenRenderbuffers",1,p,0,0,0,0);let crb=render_track(d,6,gui__u32(p));
    gui__put32(p,0);render_gl(d,"glGenRenderbuffers",1,p,0,0,0,0);let drb=render_track(d,6,gui__u32(p));
    if !fbo || !crb || !drb {
        if crb {render_delete(d,6,crb);}
        if drb {render_delete(d,6,drb);}
        if fbo {render_delete(d,5,fbo);store64(d+80,0);}
        store64(d+72,1);return 0;
    }
    render_gl(d,"glGetError",0,0,0,0,0,0);
    render_gl(d,"glBindRenderbuffer",0x8d41,crb,0,0,0,0);
    render_gl(d,"glRenderbufferStorageMultisample",0x8d41,samples,0x8058,width,height,0);
    render_gl(d,"glBindRenderbuffer",0x8d41,drb,0,0,0,0);
    render_gl(d,"glRenderbufferStorageMultisample",0x8d41,samples,0x88f0,width,height,0);
    render_gl(d,"glBindFramebuffer",0x8d40,fbo,0,0,0,0);
    render_gl(d,"glFramebufferRenderbuffer",0x8d40,0x8ce0,0x8d41,crb,0,0);
    render_gl(d,"glFramebufferRenderbuffer",0x8d40,0x821a,0x8d41,drb,0,0);
    let complete=render_gl(d,"glCheckFramebufferStatus",0x8d40,0,0,0,0,0)==0x8cd5;
    let err=render_gl(d,"glGetError",0,0,0,0,0,0);
    if !complete || err {
        render_gl(d,"glBindRenderbuffer",0x8d41,0,0,0,0,0);
        render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
        render_delete(d,6,crb);render_delete(d,6,drb);render_delete(d,5,fbo);
        store64(d+80,0);store64(d+88,0);store64(d+96,0);store64(d+104,0);store64(d+112,0);
        store64(d+72,1);return 0;
    }
    render_gl(d,"glBindRenderbuffer",0x8d41,crb,0,0,0,0);
    gui__put32(p,0);render_gl(d,"glGetRenderbufferParameteriv",0x8d41,0x8cab,p,0,0,0);
    let actual=gui__u32(p);if actual>1 {store64(d+72,actual);}
    render_gl(d,"glBindRenderbuffer",0x8d41,0,0,0,0,0);
    store64(d+88,crb);store64(d+96,drb);store64(d+104,width);store64(d+112,height);
    return fbo;
}
fn render__msaa_resolve(d) {
    if !d || render_is_webgpu(d) || load64(d+64) || !load64(d+80) || !load64(d+120) {return 1;}
    let w=load64(d+104);let h=load64(d+112);
    let blit=gui_gl_cached_proc(load64(d),"glBlitFramebuffer");
    if !blit || w<1 || h<1 {store64(d+120,0);return 0;}
    render_gl(d,"glBindFramebuffer",0x8ca8,load64(d+80),0,0,0,0);
    render_gl(d,"glBindFramebuffer",0x8ca9,0,0,0,0,0);
    let args=gui__zero(alloc(88),88);
    store64(args+16,w);store64(args+24,h);
    store64(args+48,w);store64(args+56,h);
    store64(args+64,0x4000);store64(args+72,0x2600);
    ffi_call_words(blit,args);
    syscall(11,args,88,0,0,0,0);
    render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
    store64(d+120,0);return 1;
}
fn render_begin(d,target,width,height) {
    if !render_live(d) || width<1 || height<1 {return 0;}
    if render_is_webgpu(d) {
        return render__wgpu_call("wgpu_begin",load64(d+56),width,height,0,0,0)!=0;
    }
    let fbo=0;
    if target {
        if load64(target)!=d || !load64(target+16) {return gui__fail("Invalid render target");}
        fbo=load64(target+16);width=load64(target+24);height=load64(target+32);
    }else {
        let mfbo=render__msaa_ensure(d,width,height);
        if mfbo {fbo=mfbo;store64(d+120,1);}else {store64(d+120,0);}
    }
    render_gl(d,"glBindFramebuffer",0x8d40,fbo,0,0,0,0);render_gl(d,"glViewport",0,0,width,height,0,0);
    render_gl(d,"glDepthMask",1,0,0,0,0,0);render_gl(d,"glClear",0x4100,0,0,0,0,0);return 1;
}
fn render_clear_color(d,r,g,b,a) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {
        return render__wgpu_call("wgpu_clear_color",load64(d+56),r,g,b,a,0)!=0;
    }
    let clear=alloc(16);
    render_float(clear,r,255);render_float(clear+4,g,255);
    render_float(clear+8,b,255);render_float(clear+12,a,255);
    let ok=render_gl(d,"glClearBufferfv",0x1800,0,clear,0,0,0);
    syscall(11,clear,16,0,0,0,0);
    return ok || 1;
}
fn render_finish(d,do_swap) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {
        return render__wgpu_call("wgpu_finish",load64(d+56),do_swap!=0,0,0,0,0)!=0;
    }
    render__msaa_resolve(d);
    if do_swap {return gui_gl_swap(load64(d));}
    render_gl(d,"glFinish",0,0,0,0,0,0);
    return 1;
}
fn render_viewport(d,x,y,width,height) {
    if !render_live(d) || width<1 || height<1 {return 0;}
    if render_is_webgpu(d) {return render__wgpu_call("wgpu_viewport",load64(d+56),x,y,width,height,0)!=0;}
    render_gl(d,"glViewport",x,y,width,height,0,0);return 1;
}
fn render_blend(d,enabled) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {return render__wgpu_call("wgpu_state",load64(d+56),0,enabled!=0,0,0,0)!=0;}
    if enabled {render_gl(d,"glEnable",0x0be2,0,0,0,0,0);render_gl(d,"glBlendFunc",0x0302,0x0303,0,0,0,0);}
    else {render_gl(d,"glDisable",0x0be2,0,0,0,0,0);}return 1;
}
fn render_depth_test(d,enabled) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {return render__wgpu_call("wgpu_state",load64(d+56),1,enabled!=0,0,0,0)!=0;}
    if enabled {render_gl(d,"glEnable",0x0b71,0,0,0,0,0);}else {render_gl(d,"glDisable",0x0b71,0,0,0,0,0);}return 1;
}
fn render_depth_write(d,enabled) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {return render__wgpu_call("wgpu_state",load64(d+56),2,enabled!=0,0,0,0)!=0;}
    render_gl(d,"glDepthMask",enabled!=0,0,0,0,0,0);return 1;
}
fn render_depth_lequal(d,lequal) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {return render__wgpu_call("wgpu_state",load64(d+56),3,lequal!=0,0,0,0)!=0;}
    let fn_mode=0x0201;if lequal {fn_mode=0x0203;}
    render_gl(d,"glDepthFunc",fn_mode,0,0,0,0,0);return 1;
}
fn render_cull(d,enabled) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {return render__wgpu_call("wgpu_state",load64(d+56),4,enabled!=0,0,0,0)!=0;}
    if enabled {render_gl(d,"glEnable",0x0b44,0,0,0,0,0);}else {render_gl(d,"glDisable",0x0b44,0,0,0,0,0);}return 1;
}
fn render_front_ccw(d,ccw) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {return render__wgpu_call("wgpu_state",load64(d+56),5,ccw!=0,0,0,0)!=0;}
    let mode=0x0900;if ccw {mode=0x0901;}
    render_gl(d,"glFrontFace",mode,0,0,0,0,0);return 1;
}
fn render_point_size(d,enabled) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) || load64(d+64) {return 1;}
    if enabled {render_gl(d,"glEnable",0x8642,0,0,0,0,0);}else {render_gl(d,"glDisable",0x8642,0,0,0,0,0);}return 1;
}
fn render_multisample(d,enabled) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) || load64(d+64) {return 1;}
    if enabled {render_gl(d,"glEnable",0x809d,0,0,0,0,0);}else {render_gl(d,"glDisable",0x809d,0,0,0,0,0);}return 1;
}
fn render_samples(d) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {
        if render__wgpu_sym("wgpu_samples") {
            let n=render__wgpu_call("wgpu_samples",load64(d+56),0,0,0,0,0);
            if n>1 {return n;}
        }
        return 1;
    }
    if !render_is_webgpu(d) && !load64(d+64) && load64(d+72)>1 {return load64(d+72);}
    let p=load64(d+24);gui__put32(p,0);
    render_gl(d,"glGetIntegerv",0x80a9,p,0,0,0,0);
    let n=gui__u32(p);
    if n>1 {return n;}
    return 1;
}
fn render_target_texture(t) {
    if !t || !load64(t+16) {return 0;}return load64(t+8);
}
fn render_depth_compare(t,enable) {
    if !t || !load64(t+16) {return gui__fail("Invalid depth target");}
    let d=load64(t);if !render_live(d) {return 0;}
    let word=load64(d+24);
    render_gl(d,"glGetIntegerv",0x8069,word,0,0,0,0);
    let previous=gui__u32(word);
    render_gl(d,"glBindTexture",0x0de1,load64(t+8),0,0,0,0);
    if enable {
        render_gl(d,"glTexParameteri",0x0de1,0x2801,0x2601,0,0,0);
        render_gl(d,"glTexParameteri",0x0de1,0x2800,0x2601,0,0,0);
        render_gl(d,"glTexParameteri",0x0de1,0x884c,0x884e,0,0,0);
        render_gl(d,"glTexParameteri",0x0de1,0x884d,0x0203,0,0,0);
    }else {
        render_gl(d,"glTexParameteri",0x0de1,0x2801,0x2600,0,0,0);
        render_gl(d,"glTexParameteri",0x0de1,0x2800,0x2600,0,0,0);
        render_gl(d,"glTexParameteri",0x0de1,0x884c,0,0,0,0);
    }
    render_gl(d,"glBindTexture",0x0de1,previous,0,0,0,0);
    return 1;
}
fn render_target_close(t) {
    if !t || !load64(t+16) {return 1;}render_delete(load64(t),5,load64(t+16));render_delete(load64(t),4,load64(t+8));store64(t+16,0);store64(t+8,0);return 1;
}

// Save or restore the OpenGL state that changes the layout of client RGB rows.
fn render__tight_pixels(d, state, packing, restore) {
    let row_length = 0x0cf2;
    let buffer_target = 0x88ec;
    let buffer_binding = 0x88ef;
    if packing {
        row_length = 0x0d02;
        buffer_target = 0x88eb;
        buffer_binding = 0x88ed;
    }
    let word = load64(d + 24);
    let i = 0;
    while i < 4 {
        let token = row_length + i;
        if restore {
            render_gl(d, "glPixelStorei", token, load64(state + i * 8), 0, 0, 0, 0);
        } else {
            render_gl(d, "glGetIntegerv", token, word, 0, 0, 0, 0);
            store64(state + i * 8, gui__u32(word));
            // Row length and skips are zero, alignment is one byte.
            render_gl(d, "glPixelStorei", token, i == 3, 0, 0, 0, 0);
        }
        i = i + 1;
    }
    if restore {
        render_gl(d, "glBindBuffer", buffer_target, load64(state + 32), 0, 0, 0, 0);
    } else {
        render_gl(d, "glGetIntegerv", buffer_binding, word, 0, 0, 0, 0);
        store64(state + 32, gui__u32(word));
        render_gl(d, "glBindBuffer", buffer_target, 0, 0, 0, 0, 0);
    }
    return 0;
}

fn render__valid_rgb8(width, height, pixels, bytes) {
    return width >= 1 && width <= 8192 && height >= 1 && height <= 8192 &&
           pixels && bytes >= width * height * 3;
}

// Create a tracked 2D unsigned-byte texture (channels: 1=R8, 3=RGB8, 4=RGBA8)
// from tightly packed rows while preserving OpenGL pixel-transfer and texture
// bindings. linear selects linear vs nearest filtering; wrap selects repeat vs
// clamp-to-edge.
fn render_texture_2d(d, width, height, channels, pixels, bytes, mipmaps, linear, wrap) {
    if width < 1 || width > 8192 || height < 1 || height > 8192 ||
       (channels != 1 && channels != 3 && channels != 4) ||
       !pixels || bytes < width * height * channels || !render_live(d) {
        return gui__fail("Invalid 2D texture upload");
    }
    let internal = 0x8051;
    let format = 0x1907;
    if channels == 1 { internal = 0x8229; format = 0x1903; }
    if channels == 4 { internal = 0x8058; format = 0x1908; }
    let upload = gui_gl_cached_proc(load64(d), "glTexImage2D");
    if !upload { return gui__fail("2D texture upload is unavailable"); }
    let word = load64(d + 24);
    gui__put32(word, 0);
    render_gl(d, "glGenTextures", 1, word, 0, 0, 0, 0);
    let texture = render_track(d, 4, gui__u32(word));
    if !texture { return gui__fail("Could not create 2D texture"); }

    render_gl(d, "glGetIntegerv", 0x8069, word, 0, 0, 0, 0);
    let previous = gui__u32(word);
    render_gl(d, "glBindTexture", 0x0de1, texture, 0, 0, 0, 0);
    let transfer = alloc(40);
    render__tight_pixels(d, transfer, 0, 0);
    let args = gui__zero(alloc(88), 88);
    store64(args, 0x0de1);
    store64(args + 16, internal);
    store64(args + 24, width);
    store64(args + 32, height);
    store64(args + 48, format);
    store64(args + 56, 0x1401);
    store64(args + 64, pixels);
    let result = ffi_call_words(upload, args);
    render__tight_pixels(d, transfer, 0, 1);
    syscall(11, transfer, 40, 0, 0, 0, 0);
    syscall(11, args, 88, 0, 0, 0, 0);

    let min_filter = 0x2600;
    let mag_filter = 0x2600;
    if linear { min_filter = 0x2601; mag_filter = 0x2601; }
    if mipmaps {
        render_gl(d, "glGenerateMipmap", 0x0de1, 0, 0, 0, 0, 0);
        if linear { min_filter = 0x2703; } else { min_filter = 0x2700; }
    }
    let wrap_mode = 0x812f;
    if wrap { wrap_mode = 0x2901; }
    render_gl(d, "glTexParameteri", 0x0de1, 0x2801, min_filter, 0, 0, 0);
    render_gl(d, "glTexParameteri", 0x0de1, 0x2800, mag_filter, 0, 0, 0);
    render_gl(d, "glTexParameteri", 0x0de1, 0x2802, wrap_mode, 0, 0, 0);
    render_gl(d, "glTexParameteri", 0x0de1, 0x2803, wrap_mode, 0, 0, 0);
    render_gl(d, "glBindTexture", 0x0de1, previous, 0, 0, 0, 0);
    let error = render_gl(d, "glGetError", 0, 0, 0, 0, 0, 0);
    if error || result == -10001 || result == -10002 || result == -10003 {
        render_delete(d, 4, texture);
        return gui__fail("2D texture upload failed");
    }
    return texture;
}

// Create a tracked GL_RGB8 texture from tightly packed RGB bytes. Row zero
// becomes texture row zero. Filtering is linear and wrapping is clamp-to-edge.
fn render_texture_rgb8(d, width, height, pixels, bytes, mipmaps) {
    return render_texture_2d(d, width, height, 3, pixels, bytes, mipmaps, 1, 0);
}

fn render_texture_close(d, texture) {
    if !texture { return 1; }
    return render_delete(d, 4, texture);
}

// Read tightly packed RGB from the selected read framebuffer, bottom row first.
fn render_read_rgb8(d, x, y, width, height, pixels, bytes) {
    if x < 0 || y < 0 || x > 2147483647 || y > 2147483647 ||
       !render__valid_rgb8(width, height, pixels, bytes) || !render_live(d) {
        return gui__fail("Invalid RGB framebuffer read");
    }
    let read = gui_gl_cached_proc(load64(d), "glReadPixels");
    if !read { return gui__fail("RGB framebuffer read is unavailable"); }
    render__msaa_resolve(d);
    let transfer = alloc(40);
    render__tight_pixels(d, transfer, 1, 0);
    let args = gui__zero(alloc(88), 88);
    store64(args, x);
    store64(args + 8, y);
    store64(args + 16, width);
    store64(args + 24, height);
    store64(args + 32, 0x1907);
    store64(args + 40, 0x1401);
    store64(args + 48, pixels);
    let result = ffi_call_words(read, args);
    render__tight_pixels(d, transfer, 1, 1);
    syscall(11, transfer, 40, 0, 0, 0, 0);
    syscall(11, args, 88, 0, 0, 0, 0);
    let error = render_gl(d, "glGetError", 0, 0, 0, 0, 0, 0);
    if error || result == -10001 || result == -10002 || result == -10003 {
        return gui__fail("RGB framebuffer read failed");
    }
    return 1;
}
