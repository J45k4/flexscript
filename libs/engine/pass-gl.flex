// OpenGL 4.5 consumer for the programmable frame packet. Every name is
// owned by the render device. The retained descriptors survive a reset.
fn ep_gl_attr(d,i,size,kind,normalized,stride,at,divisor){
    render_gl(d,"glEnableVertexAttribArray",i,0,0,0,0,0);
    if kind==0x1402 || (kind==0x1401 && !normalized) {
        render_gl(d,"glVertexAttribIPointer",i,size,kind,stride,at,0);
    }else {render_gl(d,"glVertexAttribPointer",i,size,kind,normalized,stride,at);}
    render_gl(d,"glVertexAttribDivisor",i,divisor,0,0,0,0);return 1;
}
fn ep_gl_mesh(d,g){
    let fresh=!load64(g+56);
    if fresh {
        let vao=render_array(d);if !vao {return 0;}store64(g+56,vao);
        if load64(g+8) {store64(g+64,render_buffer(d));}
        if load64(g+24) {store64(g+72,render_buffer(d));}
    }
    render_gl(d,"glBindVertexArray",load64(g+56),0,0,0,0,0);
    if load64(g+8) {
        let usage=0x88e4;if !fresh {usage=0x88e0;}
        if !render_upload(d,load64(g+64),0x8892,load64(g+8),load64(g),usage) {return 0;}
        if fresh && load64(g+40)!=ENGINE_XY_UV_RGBA {
            ep_gl_attr(d,0,3,0x1406,0,32,0,0);ep_gl_attr(d,1,3,0x1406,0,32,12,0);
            if load64(g+40)==ENGINE_XYZ_NORMAL_UV {ep_gl_attr(d,2,2,0x1406,0,32,24,0);}
            else {ep_gl_attr(d,2,4,0x1401,1,32,24,0);ep_gl_attr(d,3,1,0x1406,0,32,28,0);}
        }else if fresh {
            ep_gl_attr(d,0,2,0x1402,0,12,0,0);ep_gl_attr(d,1,2,0x1402,0,12,4,0);
            ep_gl_attr(d,2,4,0x1401,1,12,8,0);
        }
    }
    if load64(g+24) && !render_upload(d,load64(g+72),0x8893,load64(g+24),load64(g+16),0x88e4) {return 0;}
    return 1;
}
fn ep_gl_image(d,t,args){
    let pitch=load64(t+16)*load64(t+32);let flags=load64(t+40);
    if !load64(t+64) {
        let tex=render_texture_2d(d,load64(t+16),load64(t+24),load64(t+32),load64(t+8),
                                 pitch*load64(t+24),flags&2,flags&1,flags&4);
        store64(t+64,tex);return tex!=0;
    }
    let row=load64(t+72);let rows=load64(t+80)-row;
    if rows {
        let fmt=0x1908;if load64(t+32)==1 {fmt=0x1903;}
        let fnptr=gui_gl_cached_proc(load64(d),"glTextureSubImage2D");if !fnptr {return 0;}
        en_vec(args,load64(t+64),0,0);en_vec(args+24,row,load64(t+16),rows);
        en_vec(args+48,fmt,0x1401,load64(t+8)+pitch*row);
        render_gl(d,"glPixelStorei",0x0cf5,1,0,0,0,0);ffi_call_words(fnptr,args);
        render_gl(d,"glPixelStorei",0x0cf5,4,0,0,0,0);
    }
    return 1;
}
fn ep_gl_range(d,slot,size,data,interval){
    if !load64(slot) {
        let buffer=render_buffer(d);if !render_upload(d,buffer,0x8892,size,0,0x88e8) {return 0;}
        store64(slot,buffer);
    }
    let offset=load64(interval);let bytes=load64(interval+8)-offset;
    if bytes {render_gl(d,"glNamedBufferSubData",load64(slot),offset,bytes,data+offset,0,0);}
    return 1;
}
fn ep_gl_sync(d,p){
    if !ep_gl_range(d,p+4352,load64(p+80),load64(p+56),p+88) ||
       !ep_gl_range(d,p+4360,load64(p+72)*256,load64(p+40),p+4400) {return 0;}
    let i=1;while i<=load64(p+8) {
        let s=ep_shader(p,i);
        if !load64(s+32) {
            let program=render_program(d,load64(s),load64(s+8));
            if !program {return 0;}store64(s+32,program);
        }
        i=i+1;
    }
    i=1;while i<=load64(p+16) {
        let g=ep_geometry(p,i);
        if load64(g+48)==2 && !ep_gl_mesh(d,g) {return 0;}
        i=i+1;
    }
    i=0;while i<9 {
        let slot=i+(i==8);let b=ep_block(p,slot);
        if load64(b+24)==2 {
            if !load64(b+32) {store64(b+32,render_buffer(d));}
            if !render_upload(d,load64(b+32),0x8a11,load64(b+16),load64(b+8),0x88e8) {return 0;}
            render_gl(d,"glBindBufferBase",0x8a11,slot,load64(b+32),0,0,0);
        }
        let t=ep_image(p,i);
        if load64(t+8) && !ep_gl_image(d,t,p+4480) {return 0;}
        i=i+1;
    }
    i=0;while i<9 {
        render_gl(d,"glBindTextureUnit",i,load64(ep_image(p,i)+64),0,0,0,0);i=i+1;
    }
    return 1;
}
fn ep_gl_state(d,flags){
    if flags&ENGINE_CLEAR_DEPTH {
        render_gl(d,"glDepthMask",1,0,0,0,0,0);render_gl(d,"glClear",0x100,0,0,0,0,0);
    }
    if flags&ENGINE_TEST {render_gl(d,"glEnable",0x0b71,0,0,0,0,0);}
    else {render_gl(d,"glDisable",0x0b71,0,0,0,0,0);}
    if flags&ENGINE_CULL_BACK {render_gl(d,"glEnable",0x0b44,0,0,0,0,0);}
    else {render_gl(d,"glDisable",0x0b44,0,0,0,0,0);}
    render_gl(d,"glDepthMask",(flags&ENGINE_WRITE)!=0,0,0,0,0,0);
    let blend=flags&112;
    if !blend {render_gl(d,"glDisable",0x0be2,0,0,0,0,0);return 1;}
    render_gl(d,"glEnable",0x0be2,0,0,0,0,0);
    if blend==ENGINE_BLEND {render_gl(d,"glBlendFunc",0x0302,0x0303,0,0,0,0);}
    else if blend==ENGINE_ADDITIVE {render_gl(d,"glBlendFunc",1,1,0,0,0,0);}
    else if blend==ENGINE_PREMULTIPLIED {render_gl(d,"glBlendFunc",1,0x0303,0,0,0,0);}
    else {render_gl(d,"glBlendFuncSeparate",1,1,0,0x0303,0,0);}
    return 1;
}
fn ep_gl_draw(e,p){
    let d=load64(e+40);let g=e+10240;let frame=engine_packet(e);
    if !render_live(d) {return 0;}
    if load64(e+6888)==load64(e+144) {
        en_reuse_image(e);return en_gl_present(e,d,g,frame);
    }
    let w=engine_width(e);let h=engine_height(e);
    if !en_gl_target(g+56,d,w,h,0) || (load64(frame+112) && !en_gl_target(g+72,d,w,h,0)) ||
       !en_gl_assets(d,g,frame) || !ep_gl_sync(d,p) {return 0;}
    render_gl(d,"glDepthFunc",0x0203,0,0,0,0,0);
    let size=load64(frame+24);
    if !en_gl_target(g+48,d,size,size,0) {return 0;}
    let map=0;
    if size {
        map=render_target_texture(load64(g+48));
        if load64(frame+120) {
            render_gl(d,"glBindTextureUnit",9,0,0,0,0,0);
            render_gl(d,"glTextureParameteri",map,0x2801,0x2600,0,0,0);
            render_gl(d,"glTextureParameteri",map,0x2800,0x2600,0,0,0);
            if !en_gl_begin(e,d,g,load64(g+48),0xffffff) || !ep_gl_commands(e,p,d,g,1) {return 0;}
        }
    }
    render_gl(d,"glBindTextureUnit",9,map,0,0,0,0);
    if !en_gl_begin(e,d,g,load64(g+56),0) || !ep_gl_commands(e,p,d,g,0) {return 0;}
    ep_gl_state(d,ENGINE_WRITE);
    en_stat(e,ENGINE_DRAW_CALLS,engine_stat(e,ENGINE_BATCHES));
    if !en_gl_present(e,d,g,frame) {return 0;}
    store64(e+6888,load64(e+144));return 1;
}
fn ep_gl_commands(e,p,d,g,shadow){
    let i=0;let previous= -1;let post=0;let program=0;
    let count=load64(p+48);let bound= -1;
    if shadow {count=load64(p+4776);}
    while i<count {
        let cmd=load64(p+40)+i*256;let mesh=load64(cmd+120);let flags=load64(cmd+128);
        let selected=load64(cmd+112);
        if shadow {
            selected=load64(cmd+176);flags=ENGINE_TEST|ENGINE_WRITE;
        }
        if selected {
            if (flags&ENGINE_OUTPUT) && !post {
                if !en_gl_begin(e,d,g,load64(g+72),0) {return 0;}
                if load64(p+120) {
                    render_gl(d,"glBindTextureUnit",load64(p+120)-1,render_target_texture(load64(g+56)),0,0,0,0);
                }
                post=1;
            }
            if flags!=previous || (flags&ENGINE_CLEAR_DEPTH) {ep_gl_state(d,flags);previous=flags;}
            let shader=load64(selected+32);
            if program!=shader {render_gl(d,"glUseProgram",shader,0,0,0,0,0);program=shader;}
            let maps=load64(cmd+184);
            if maps!=bound {
                let k=0;while k<3 {
                    let tex=0;if maps && load64(maps+k*8) {tex=load64(load64(maps+k*8)+104);}
                    render_gl(d,"glBindTextureUnit",10+k,tex,0,0,0,0);k=k+1;
                }
                bound=maps;
            }
            render_gl(d,"glBindBufferRange",0x8a11,8,load64(p+4360),i*256,112,0);
            render_gl(d,"glBindVertexArray",load64(mesh+56),0,0,0,0,0);
            let layout=load64(cmd+160);let offset=load64(cmd+168);
            if layout {
                render_gl(d,"glBindBuffer",0x8892,load64(p+4352),0,0,0,0);
                if layout==ENGINE_TILE4 {ep_gl_attr(d,0,4,0x1401,0,4,offset,1);}
                else {
                    ep_gl_attr(d,4,4,0x1406,0,32,offset,1);
                    ep_gl_attr(d,5,4,0x1406,0,32,offset+16,1);
                }
            }
            if load64(mesh+24) {
                let ty=0x1403;if load64(mesh+32)==4 {ty=0x1405;}
                render_gl(d,"glDrawElementsInstanced",4,load64(cmd+144),ty,0,load64(cmd+152),0);
            }else {
                render_gl(d,"glDrawArraysInstanced",4,0,load64(cmd+144),load64(cmd+152),0,0);
            }
        }
        i=i+1;
    }
    return 1;
}
