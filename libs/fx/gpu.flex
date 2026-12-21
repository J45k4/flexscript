import "../render/device.flex";

import "shaders-compiled.flex";

// The compute output and FXPA samples are both arrays of 16-byte vectors.
// Bind one complete record per instance, shared by all four strip vertices.
fn fx_gpu__instances(d,vao,buffer,vectors,integer) {
    render_gl(d,"glBindVertexArray",vao,0,0,0,0,0);
    render_gl(d,"glBindBuffer",0x8892,buffer,0,0,0,0);
    let i=0;while i<vectors {
        render_gl(d,"glEnableVertexAttribArray",i,0,0,0,0,0);
        if integer {render_gl(d,"glVertexAttribIPointer",i,4,0x1404,vectors*16,i*16,0);}
        else {render_gl(d,"glVertexAttribPointer",i,4,0x1406,0,vectors*16,i*16);}
        render_gl(d,"glVertexAttribDivisor",i,1,0,0,0,0);
        i=i+1;
    }
    return 1;
}
fn fx_gpu__compute(d,source) {
    let shader=gui_gl_shader(load64(d),0x91b9,source);
    if !shader {return 0;}
    let program=render_gl(d,"glCreateProgram",0,0,0,0,0,0)&0xffffffff;
    if program {
        render_gl(d,"glAttachShader",program,shader,0,0,0,0);
        render_gl(d,"glLinkProgram",program,0,0,0,0,0);
    }
    render_gl(d,"glDeleteShader",shader,0,0,0,0,0);
    if !program {return gui__fail("Cannot create FX compute program");}
    let scratch=gui__gl_scratch(load64(d));
    render_gl(d,"glGetProgramiv",program,0x8b82,scratch,0,0,0);
    if !gui__u32(scratch) {
        render_gl(d,"glGetProgramInfoLog",program,8192,0,scratch+16,0,0);
        render_gl(d,"glDeleteProgram",program,0,0,0,0,0);
        return gui__fail(scratch+16);
    }
    return render_track(d,1,program);
}
fn fx_gpu_close(g) {
    if !g || !load64(g) {return 1;}
    let d=load64(g);
    if render_live(d) {
        render_delete(d,1,load64(g+16));render_delete(d,1,load64(g+24));
        render_delete(d,2,load64(g+32));render_delete(d,3,load64(g+40));
        render_delete(d,2,load64(g+48));
    }
    store64(g,0);return 1;
}
fn fx_gpu_emitter(g,x,y,z,radius) {
    if !g || !load64(g) || radius<=0 {return 0;}
    gui__put32(g+64,x);gui__put32(g+68,y);gui__put32(g+72,z);gui__put32(g+76,radius);return 1;
}
fn fx_gpu_style(g,speed,size,brightness) {
    if !g || !load64(g) || speed<0 || size<=0 || brightness<0 {return 0;}
    gui__put32(g+80,speed);gui__put32(g+84,size);gui__put32(g+88,brightness);return 1;
}
fn fx_gpu_camera(g,x,y,z,tan_half_fov) {
    if !g || !load64(g) || tan_half_fov<=0 {return 0;}
    store64(g+128,0);gui__put32(g+96,x);gui__put32(g+100,y);gui__put32(g+104,z);gui__put32(g+108,tan_half_fov);return 1;
}
// Copy a render_camera matrix so callers may reuse their scratch space.
fn fx_gpu_perspective(g,matrix,near_mm,far_mm) {
    if !g || !load64(g) || !matrix || near_mm<1 || far_mm<=near_mm || far_mm>1000000000 {return 0;}
    gui__put32(g+128,near_mm);gui__put32(g+132,far_mm);
    let i=0;while i<64 {store64(g+144+i,load64(matrix+i));i=i+8;}
    return 1;
}
fn fx_gpu_depth(g,range_mm,fade_mm) {
    if !g || !load64(g) || range_mm<=0 || fade_mm<=0 {return 0;}
    gui__put32(g+120,range_mm);gui__put32(g+124,fade_mm);return 1;
}
fn fx_gpu_new(d,count) {
    if !render_live(d) || load64(d+56) || load64(d+64) || count<1 || count>2796202 {
        return gui__fail("FX requires native OpenGL and 1..2796202 particles");
    }
    // GL handles through +48, then Emitter at +64 and EmberView at +96.
    let g=gui__zero(alloc(208),208);store64(g,d);store64(g+8,count);
    store64(g+16,fx_gpu__compute(d,fx_shader_embers_compute()));
    if load64(g+16) {
        store64(g+24,render_program(d,fx_shader_embers_vertex(),fx_shader_embers_fragment()));
    }
    if !load64(g+24) {fx_gpu_close(g);return 0;}
    store64(g+32,render_buffer(d));store64(g+40,render_array(d));
    store64(g+48,render_buffer(d));
    if !load64(g+48) || !load64(g+40) || !render_upload(d,load64(g+32),0x90d2,count*48,0,0x88ea) {
        fx_gpu_close(g);return 0;
    }
    fx_gpu__instances(d,load64(g+40),load64(g+32),3,0);
    fx_gpu_emitter(g,0,3000,0,2700);fx_gpu_style(g,1000,1000,1000);
    fx_gpu_camera(g,0,2000,10000,460);fx_gpu_depth(g,100000,350);
    return g;
}
fn fx_gpu_draw(g,time_ms,width,height,depth_texture) {
    if !g || !load64(g) || width<1 || height<1 || !depth_texture {return 0;}
    let d=load64(g);if !render_live(d) {return 0;}
    let count=load64(g+8);
    render_gl(d,"glBindBufferBase",0x90d2,3,load64(g+32),0,0,0);
    render_gl(d,"glUseProgram",load64(g+16),0,0,0,0,0);
    gui__put32(g+92,time_ms);
    if !render_upload(d,load64(g+48),0x8a11,32,g+64,0x88e0) {return 0;}
    render_gl(d,"glBindBufferBase",0x8a11,0,load64(g+48),0,0,0);
    render_gl(d,"glDispatchCompute",(count+127)/128,1,1,0,0,0);
    render_gl(d,"glMemoryBarrier",0x2001,0,0,0,0,0);
    render_gl(d,"glViewport",0,0,width,height,0,0);
    render_gl(d,"glUseProgram",load64(g+24),0,0,0,0,0);
    gui__put32(g+112,width);gui__put32(g+116,height);
    if !render_upload(d,load64(g+48),0x8a11,112,g+96,0x88e0) {return 0;}
    render_gl(d,"glBindTextureUnit",3,depth_texture,0,0,0,0);
    render_gl(d,"glBindVertexArray",load64(g+40),0,0,0,0,0);
    render_gl(d,"glDisable",0x0b71,0,0,0,0,0);
    render_gl(d,"glDisable",0x0b44,0,0,0,0,0);
    render_gl(d,"glEnable",0x0be2,0,0,0,0,0);
    render_gl(d,"glBlendEquation",0x8006,0,0,0,0,0);
    render_gl(d,"glBlendFunc",1,1,0,0,0,0);
    render_gl(d,"glDrawArraysInstanced",5,0,4,count,0,0);
    render_gl(d,"glDisable",0x0be2,0,0,0,0,0);
    render_gl(d,"glUseProgram",0,0,0,0,0,0);
    return 1;
}
