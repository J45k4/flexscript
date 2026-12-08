// Backend-neutral 2D/3D sketch and marker overlay preset (SetaScript).

fn render_sketch_material(d) {
    let m=render_material(d,render_shader_for(d,6),render_shader_for(d,7));
    if !m {return 0;}
    render_material_state(m,0,0);
    render_material_depth(m,0,1);
    let buf=gui__zero(alloc(144),144);
    let z_scale=1000;let z_bias=0;
    if render_is_webgpu(d) {z_scale=500;z_bias=500;}
    render_float(buf+108,z_scale,1000);
    render_float(buf+124,z_bias,1000);
    store64(m+64,buf);
    return m;
}

fn render_sketch_mesh(d) {
    let attribute=gui__zero(alloc(48),48);
    store64(attribute+8,3);store64(attribute+16,0x1406);
    let mesh=render_mesh(d,12,attribute,1);
    syscall(11,attribute,48,0,0,0,0);
    return mesh;
}

fn render_sketch_set_guide(m,guide) {
    if !m || !load64(m+64) {return 0;}
    let buf=load64(m+64);
    gui__put32(buf+128,guide);
    return 1;
}

fn render_sketch_set_2d(m) {
    if !m || !load64(m+64) {return 0;}
    let buf=load64(m+64);
    gui__put32(buf+132,0);
    return 1;
}

fn render_sketch_set_3d(m,camera_mat,distance_mm,radius_mm,ortho,pan_nm,orig_nm,u_m,v_m) {
    if !m || !load64(m+64) || !camera_mat {return 0;}
    let buf=load64(m+64);
    let i=0;while i<64 {store64(buf+i,load64(camera_mat+i));i=i+8;}
    let oz=0;if ortho {oz=distance_mm;}
    render_float(buf+76,oz,1000);
    render_float(buf+92,distance_mm+radius_mm*3+10,1000);
    let k=0;
    while k<3 {
        let p=0;if pan_nm {p=load64(pan_nm+k*8);}
        let o=0;if orig_nm {o=load64(orig_nm+k*8);}
        let uv=0;if u_m {uv=load64(u_m+k*8);}
        let vv=0;if v_m {vv=load64(v_m+k*8);}
        render_float(buf+64+k*4,p,1000000000);
        render_float(buf+80+k*4,o,1000000000);
        render_float(buf+96+k*4,uv,1000000);
        render_float(buf+112+k*4,vv,1000000);
        k=k+1;
    }
    gui__put32(buf+132,1);
    return 1;
}

fn render_sketch_draw(m,mesh,mode,first,count) {
    if !count {return 1;}
    if !m || !mesh {return 0;}
    let buf=load64(m+64);
    if !render_block_update(m,0,"sw_block0",0,buf,144) {return 0;}
    return render_draw(load64(m),load64(mesh+8),mode,first,count);
}
