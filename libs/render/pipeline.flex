// Compiler ABI from sg_id. The name occupies the last 12 bytes of device
// scratch until render_block or render_texture looks it up.
fn render__pipeline_name(m,texture,binding) {
    let name=load64(load64(m)+24)+4;
    store64(name,load64("sw_block"));
    let i=8;
    if texture {store64(name,load64("sw_r4000"));i=7;store8(name+6,48+binding/10);}
    else if binding>=10 {store8(name+i,48+binding/10);i=i+1;}
    store8(name+i,48+binding%10);store8(name+i+1,0);
    return name;
}
fn render_pipeline_uniform(m,binding,data,bytes) {
    if !m || !load64(m+8) || binding<0 || binding>31 {return 0;}
    return render_block(m,0,render__pipeline_name(m,0,binding),binding,data,bytes);
}
fn render_pipeline_texture(m,binding,texture) {
    if !m || !load64(m+8) || binding<0 || binding>15 {return 0;}
    return render_texture(m,0,render__pipeline_name(m,1,binding),binding,0x0de1,texture);
}

fn render__compute_live(d) {
    if !render_live(d) {return 0;}
    if load64(d+56) || load64(d+64) {return gui__fail("Compute requires native OpenGL");}
    return 1;
}
fn render_compute(d,source) {
    if !source || !render__compute_live(d) {return 0;}
    let shader=gui_gl_shader(load64(d),0x91b9,source);
    if !shader {return 0;}
    let program=render_gl(d,"glCreateProgram",0,0,0,0,0,0)&0xffffffff;
    if program {
        render_gl(d,"glAttachShader",program,shader,0,0,0,0);
        render_gl(d,"glLinkProgram",program,0,0,0,0,0);
    }
    render_gl(d,"glDeleteShader",shader,0,0,0,0,0);
    if !program {return gui__fail("Cannot create compute program");}
    let scratch=gui__gl_scratch(load64(d));
    render_gl(d,"glGetProgramiv",program,0x8b82,scratch,0,0,0);
    if !gui__u32(scratch) {
        render_gl(d,"glGetProgramInfoLog",program,8192,0,scratch+16,0,0);
        render_gl(d,"glDeleteProgram",program,0,0,0,0,0);
        return gui__fail(scratch+16);
    }
    return render_track(d,1,program);
}

// Indexed buffers are context state. Bind them before dispatching each pipeline.
fn render__compute_bind(d,program,target,binding,buffer) {
    if !program || !buffer || binding<0 || binding>31 || !render__compute_live(d) {return 0;}
    render_gl(d,"glUseProgram",program,0,0,0,0,0);
    render_gl(d,"glBindBufferBase",target,binding,buffer,0,0,0);
    return 1;
}
fn render_compute_buffer(d,program,binding,buffer) {
    return render__compute_bind(d,program,0x90d2,binding,buffer);
}
fn render_compute_uniform(d,program,binding,buffer) {
    return render__compute_bind(d,program,0x8a11,binding,buffer);
}
fn render_compute_dispatch(d,program,groups_x,groups_y,groups_z) {
    if !program || groups_x<1 || groups_y<1 || groups_z<1 || !render__compute_live(d) {return 0;}
    render_gl(d,"glUseProgram",program,0,0,0,0,0);
    render_gl(d,"glDispatchCompute",groups_x,groups_y,groups_z,0,0,0);
    // Storage, vertex/index fetch, uniform reads, indirect draws and buffer readback.
    render_gl(d,"glMemoryBarrier",0x2247,0,0,0,0,0);
    return 1;
}

// A mesh can be written as storage and consumed as vertex input without readback.
fn render_mesh_buffer(mesh) {
    if !mesh || !load64(mesh+8) {return 0;}
    return load64(mesh+16);
}
