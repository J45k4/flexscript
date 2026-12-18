// Three-point studio PBR-lite shader preset (SetaScript) with overlay modes
// (1..6) and optional rigid transform animation uniforms.

fn render_studio_material(d) {
    let m=render_material(d,render_shader_for(d,0),render_shader_for(d,1));
    if !m {return 0;}
    let buf=gui__zero(alloc(256),256);
    let z_scale=1000;let z_bias=0;
    if render_is_webgpu(d) {z_scale=500;z_bias=500;}
    render_float(buf+108,z_scale,1000);
    render_float(buf+124,z_bias,1000);
    store64(m+64,buf);
    return m;
}

fn render_studio_flush(m) {
    if !m || !load64(m+64) {return 0;}
    return render_block_update(m,0,"sw_block0",0,load64(m+64),256);
}

fn render_studio_bind_camera(m,camera_mat,eye_mm,basis,pan_nm,distance_mm,radius_mm,ortho,sel_first,sel_last) {
    if !m || !load64(m+8) || !load64(m+64) || !camera_mat || !eye_mm || !basis {return 0;}
    let buf=load64(m+64);
    let i=0;while i<64 {store64(buf+i,load64(camera_mat+i));i=i+8;}
    let oz=0;if ortho {oz=distance_mm;}
    render_float(buf+76,oz,1000);
    render_float(buf+92,distance_mm+radius_mm*3+10,1000);
    let k=0;
    while k<3 {
        let p=0;if pan_nm {p=load64(pan_nm+k*8);}
        render_float(buf+64+k*4,p,1000000000);
        render_float(buf+80+k*4,load64(eye_mm+k*8)*1000000+p,1000000000);
        render_float(buf+96+k*4,load64(basis+k*8),1000000);
        render_float(buf+112+k*4,load64(basis+24+k*8),1000000);
        render_float(buf+128+k*4,load64(basis+48+k*8),1000000);
        k=k+1;
    }
    gui__put32(buf+176,sel_first);
    gui__put32(buf+180,sel_last);
    gui__put32(buf+184,0);
    gui__put32(buf+188,0);
    gui__zero(buf+192,64);
    if !render_material_bind(m,0) {return 0;}
    return render_studio_flush(m);
}

fn render_studio_bind_view(m,view,radius_mm,sel_first,sel_last) {
    if !view {return 0;}
    return render_studio_bind_camera(m,render_view_matrix(view),render_view_eye(view),
        render_view_basis(view),render_view_pan(view),render_view_distance(view),
        radius_mm,render_view_proj(view)!=0,sel_first,sel_last);
}

fn render_studio_set_selection(m,sel_first,sel_last) {
    if !m || !load64(m+64) {return 0;}
    let buf=load64(m+64);
    gui__put32(buf+176,sel_first);
    gui__put32(buf+180,sel_last);
    return 1;
}

fn render_studio_set_motion(m,moving,axis_ptr,pivot_ptr,cs_ptr) {
    if !m || !load64(m+64) {return 0;}
    let buf=load64(m+64);
    gui__put32(buf+184,moving);
    if axis_ptr {
        let i=0;while i<12 {store8(buf+144+i,load8(axis_ptr+i));i=i+1;}
    }
    if pivot_ptr {
        let i=0;while i<12 {store8(buf+160+i,load8(pivot_ptr+i));i=i+1;}
    }
    if cs_ptr {
        let i=0;while i<4 {store8(buf+156+i,load8(cs_ptr+i));i=i+1;}
        i=0;while i<4 {store8(buf+172+i,load8(cs_ptr+4+i));i=i+1;}
    }
    return 1;
}

fn render_studio_set_overlay(m,overlay_mode) {
    if !m || !load64(m+64) {return 0;}
    gui__put32(load64(m+64)+188,overlay_mode);
    return 1;
}

fn render_studio_set_clip_slot(m,slot,enabled,nx_um,ny_um,nz_um,dist_nm) {
    if !m || !load64(m+64) || slot<0 || slot>3 {return 0;}
    let off=192+slot*16;
    let buf=load64(m+64);
    if !enabled {
        gui__zero(buf+off,16);
        return 1;
    }
    render_float(buf+off,nx_um,1000000);
    render_float(buf+off+4,ny_um,1000000);
    render_float(buf+off+8,nz_um,1000000);
    render_float(buf+off+12,dist_nm,1000000000);
    return 1;
}

fn render_studio_set_clip(m,enabled,nx_um,ny_um,nz_um,dist_nm) {
    if !m || !load64(m+64) {return 0;}
    if !enabled {
        gui__zero(load64(m+64)+192,64);
        return 1;
    }
    return render_studio_set_clip_slot(m,0,1,nx_um,ny_um,nz_um,dist_nm);
}

fn render_studio_draw(d,m,mesh,primitive,first,count) {
    if !count {return 1;}
    if !m || !mesh || !render_live(d) {return 0;}
    if !render_studio_flush(m) {return 0;}
    return render_draw(d,load64(mesh+8),primitive,first,count);
}

fn render_studio_draw_overlay(d,m,mesh,overlay_mode,primitive,first,count) {
    if !count {return 1;}
    if !m || !mesh || !render_live(d) {return 0;}
    render_studio_set_motion(m,0,0,0,0);
    render_studio_set_overlay(m,overlay_mode);
    let ok=render_studio_draw(d,m,mesh,primitive,first,count);
    render_studio_set_overlay(m,0);
    render_studio_flush(m);
    return ok;
}
