// Backend-neutral 2D RGBA textures and SetaScript UI/Atlas quad helpers.

fn render_rgba_texture(d) {
    if !render_live(d) {return 0;}
    if render_is_webgpu(d) {
        return render_track(d,4,render__wgpu_call("wgpu_texture_create",load64(d+56),0,0,0,0,0));
    }
    let p=load64(d+24);gui__put32(p,0);render_gl(d,"glGenTextures",1,p,0,0,0,0);
    return render_track(d,4,gui__u32(p));
}

fn render_rgba_upload(d,texture,rgba,width,height,linear) {
    if !render_live(d) || !texture || !rgba || width<1 || height<1 {return 0;}
    if render_is_webgpu(d) {
        return render__wgpu_call("wgpu_texture_upload",load64(d+56),texture,rgba,width,height,linear!=0)!=0;
    }
    let filter=0x2600;if linear {filter=0x2601;}
    render_gl(d,"glBindTexture",0x0de1,texture,0,0,0,0);
    let args=gui__zero(alloc(88),88);
    store64(args,0x0de1);store64(args+16,0x8058);store64(args+24,width);store64(args+32,height);
    store64(args+48,0x1908);store64(args+56,0x1401);store64(args+64,rgba);
    let fn_ptr=gui_gl_cached_proc(load64(d),"glTexImage2D");
    let res=ffi_call_words(fn_ptr,args);
    syscall(11,args,88,0,0,0,0);
    if res==-10001 || res==-10002 || res==-10003 {return 0;}
    render_gl(d,"glTexParameteri",0x0de1,0x2801,filter,0,0,0);
    render_gl(d,"glTexParameteri",0x0de1,0x2800,filter,0,0,0);
    return 1;
}

fn render_rgba_sub(d,texture,rgba,width,height) {
    if !render_live(d) || !texture || !rgba || width<1 || height<1 {return 0;}
    if render_is_webgpu(d) {
        return render__wgpu_call("wgpu_texture_sub",load64(d+56),texture,rgba,width,height,0)!=0;
    }
    render_gl(d,"glBindTexture",0x0de1,texture,0,0,0,0);
    let args=gui__zero(alloc(88),88);
    store64(args,0x0de1);store64(args+32,width);store64(args+40,height);
    store64(args+48,0x1908);store64(args+56,0x1401);store64(args+64,rgba);
    let fn_ptr=gui_gl_cached_proc(load64(d),"glTexSubImage2D");
    let res=ffi_call_words(fn_ptr,args);
    syscall(11,args,88,0,0,0,0);
    return res!=-10001 && res!=-10002 && res!=-10003;
}

fn render_ui_quad(d) {
    let m=render_material(d,render_shader_for(d,2),render_shader_for(d,3));
    if !m {return 0;}
    render_material_state(m,0,0);
    render_material_depth(m,0,0);
    return m;
}

fn render_ui_draw(d,quad,texture,x,y,width,height) {
    if !quad || !texture || width<1 || height<1 {return 0;}
    if !render_viewport(d,x,y,width,height) {return 0;}
    if !render_texture(quad,0,"sw_r4000",0,0x0de1,texture) {return 0;}
    return render_fullscreen(quad,0);
}

fn render_atlas_quad(d) {
    let m=render_material(d,render_shader_for(d,4),render_shader_for(d,5));
    if !m {return 0;}
    render_material_state(m,0,0);
    render_material_depth(m,0,0);
    let buf=gui__zero(alloc(32),32);
    store64(m+64,buf);
    return m;
}

fn render_atlas_draw(d,quad,texture,cx,cy,ax,ay,dx,dy,scale,band_y,band_h,band_scale) {
    if !quad || !texture {return 0;}
    let buf=load64(quad+64);
    render_float(buf,cx,scale);render_float(buf+4,cy,scale);
    render_float(buf+8,ax,scale);render_float(buf+12,ay,scale);
    render_float(buf+16,dx,scale);render_float(buf+20,dy,scale);
    render_float(buf+24,band_y,band_scale);render_float(buf+28,band_h,band_scale);
    if !render_block(quad,0,"sw_block2",2,buf,32) {return 0;}
    if !render_texture(quad,0,"sw_r4000",0,0x0de1,texture) {return 0;}
    let vao=load64(d+48);
    if !vao {vao=render_array(d);if !vao {return 0;}store64(d+48,vao);}
    return render_draw(d,vao,4,0,6);
}

fn render_view_cube_draw(d,quad,atlas,basis,up_axis,vx,vy,vw,vh,face_h,atlas_h) {
    if !d || !quad || !atlas || !basis || vw<1 || vh<1 {return 0;}
    if !render_viewport(d,vx,vy,vw,vh) {return 0;}
    let face=alloc(48);
    let ok=1;let i=0;
    while i<6 && ok {
        if render_view_cube_face(face,basis,i,up_axis) {
            if !render_atlas_draw(d,quad,atlas,load64(face),load64(face+8),
                load64(face+16),load64(face+24),load64(face+32),load64(face+40),
                1800000,i*face_h,face_h,atlas_h) {ok=0;}
        }
        i=i+1;
    }
    syscall(11,face,48,0,0,0,0);
    return ok;
}
