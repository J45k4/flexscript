import "../render.flex";
import "schedule.flex";
import "pass-gl.flex";

// A device owns all GL names. This adapter exclusively owns the context
// and keeps no state outside its engine. Device memory stores a program,
// post program, instance buffer, uniform buffer, white fallback texture,
// fullscreen VAO, shadow target and optional post target.
fn en_alloc(bytes) {let p=alloc(bytes);if p<=0 {return 0;}return p;}
fn en_release(p,bytes) {if p && bytes {return syscall(11,p,bytes,0,0,0,0);}return 0;}
fn en_gl_target(slot,d,w,h,hdr) {
    let t=load64(slot);
    if t && (load64(t+24)!=w || load64(t+32)!=h) {
        render_color_target_close(t);en_release(t,56);t=0;store64(slot,0);render_trim(d);
    }
    if w && !t {let fmt=0x8058;if hdr {fmt=0x881a;}t=render__make_color_fbo(d,w,h,fmt);if !t {return 0;}store64(slot,t);}
    return 1;
}
fn en_gl_close(e) {
    let g=e+10240;let d=load64(e+40);
    if d {
        en_gl_target(g+48,d,0,0,0);en_gl_target(g+56,d,0,0,0);en_gl_target(g+64,d,0,0,0);en_gl_target(g+72,d,0,0,0);
        en_gl_target(g+88,d,0,0,0);en_gl_target(g+96,d,0,0,0);
        en_gl_target(g+120,d,0,0,0);en_gl_target(g+128,d,0,0,0);render_close(d);en_release(d,128);
    }
    render__view_zero(g,168);store64(e+40,0);store64(e+48,0);return 1;
}
fn en_gl_open(e,title) {
    let w=engine_width(e);let h=engine_height(e);let window=0;
    if title {window=gui_gl_open(title,w,h,GUI_RESIZABLE|GUI_HIGH_DPI,4,5,0);}
    else {window=gui_gl_open_headless(w,h,4,5);}
    if !window {return 0;}
    let d=render__attach_gl(window);
    if !d {gui_close(window);return 0;}
    store64(d+40,1);store64(e+40,d);
    if title {store64(e+48,window);}
    let g=e+10240;
    store64(g,render_program(d,render_shader_glsl(8),render_shader_glsl(9)));
    store64(g+16,render_buffer(d));store64(g+24,render_buffer(d));
    let white=e+7168;store64(white,0xffffffff);
    store64(g+32,render_texture_2d(d,1,1,4,white,4,0,0,0));store64(g+40,render_array(d));
    if !load64(g) || !load64(g+32) || !load64(g+40) ||
       !render_upload(d,load64(g+16),0x8892,load64(e)*80,0,0x88e8) ||
       !render_upload(d,load64(g+24),0x8a11,9*256+32,0,0x88e8) ||
       (render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff) {en_gl_close(e);return 0;}
    en_stat(e,ENGINE_RESIDENT_BYTES,load64(e)*80+9*256+32+4);
    store64(engine_packet(e)+184,1);render_cull(d,0);render_depth_lequal(d,1);store64(e+24,ENGINE_GL);return 1;
}
fn en_gl_mesh(d,g,a) {
    let vao=render_array(d);let buffer=render_buffer(d);
    let usage=0x88e4;if load64(a+32)>=3 {usage=0x88e8;}
    if !vao || !buffer || !render_upload(d,buffer,0x8892,load64(a+8),load64(a),usage) {return 0;}
    store64(a+104,vao);store64(a+112,buffer);
    render_gl(d,"glBindVertexArray",vao,0,0,0,0,0);
    let i=0;
    while i<8 {
        render_gl(d,"glEnableVertexAttribArray",i,0,0,0,0,0);
        if i<3 {
            let count=3;if i==2 {count=2;}
            render_gl(d,"glVertexAttribPointer",i,count,0x1406,0,32,i*12);
        }else {
            if i==3 {render_gl(d,"glBindBuffer",0x8892,load64(g+16),0,0,0,0);}
            render_gl(d,"glVertexAttribPointer",i,4,0x1406,0,80,(i-3)*16);
            render_gl(d,"glVertexAttribDivisor",i,1,0,0,0,0);
        }
        i=i+1;
    }
    return 1;
}
// A 1x1x1 binding keeps the mesh program valid on the cheaper profiles.
// The sub-box source retains its full row and slice stride at each level.
fn en_gl_volume(e,d,g,p) {
    let grid=load64(e+7136);let w=1;let levels=1;
    if grid {w=en_vol_side;levels=en_vol_levels;}
    let args=e+7168;let tex=load64(g+152);
    if w!=load64(g+160) {
        if tex {render_delete(d,4,tex);render_trim(d);}
        store64(args,0);render_gl(d,"glCreateTextures",0x806f,1,args,0,0,0);
        tex=render_track(d,4,load64(args));if !tex {return 0;}
        store64(g+152,tex);store64(g+160,w);
        render_gl(d,"glTextureStorage3D",tex,levels,0x8229,w,w,w);
        render_gl(d,"glTextureParameteri",tex,0x2801,0x2703,0,0,0);
        render_gl(d,"glTextureParameteri",tex,0x2800,0x2601,0,0,0);
        render_gl(d,"glTextureParameteri",tex,0x2802,0x812f,0,0,0);
        render_gl(d,"glTextureParameteri",tex,0x2803,0x812f,0,0,0);
        render_gl(d,"glTextureParameteri",tex,0x8072,0x812f,0,0,0);
        render_gl(d,"glBindTextureUnit",16,tex,0,0,0,0);
    }
    if load64(p+128)&2048 {
        render_gl(d,"glNamedBufferSubData",load64(g+24),2304,32,e+7104,0,0);
    }
    if grid && (load64(p+128)&4096) {
        let upload=gui_gl_cached_proc(load64(d),"glTextureSubImage3D");if !upload {return 0;}
        let i=0;
        while i<levels {
            let b=grid+256+i*64;let side=load64(b+8);
            let start=load64(b+16)+side*(load64(b+24)+side*load64(b+32));
            store64(args,tex);store64(args+8,i);en_copy(args+16,b+16,48);
            en_vec(args+64,0x1903,0x1401,load64(b)+start);
            render_gl(d,"glPixelStorei",0x0cf2,side,0,0,0,0);
            render_gl(d,"glPixelStorei",0x806e,side,0,0,0,0);
            ffi_call_words(upload,args);i=i+1;
        }
        render_gl(d,"glPixelStorei",0x0cf2,0,0,0,0,0);
        render_gl(d,"glPixelStorei",0x806e,0,0,0,0,0);
    }
    return 1;
}
fn en_gl_assets(d,g,p) {
    let i=0;
    while i<load64(p+96) {
        let op=load64(p+88)+i*16;let a=load64(op);
        if !load64(op+8) {
            if load64(a+16) {render_delete(d,3,load64(a+104));render_delete(d,2,load64(a+112));}
            else {render_delete(d,4,load64(a+104));}
            store64(a+104,0);store64(a+112,0);
        }else if load64(a+16) {
            if load64(a+112) {
                render_gl(d,"glNamedBufferSubData",load64(a+112),0,load64(a+8),load64(a),0,0);
            }else if !en_gl_mesh(d,g,a) {return 0;}
        }else {
            let tex=render_texture_2d(d,load64(a+24),load64(a+32),4,load64(a),load64(a+8),load64(a+40)>1,1,0);
            if !tex {return 0;}store64(a+104,tex);
        }
        i=i+1;
    }
    return 1;
}
fn en_gl_sync(e,d,g,p) {
    if !en_gl_assets(d,g,p) {return 0;}
    let i=0;
    while i<load64(p+64) {
        let r=load64(p+56)+i*16;let offset=load64(r)*80;
        render_gl(d,"glNamedBufferSubData",load64(g+16),offset,load64(r+8)*80,load64(p+40)+offset,0,0);i=i+1;
    }
    i=0;
    while i<8 {
        if load64(p+128)&(1<<i) {
            render_gl(d,"glNamedBufferSubData",load64(g+24),i*256,256,load64(p+32)+i*256,0,0);
        }
        i=i+1;
    }
    if load64(p+128)&256 {
        let bytes=128;if load64(p+128)&1024 {bytes=256;}
        render_gl(d,"glNamedBufferSubData",load64(g+24),2048,bytes,e+5120,0,0);
        render_gl(d,"glBindBufferRange",0x8a11,15,load64(g+24),2048,288,0);
    }
    if !en_gl_volume(e,d,g,p) {return 0;}
    let size=load64(p+24);let post=load64(p+112);
    let hdr=load64(p+192);
    let sum=load64(g+128);
    if sum && (!load64(e+7600) || load64(sum+24)!=load64(p) || load64(sum+32)!=load64(p+8)) {
        en_gl_target(g+128,d,0,0,0);
    }
    if load64(e+7600) && !load64(g+128) {
        store64(g+128,render__make_fbo(d,load64(p),load64(p+8),0x8814,0));
        if !load64(g+128) {return 0;}
    }
    if hdr!=load64(g+80) {
        en_gl_target(g+56,d,0,0,0);en_gl_target(g+64,d,0,0,0);
        en_gl_target(g+88,d,0,0,0);en_gl_target(g+96,d,0,0,0);store64(g+80,hdr);
    }
    if !en_gl_target(g+48,d,size,size,0) || !en_gl_target(g+56,d,load64(p),load64(p+8),hdr) ||
       !en_gl_target(g+72,d,load64(p)*post,load64(p+8)*post,0) {return 0;}
    let copy=load64(g+64);
    if copy && (!load64(p+176) || load64(copy+24)!=load64(p) || load64(copy+32)!=load64(p+8)) {
        en_gl_target(g+64,d,0,0,0);
    }
    if load64(p+176) && !load64(g+64) {
        let fmt=0x8058;if hdr {fmt=0x881a;}
        store64(g+64,render__make_fbo(d,load64(p),load64(p+8),fmt,0));if !load64(g+64) {return 0;}
    }
    let mirror=load64(p+208);
    if !en_gl_target(g+120,d,((load64(p)+1)/2)*mirror,((load64(p+8)+1)/2)*mirror,1) {return 0;}
    let smallw=(load64(p)+3)/4*post;let smallh=(load64(p+8)+3)/4*post;
    if !en_gl_target(g+88,d,smallw,smallh,hdr) || !en_gl_target(g+96,d,smallw,smallh,hdr) {return 0;}
    if post && !load64(g+8) {
        store64(g+8,render_program(d,render_shader_glsl(2),render_shader_glsl(10)));
        store64(g+104,render_program(d,render_shader_glsl(2),render_shader_glsl(11)));
        store64(g+112,render_program(d,render_shader_glsl(2),render_shader_glsl(12)));
        if !load64(g+8) || !load64(g+104) || !load64(g+112) {return 0;}
    }
    if en_sky(e) && !load64(g+136) {
        store64(g+136,render_program(d,render_shader_glsl(2),render_shader_glsl(13)));
        if !load64(g+136) {return 0;}
    }
    if (engine_stat(e,ENGINE_PASSES)&3) && !load64(g+144) {
        store64(g+144,render_program(d,render_shader_glsl(8),render_shader_glsl(14)));
        if !load64(g+144) {return 0;}
    }
    if size {
        let t=render_target_texture(load64(g+48));
        render_gl(d,"glTextureParameteri",t,0x2801,0x2600,0,0,0);
        render_gl(d,"glTextureParameteri",t,0x2800,0x2600,0,0,0);
    }
    if engine_stat(e,ENGINE_RETIRED) {render_trim(d);}
    return 1;
}
fn en_gl_pass(d,g,pass) {
    let colour=pass!=ENGINE_DEPTH_PASS;
    render_gl(d,"glColorMask",colour,colour,colour,colour,0,0);
    render_depth_test(d,pass<5 || pass==7);render_depth_write(d,pass<=2 || pass==7);
    render_blend(d,pass>=3 && pass<=5);
    // The alpha plane stores view depth in the HDR target. Preserve it.
    if pass>=3 && pass<=5 {render_gl(d,"glBlendFuncSeparate",0x0302,0x0303,0,1,0,0);}
    render_gl(d,"glBindBufferRange",0x8a11,0,load64(g+24),pass*256,256,0);
    return 1;
}
fn en_gl_begin(e,d,g,target,rgb) {
    if !render_begin(d,target,engine_width(e),engine_height(e)) {return 0;}
    let clear=load64(engine_packet(e)+160);
    if target!=load64(g+56) {clear=e+7168;en_rgb(clear,rgb);render_float(clear+12,target!=load64(g+120),1);}
    render_gl(d,"glClearBufferfv",0x1800,0,clear,0,0,0);return 1;
}
// Add each sample's scene-linear colour, including contact shading, into
// RGBA32F. Glare and display transfer happen once after the shutter closes.
fn en_gl_integrate(e,d,g,p) {
    let sum=load64(g+128);let w=engine_width(e);let h=engine_height(e);
    if !render_field_begin(sum,w,h) {return 0;}
    en_gl_pass(d,g,6);
    let scratch=e+7168;
    if !load64(e+7608) {
        render__view_zero(scratch,16);
        render_gl(d,"glClearBufferfv",0x1800,0,scratch,0,0,0);
    }
    render_blend(d,1);render_gl(d,"glBlendFunc",1,1,0,0,0,0);
    render_gl(d,"glUseProgram",load64(g+8),0,0,0,0,0);
    render_gl(d,"glBindTextureUnit",1,render_target_texture(load64(g+56)),0,0,0,0);
    render_gl(d,"glBindTextureUnit",3,load64(g+32),0,0,0,0);
    render_gl(d,"glBindVertexArray",load64(g+40),0,0,0,0,0);
    render_gl(d,"glDrawArrays",4,0,3,0,0,0);render_blend(d,0);
    return 1;
}
fn en_gl_filter(d,g,program,source,target,glow) {
    if !render_begin(d,target,load64(target+24),load64(target+32)) {return 0;}
    en_gl_pass(d,g,6);
    render_gl(d,"glUseProgram",program,0,0,0,0,0);
    render_gl(d,"glBindTextureUnit",1,render_target_texture(source),0,0,0,0);
    if glow {render_gl(d,"glBindTextureUnit",3,render_target_texture(glow),0,0,0,0);}
    render_gl(d,"glBindVertexArray",load64(g+40),0,0,0,0,0);
    render_gl(d,"glDrawArrays",4,0,3,0,0,0);return 1;
}
fn en_gl_present(e,d,g,p) {
    // An externally paced offscreen frame stays in the GL command stream.
    // Readback still synchronizes, and a shared presenter supplies its own
    // fence after rendering. Keep the usual completion point for photos.
    if !load64(e+48) && !load64(e+192) && !load64(e+7600) {
        render_gl(d,"glFlush",0,0,0,0,0,0);
        return !(render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff);
    }
    if load64(e+48) {
        let w=engine_width(e);let h=engine_height(e);
        let target=load64(g+56);if load64(p+112) {target=load64(g+72);}
        if !render_blit_target(d,target,0,0,w,h,0,0,0,gui_pixel_width(load64(e+48)),gui_pixel_height(load64(e+48))) {return 0;}
    }
    return render_finish(d,load64(e+48)!=0) && !(render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff);
}
fn en_gl_draw(e) {
    if engine_pass_packet(e) {return ep_gl_draw(e,engine_pass_packet(e));}
    let g=e+10240;let d=load64(e+40);let p=engine_packet(e);
    if !render_live(d) || !en_gl_sync(e,d,g,p) {return 0;}
    // Keep retiring cold assets and servicing window exposes. The
    // offscreen target itself survives swaps until the scene changes.
    if !load64(e+7600) && load64(e+6888)==load64(e+144) {
        en_reuse_image(e);
        if load64(e+48) {return en_gl_present(e,d,g,p);}
        return !(render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff);
    }
    store64(e+6888,0);
    render_gl(d,"glUseProgram",load64(g),0,0,0,0,0);
    let i=0;let previous= -1;let bound= -1;
    let env=load64(g+32);
    if load64(p+168) && (load64(p+80) || en_sky(e)) {env=load64(load64(p+168)+104);}
    render_gl(d,"glBindTextureUnit",5,env,0,0,0,0);
    render_gl(d,"glBindTextureUnit",7,load64(g+32),0,0,0,0);
    render_gl(d,"glBindTextureUnit",9,load64(g+32),0,0,0,0);
    let shadow=load64(p+120);
    if shadow {
        render_gl(d,"glBindTextureUnit",3,load64(g+32),0,0,0,0);
        if !en_gl_begin(e,d,g,load64(g+48),0xffffff) {return 0;}
    }
    // The device stays current throughout the command list. Resolve the
    // two per-batch calls once instead of looking up the window for every
    // mesh in the shadow, pre-depth, colour and reflection passes.
    let bind_vao=gui_gl_cached_proc(load64(d),"glBindVertexArray");
    let draw=gui_gl_cached_proc(load64(d),"glDrawArraysInstancedBaseInstance");
    if !bind_vao || !draw {return 0;}
    let main=0;let mirrored=0;
    while i<load64(p+80) || !main {
        let cmd=load64(p+72)+i*40;
        if !main && (i==load64(p+80) || (load64(cmd)!=0 && !(mirrored && load64(cmd)==7))) {
            let depth=load64(g+32);
            if load64(p+24) {depth=render_target_texture(load64(g+48));}
            render_gl(d,"glBindTextureUnit",3,depth,0,0,0,0);
            if load64(p+216) && !mirrored {
                if !en_gl_begin(e,d,g,load64(g+120),0) {return 0;}
                mirrored=1;
            }
            if i==load64(p+80) || load64(cmd)!=7 {
                if !en_gl_begin(e,d,g,load64(g+56),load64(p+16)) {return 0;}
                if en_sky(e) {
                    en_gl_pass(d,g,6);
                    render_gl(d,"glUseProgram",load64(g+136),0,0,0,0,0);
                    render_gl(d,"glBindVertexArray",load64(g+40),0,0,0,0,0);
                    render_gl(d,"glDrawArrays",4,0,3,0,0,0);
                    render_gl(d,"glUseProgram",load64(g),0,0,0,0,0);
                }
                if load64(p+208) {render_gl(d,"glBindTextureUnit",9,render_target_texture(load64(g+120)),0,0,0,0);}
                main=1;
            }
        }
        if i<load64(p+80) {
            let pass=load64(cmd);let a=load64(cmd+8);let t=load64(cmd+16);
            if pass==3 && previous!=3 && load64(p+176) {
                let w=load64(p);let h=load64(p+8);
                if !render_blit_target(d,load64(g+56),0,0,w,h,load64(g+64),0,0,w,h) {return 0;}
                if load64(g+56) {render_gl(d,"glBindFramebuffer",0x8d40,load64(load64(g+56)+16),0,0,0,0);}
                render_gl(d,"glBindTextureUnit",7,render_target_texture(load64(g+64)),0,0,0,0);
            }
            if pass!=previous {
                let program=load64(g);if pass<=ENGINE_DEPTH_PASS {program=load64(g+144);}
                render_gl(d,"glUseProgram",program,0,0,0,0,0);
                en_gl_pass(d,g,pass);
                // The prepass covers every opaque instance, including
                // cutouts. Keep that depth read-only during shading so
                // hidden fragments can be rejected before lighting.
                if pass==ENGINE_OPAQUE_PASS && previous==ENGINE_DEPTH_PASS {render_depth_write(d,0);}
                previous=pass;
            }
            if t!=bound {
                let k=0;
                while k<3 {
                    let tex=load64(g+32);let unit=1;if k {unit=9+2*k;}
                    if t && load64(t+k*8) {tex=load64(load64(t+k*8)+104);}
                    render_gl(d,"glBindTextureUnit",unit,tex,0,0,0,0);k=k+1;
                }
                bound=t;
            }
            ffi_call(bind_vao,load64(a+104),0,0,0,0,0);
            ffi_call(draw,4,0,load64(a+16),load64(cmd+32),load64(cmd+24),0);
            i=i+1;
        }
    }
    let source=load64(g+56);
    if load64(e+7600) {
        if !en_gl_integrate(e,d,g,p) {return 0;}
        if load64(e+7608)+1<load64(e+7600) {
            en_stat(e,ENGINE_DRAW_CALLS,engine_stat(e,ENGINE_BATCHES));
            return !(render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff);
        }
        source=load64(g+128);
    }
    if load64(p+112) {
        if !en_gl_filter(d,g,load64(g+104),source,load64(g+88),0) ||
           !en_gl_filter(d,g,load64(g+112),load64(g+88),load64(g+96),0) ||
           !en_gl_filter(d,g,load64(g+8),source,load64(g+72),load64(g+96)) {return 0;}
    }
    if !en_gl_present(e,d,g,p) {return 0;}
    if !load64(e+7600) {store64(e+6888,load64(e+144));}
    en_stat(e,ENGINE_DRAW_CALLS,engine_stat(e,ENGINE_BATCHES));
    return 1;
}
