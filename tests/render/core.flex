import "../../examples/render/scene-content.flex";
global rt_checks=0;
fn rt(ok,message) {h_assert(ok,message);rt_checks=rt_checks+1;return 0;}
fn rt_read() {
    let w=gui_pixel_width(load64(demo_device));let h=gui_pixel_height(load64(demo_device));let pixels=alloc(w*h*3);
    rt(render_read_rgb8(demo_device,0,0,w,h,pixels,w*h*3),"Framebuffer RGB readback");
    return pixels;
}
fn rt_rgb_texture(d) {
    let pixels = alloc(18);
    let output = alloc(18);
    let i = 0;
    while i < 18 { store8(pixels + i, 17 + i * 11); i = i + 1; }
    rt(!render_texture_rgb8(d,3,2,pixels,17,0),"Short RGB texture buffer rejected");
    rt(!render_read_rgb8(d,0,0,3,2,output,17),"Short RGB readback buffer rejected");

    let buffer = render_buffer(d);
    render_gl(d,"glBindBuffer",0x88ec,buffer,0,0,0,0);
    render_gl(d,"glPixelStorei",0x0cf2,8,0,0,0,0);
    let texture = render_texture_rgb8(d,3,2,pixels,18,1);
    rt(texture,"RGB texture upload with mipmaps");
    let word = alloc(8);
    render_gl(d,"glGetIntegerv",0x88ef,word,0,0,0,0);
    rt(gui__u32(word)==buffer,"Unpack buffer binding restored");
    render_gl(d,"glGetIntegerv",0x0cf2,word,0,0,0,0);
    rt(gui__u32(word)==8,"Unpack row length restored");
    render_gl(d,"glBindBuffer",0x88ec,0,0,0,0,0);
    render_gl(d,"glPixelStorei",0x0cf2,0,0,0,0,0);

    render_gl(d,"glGenFramebuffers",1,word,0,0,0,0);
    let framebuffer = render_track(d,5,gui__u32(word));
    render_gl(d,"glBindFramebuffer",0x8d40,framebuffer,0,0,0,0);
    render_gl(d,"glFramebufferTexture2D",0x8d40,0x8ce0,0x0de1,texture,0,0);
    rt(render_gl(d,"glCheckFramebufferStatus",0x8d40,0,0,0,0,0)==0x8cd5,"RGB texture is framebuffer-complete");
    render_gl(d,"glBindBuffer",0x88eb,buffer,0,0,0,0);
    render_gl(d,"glPixelStorei",0x0d05,8,0,0,0,0);
    rt(render_read_rgb8(d,0,0,3,2,output,18),"Read RGB with independent pack state");
    rt(h_equal(h_sha_bytes(pixels,18),h_sha_bytes(output,18)),"Odd-width RGB rows round-trip exactly");
    render_gl(d,"glGetIntegerv",0x88ed,word,0,0,0,0);
    rt(gui__u32(word)==buffer,"Pack buffer binding restored");
    render_gl(d,"glGetIntegerv",0x0d05,word,0,0,0,0);
    rt(gui__u32(word)==8,"Pack alignment restored");
    render_gl(d,"glBindBuffer",0x88eb,0,0,0,0,0);
    render_gl(d,"glPixelStorei",0x0d05,4,0,0,0,0);
    render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
    render_delete(d,5,framebuffer);
    render_delete(d,4,texture);
    render_delete(d,2,buffer);
    syscall(11,pixels,18,0,0,0,0);
    syscall(11,output,18,0,0,0,0);
    syscall(11,word,8,0,0,0,0);
    return 0;
}
fn rt_device(directory) {
    demo_init(directory,GUI_HIDDEN);rt_rgb_texture(demo_device);demo_frame(0);let lit=rt_read();demo_frame(1);let shadow=rt_read();
    let n=gui_pixel_width(load64(demo_device))*gui_pixel_height(load64(demo_device));let differences=0;let darker=0;let colored=0;let i=0;
    while i<n {
        let a=lit+i*3;let b=shadow+i*3;if load8(b)+load8(b+1)+load8(b+2)>30 {colored=colored+1;}
        if load8(a)!=load8(b) || load8(a+1)!=load8(b+1) || load8(a+2)!=load8(b+2) {differences=differences+1;if load8(a)+load8(a+1)+load8(a+2)>load8(b)+load8(b+1)+load8(b+2) {darker=darker+1;}}i=i+1;
    }
    rt(colored>50000,"Custom material draws visible geometry");rt(differences>200 && darker*10>differences*9,"Depth pass produces visible physical shadows");
    let old=load64(demo_eye);store64(demo_eye,old+2000);demo_frame(1);let moved=rt_read();
    rt(!h_equal(h_sha_bytes(shadow,n*3),h_sha_bytes(moved,n*3)),"Moving camera changes rendered pixels");store64(demo_eye,old);
    rt(!render_mesh_draw(demo_mesh,demo_material,0,35,2),"Out-of-bounds draw rejected");
    rt(!render_mesh_upload(demo_mesh,0,36,0x88e4),"Null vertex upload rejected");
    rt(!render_depth_target(demo_device,0,1),"Invalid render target rejected");
    rt(!render_block(demo_material,0,"sw_block0",0,demo_camera,16),"Undersized uniform block rejected");
    let invalid_layout=gui__zero(alloc(48),48);store64(invalid_layout+8,3);store64(invalid_layout+16,0x1406);store64(invalid_layout+32,20);
    rt(!render_layout(demo_device,load64(demo_mesh+8),load64(demo_mesh+16),24,invalid_layout,1),"Attribute extending past its vertex rejected");
    let bad=render_material(demo_device,"#version 330 core\nthis is not GLSL", "#version 330 core\nout vec4 c;void main(){c=vec4(1);}");rt(!bad && h_len(gui_error)>0,"Shader diagnostic returned to caller");
    demo_frame(1);rt(!render_gl(demo_device,"glGetError",0,0,0,0,0,0),"Shader failure leaves renderer usable");
    let second=render_open("Renderer lifecycle test",64,64,GUI_HIDDEN);rt(second,"Second independent renderer");
    rt(!render_mesh_draw(demo_mesh,render_material(second,"#version 330 core\nvoid main(){gl_Position=vec4(0);}","#version 330 core\nout vec4 c;void main(){c=vec4(1);}"),0,0,3),"Cross-device material rejected");
    let tex_px=alloc(16);let ti=0;while ti<4 {store8(tex_px+ti*4,240);store8(tex_px+ti*4+1,40);store8(tex_px+ti*4+2,20);store8(tex_px+ti*4+3,255);ti=ti+1;}
    rt(!render_texture_2d(second,2,2,2,tex_px,16,0,1,0),"Invalid 2D texture channels rejected");
    rt(!render_texture_2d(second,2,2,4,tex_px,15,0,1,0),"Short 2D texture buffer rejected");
    let tex4=render_texture_2d(second,2,2,4,tex_px,16,1,1,1);rt(tex4>0,"RGBA8 2D texture upload with mipmaps and repeat wrap");
    let fs_mat=render_material(second,"#version 450 core\nvoid main(){vec2 v[3]=vec2[3](vec2(-1,-1),vec2(3,-1),vec2(-1,3));gl_Position=vec4(v[gl_VertexID],0,1);}","#version 450 core\nuniform sampler2D uTex;out vec4 c;void main(){c=texture(uTex,vec2(0.5,0.5));}");
    rt(fs_mat && render_material_state(fs_mat,0,0) && render_material_depth(fs_mat,0,0),"Fullscreen material depth state");
    rt(render_begin(second,0,64,64) && render_texture(fs_mat,0,"uTex",0,0x0de1,tex4) && render_fullscreen(fs_mat,0),"Fullscreen textured triangle draw");
    let fbuf=alloc(64*64*3);rt(render_read_rgb8(second,0,0,64,64,fbuf,64*64*3),"Fullscreen RGB readback");
    rt(load8(fbuf)>220 && load8(fbuf+1)<60 && load8(fbuf+2)<40,"2D RGBA texture sampled accurately in fullscreen pass");
    let ppm_path=h_join(directory,"test-capture.ppm");rt(render_capture_ppm(second,ppm_path),"PPM framebuffer capture");
    let ppm=h_read(ppm_path);rt(load8(ppm)==80 && load8(ppm+1)==54 && h_file_size>64*64*3,"PPM capture writes valid P6 image");
    rt(render_texture_close(second,tex4) && render_material_close(fs_mat),"Texture and fullscreen material closure");
    syscall(11,tex_px,16,0,0,0,0);syscall(11,fbuf,64*64*3,0,0,0,0);
    render_close(second);demo_frame(1);rt(!render_gl(demo_device,"glGetError",0,0,0,0,0,0),"Dispatch cache restores the original context");
    rt(render_window(demo_device)==load64(demo_device),"Live render_window accessor");
    rt(render_target_texture(demo_shadow)==load64(demo_shadow+8),"Render target texture accessor");
    rt(render_depth_compare(demo_shadow,1) && render_depth_compare(demo_shadow,0) && !render_gl(demo_device,"glGetError",0,0,0,0,0,0),"Depth target hardware compare toggle");
    render_mesh_close(demo_mesh);render_mesh_close(demo_mesh);rt(!render_mesh_draw(demo_mesh,demo_material,0,0,3),"Closed mesh rejected");
    render_material_close(demo_material);render_target_close(demo_shadow);rt(!render_target_texture(demo_shadow),"Closed target texture returns zero");render_close(demo_device);render_close(demo_device);rt(!render_live(demo_device) && !render_window(demo_device),"Closed device rejected");
    let external=gui_gl_open("External renderer context",64,64,GUI_HIDDEN,4,5,0);let attached=render_attach(external);rt(attached,"Attach caller-owned context");
    render_close(attached);rt(gui_gl_current(external),"Renderer leaves caller-owned window alive");gui_close(external);
    external=gui_gl_open("Stale renderer context",64,64,GUI_HIDDEN,4,5,0);attached=render_attach(external);gui_close(external);
    let replacement=render_open("Replacement context",64,64,GUI_HIDDEN);rt(!render_live(attached),"Window generation prevents stale renderer reuse");render_close(attached);rt(render_live(replacement),"Closing stale renderer preserves replacement");render_close(replacement);

    let sdev=render_open("Studio capture test",128,96,GUI_HIDDEN);rt(sdev,"Studio test device opened");
    let msaa_samples=render_samples(sdev);
    rt(msaa_samples>=1,"Default device reports valid sample count");
    rt(render_multisample(sdev,1) && render_multisample(sdev,0) && render_multisample(sdev,1) && !render_gl(sdev,"glGetError",0,0,0,0,0,0),"Multisample toggle leaves GL error-free");
    // Verify genuine subpixel MSAA blending on diagonal edges vs 1x binary edges.
    let aa_mat=render_material(sdev,
        "#version 450 core\nvoid main(){vec2 v[3]=vec2[3](vec2(-0.8,-0.8),vec2(0.8,-0.6),vec2(-0.4,0.8));gl_Position=vec4(v[gl_VertexID],0,1);}",
        "#version 450 core\nout vec4 c;void main(){c=vec4(1,1,1,1);}");
    rt(aa_mat && render_material_depth(aa_mat,0,0),"MSAA edge probe material compiled");
    rt(render_begin(sdev,0,128,96) && render_clear_color(sdev,0,0,0,255) && render_fullscreen(aa_mat,0) && render_finish(sdev,0),"MSAA diagonal triangle draw");
    let aa_buf=alloc(128*96*3);
    rt(render_read_rgb8(sdev,0,0,128,96,aa_buf,128*96*3),"MSAA RGB readback");
    let blended=0;let ai=0;while ai<128*96 {let ar=load8(aa_buf+ai*3);if ar>20 && ar<235 {blended=blended+1;}ai=ai+1;}
    rt(blended>20,"4x MSAA produces intermediate anti-aliased edge pixels");
    render_material_close(aa_mat);
    let no_msaa=render_open_msaa("No MSAA test",128,96,GUI_HIDDEN,0);
    rt(no_msaa && render_samples(no_msaa)==1,"Zero-sample device reports 1 sample");
    let aa_mat0=render_material(no_msaa,
        "#version 450 core\nvoid main(){vec2 v[3]=vec2[3](vec2(-0.8,-0.8),vec2(0.8,-0.6),vec2(-0.4,0.8));gl_Position=vec4(v[gl_VertexID],0,1);}",
        "#version 450 core\nout vec4 c;void main(){c=vec4(1,1,1,1);}");
    rt(render_begin(no_msaa,0,128,96) && render_clear_color(no_msaa,0,0,0,255) && render_fullscreen(aa_mat0,0) && render_finish(no_msaa,0),"1x diagonal triangle draw");
    rt(render_read_rgb8(no_msaa,0,0,128,96,aa_buf,128*96*3),"1x RGB readback");
    let blended0=0;ai=0;while ai<128*96 {let ar0=load8(aa_buf+ai*3);if ar0>20 && ar0<235 {blended0=blended0+1;}ai=ai+1;}
    rt(blended0==0,"1x device produces binary non-antialiased edge pixels");
    syscall(11,aa_buf,128*96*3,0,0,0,0);render_material_close(aa_mat0);
    render_close(no_msaa);
    rt(!render_open_msaa("Invalid MSAA test",64,64,GUI_HIDDEN,32),"Out-of-range MSAA sample count rejected");
    let smat=render_studio_material(sdev);rt(smat,"Studio PBR-lite shader compiled");
    let cmesh=render_colored_mesh(sdev);let smesh=render_shaded_mesh(sdev);
    rt(cmesh && smesh,"Standard colored and shaded meshes created");
    let sverts=gui__zero(alloc(84),84);
    render_float(sverts,-20,1000);render_float(sverts+4,-20,1000);render_float(sverts+8,0,1000);store8(sverts+12,80);store8(sverts+13,180);store8(sverts+14,140);store8(sverts+15,255);render_float(sverts+24,1,1);
    render_float(sverts+28,20,1000);render_float(sverts+32,-20,1000);render_float(sverts+36,0,1000);store8(sverts+40,80);store8(sverts+41,180);store8(sverts+42,140);store8(sverts+43,255);render_float(sverts+52,1,1);
    render_float(sverts+56,0,1000);render_float(sverts+60,20,1000);render_float(sverts+64,0,1000);store8(sverts+68,80);store8(sverts+69,180);store8(sverts+70,140);store8(sverts+71,255);render_float(sverts+80,1,1);
    rt(render_mesh_upload(smesh,sverts,3,0x88e4),"Shaded triangle uploaded");
    syscall(11,sverts,84,0,0,0,0);
    let sbasis=alloc(72);let seye=demo_vector(0,0,0);let starget=demo_vector(0,0,0);let scam=alloc(64);
    rt(render_basis_standard_view(sbasis,0),"Front standard view basis");
    rt(render_orbit_eye(seye,starget,sbasis,100),"Orbit eye from standard basis");
    let sup=demo_vector(load64(sbasis+24),load64(sbasis+32),load64(sbasis+40));
    rt(render_camera(scam,seye,starget,sup,128,96,1900000,1,300),"Studio test camera");
    rt(render_begin(sdev,0,128,96) && render_clear_color(sdev,20,29,33,255),"Clear color");
    rt(render_studio_bind_camera(smat,scam,seye,sbasis,0,100,25,0,0,0),"Studio camera uniforms");
    rt(render_mesh_draw_mode(smesh,smat,0,4,0,3),"Draw shaded triangle by mode");
    let sv=render_view();let so=render_orbit(RENDER_UP_Z);
    rt(render_orbit_standard_view(so,0) && render_orbit_sync_view(so,sv,128,96),"Orbit sync view for studio");
    rt(render_studio_bind_view(smat,sv,render_orbit_radius(so),0,0),"Studio view uniforms");
    rt(render_mesh_draw_mode(smesh,smat,0,4,0,3),"Draw shaded triangle via studio bind view");
    syscall(11,sv,render_view_bytes(),0,0,0,0);syscall(11,so,render_orbit_bytes(),0,0,0,0);
    rt(render_studio_draw_overlay(sdev,smat,smesh,0,4,0,0),"Zero-count overlay draw succeeds");
    rt(render_finish(sdev,0),"Swap-free glFinish");
    let png_path=h_join(directory,"studio-capture.png");let dims=alloc(16);
    rt(render_capture_png(sdev,png_path,1600,1200,dims) && load64(dims)>0 && load64(dims+8)>0,"Framebuffer captured to PNG");
    let png_data=h_read(png_path);
    rt(h_file_size>64 && load8(png_data)==137 && load8(png_data+1)==80 && load8(png_data+2)==78 && load8(png_data+3)==71 && load8(png_data+12)==73 && load8(png_data+13)==72 && load8(png_data+14)==68 && load8(png_data+15)==82,"Captured file has valid PNG header");
    syscall(11,sbasis,72,0,0,0,0);syscall(11,scam,64,0,0,0,0);syscall(11,dims,16,0,0,0,0);
    render_mesh_close(cmesh);render_mesh_close(smesh);render_material_close(smat);render_close(sdev);

    syscall(11,lit,n*3,0,0,0,0);syscall(11,shadow,n*3,0,0,0,0);syscall(11,moved,n*3,0,0,0,0);gui_quit();return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);rt(render_f32(1,1)==1065353216 && render_f32(-1,1)==3212836864,"Signed float conversion");
    rt(render_f32(32000000000000,1000000000)==1190789120,"Wide-coordinate float conversion");rt(render_f32(16777217,1)==1266679809,"Original half-up rounding");
    let matrix=alloc(64);let eye=demo_vector(0,0,5000);let target=demo_vector(0,0,0);let up=demo_vector(0,1000000,0);
    rt(render_camera(matrix,eye,target,up,800,600,1000000,100,10000),"Camera matrix construction");
    rt(gui__u32(matrix+48)==0 && gui__u32(matrix+52)==0 && gui__u32(matrix+60)==render_f32(5,1),"Target projects to screen center with positive clip W");
    rt(!render_camera(matrix,eye,eye,up,800,600,1000000,100,10000),"Degenerate camera rejected");
    let bf=alloc(24);let br=alloc(24);let bu=alloc(24);
    rt(render_camera_basis(bf,br,bu,eye,target,up) && load64(bf+16)== -1000000 && load64(br)==1000000 && load64(bu+8)==1000000,"Camera orthonormal basis extraction");
    let ortho_c=demo_vector(10000,0,0);let ortho_f=demo_vector(0,0,-1000000);
    rt(render_ortho_camera(matrix,ortho_c,ortho_f,up,20000,20000,50000) && gui__u32(matrix)==render_f32(1,20) && gui__u32(matrix+48)==render_f32(-1,2),"Orthographic camera from forward/up");
    rt(!render_ortho_camera(matrix,ortho_c,up,up,20000,20000,50000),"Parallel ortho direction/up rejected");
    render_transform(matrix,1000,2000,3000,500,1000,2000);
    rt(gui__u32(matrix)==render_f32(1,2) && gui__u32(matrix+40)==render_f32(2,1) && gui__u32(matrix+48)==render_f32(1,1) && gui__u32(matrix+56)==render_f32(3,1),"Transform scale/translation matrix");
    render_mat_ypr(matrix,1000,0,-2000,1000000,0,0,1000000,0,1000000);
    rt(gui__u32(matrix+8)==render_f32(1,1) && gui__u32(matrix+32)==render_f32(-1,1) && gui__u32(matrix+56)==render_f32(-2,1),"Yaw/pitch/roll model matrix");
    syscall(11,bf,24,0,0,0,0);syscall(11,br,24,0,0,0,0);syscall(11,bu,24,0,0,0,0);
    let ortho_basis=gui__zero(alloc(72),72);
    store64(ortho_basis,1000000);store64(ortho_basis+32,1000000);store64(ortho_basis+64,1000000);
    rt(render_orthographic_view(matrix,demo_vector(500,-1000,3000),ortho_basis,5000,2000,10000),"Orthographic transform");
    rt(gui__u32(matrix)==render_f32(1,5) && gui__u32(matrix+20)==render_f32(1,2) &&
       gui__u32(matrix+48)==render_f32(-1,10) && gui__u32(matrix+52)==render_f32(1,2),
       "Orthographic scale and translation");
    rt(!render_orthographic_view(matrix,eye,ortho_basis,0,2000,10000),"Invalid orthographic extent rejected");
    let packed=alloc(36*36);
    rt(render_packed_box(packed,0,0,0,0,2000,1000,1000,0xf1e2d3c4)==36,"Packed box emits twelve triangles");
    rt(gui__u32(packed)==render_f32(-1,1) && gui__u32(packed+4)==render_f32(1,2) &&
       gui__u32(packed+16)==render_f32(1,1) && gui__u32(packed+32)==0xf1e2d3c4,
       "Packed attributes match the documented layout");
    syscall(11,ortho_basis,72,0,0,0,0);syscall(11,packed,36*36,0,0,0,0);
    let basis=alloc(72);rt(render_basis_angles(basis,45000,35264,0),"Isometric basis");
    rt(render_basis_rotate(basis,10000,-5000),"Basis orbit rotate");
    rt(render_basis_align_normal(basis,demo_vector(0,0,1000000000)),"Basis align normal");
    let r_orig=alloc(24);let r_dir=alloc(24);
    rt(render_unproject_ray(r_orig,r_dir,eye,target,up,0,801,601,1000000,5000,0,400,300),"Unproject perspective center ray");
    rt(load64(r_dir+16)<0 && render__abs(load64(r_dir))<1000 && render__abs(load64(r_dir+8))<1000,"Center ray points along -Z");
    let p_u=alloc(8);let p_v=alloc(8);let p_t=alloc(8);
    rt(render_ray_plane_hit(r_orig,r_dir,2,0,0,p_u,p_v,p_t) && render__abs(load64(p_u))<1000 && render__abs(load64(p_v))<1000,"Ray hits XY plane near origin");
    let ortho_orig=alloc(24);let ortho_dir=alloc(24);
    rt(render_unproject_ray(ortho_orig,ortho_dir,eye,target,up,0,801,601,1900000,5000,1,450,300),"Unproject orthographic offset ray");
    rt(render__abs(load64(ortho_dir))<1000 && load64(ortho_orig)>0,"Orthographic ray is parallel with shifted origin");
    let ndir=alloc(24);rt(render__normalize_1e9(ndir,r_dir),"Normalize ray direction");
    let sa=alloc(24);let sb=alloc(24);let hit=alloc(40);
    store64(sa,-10000000);store64(sa+8,0);store64(sa+16,0);
    store64(sb,10000000);store64(sb+8,0);store64(sb+16,0);
    rt(render_ray_segment_hit(sa,sb,r_orig,ndir,8,601,5,0,hit) && load64(hit+8)>0,"Segment ray hit near center");
    syscall(11,basis,72,0,0,0,0);syscall(11,r_orig,24,0,0,0,0);syscall(11,r_dir,24,0,0,0,0);
    syscall(11,ortho_orig,24,0,0,0,0);syscall(11,ortho_dir,24,0,0,0,0);syscall(11,ndir,24,0,0,0,0);
    syscall(11,sa,24,0,0,0,0);syscall(11,sb,24,0,0,0,0);syscall(11,hit,40,0,0,0,0);
    syscall(11,p_u,8,0,0,0,0);syscall(11,p_v,8,0,0,0,0);syscall(11,p_t,8,0,0,0,0);

    // fixed3_atan2_mdeg across octants and cardinals
    rt(fixed3_atan2_mdeg(0,0)==0 && fixed3_atan2_mdeg(0,100)==0 && fixed3_atan2_mdeg(100,0)==90000,"atan2 cardinals 0/+90");
    rt(fixed3_atan2_mdeg(0,-100)==180000 && fixed3_atan2_mdeg(-100,0)== -90000,"atan2 cardinals 180/-90");
    rt(render__abs(fixed3_atan2_mdeg(100,100)-45000)<=1 && render__abs(fixed3_atan2_mdeg(100,-100)-135000)<=1,"atan2 diagonals +45/+135");
    rt(render__abs(fixed3_atan2_mdeg(-100,-100)+135000)<=1 && render__abs(fixed3_atan2_mdeg(-100,100)+45000)<=1,"atan2 diagonals -135/-45");

    // render_camera_from_basis matches render_camera_into
    let tv=render_view();let cb_mat=alloc(64);let cb_basis=alloc(72);
    render_basis_standard_view_up(cb_basis,0,RENDER_UP_Y);
    let cb_eye=demo_vector(0,0,5000);
    rt(render_camera_from_basis(cb_mat,cb_eye,cb_basis,800,600,1000000,100,10000),"render_camera_from_basis succeeds");
    rt(gui__u32(cb_mat+48)==0 && gui__u32(cb_mat+52)==0 && gui__u32(cb_mat+60)==render_f32(5,1),"render_camera_from_basis matches render_camera");

    // render_view_look_at, project <-> unproject round-trip in PERSPECTIVE, ORTHO_FOCAL, ORTHO_BOX
    let xyd=alloc(24);let vo=alloc(24);let vd=alloc(24);let vp=alloc(24);
    rt(render_view_look_at_xyz(tv,0,0,5000,0,0,0,0,1000000,0,801,601,1900000,50,50000),"render_view_look_at_xyz");
    rt(render_view_project_mm(tv,400,-250,0,xyd),"Perspective project_mm");
    rt(render_view_unproject_ray(tv,load64(xyd),load64(xyd+8),vo,vd),"Perspective unproject_ray");
    let tx_um=400*1000;let ty_um=-250*1000;
    rt(render_ray_point(vp,vo,vd,load64(xyd+16)) && render__abs(load64(vp)/1000-tx_um)<8000 && render__abs(load64(vp+8)/1000-ty_um)<8000,"Perspective project/unproject round-trip");

    // ORTHO_BOX including vertical look pole
    rt(render_view_ortho(tv,0,5000,0,0,-1000000,0,400,300,8000,800,600,RENDER_UP_Y),"render_view_ortho vertical pole");
    rt(render_view_project_mm(tv,100,4000,-50,xyd),"Ortho-box project_mm");
    rt(render_view_unproject_ray(tv,load64(xyd),load64(xyd+8),vo,vd),"Ortho-box unproject_ray");
    rt(load64(vd+8)== -1000000 && render__abs(load64(vo)/1000000-100)<=1 && render__abs(load64(vo+16)/1000000+50)<=1,"Ortho-box project/unproject round-trip");

    // render_view_in_frustum
    rt(render_view_look_at_xyz(tv,0,0,5000,0,0,0,0,1000000,0,800,600,1900000,100,10000),"Frustum perspective setup");
    rt(render_view_in_frustum(tv,0,0,0,50),"Origin inside frustum");
    rt(!render_view_in_frustum(tv,0,0,4950,20),"Behind near plane culled");
    rt(!render_view_in_frustum(tv,0,0,-6000,20),"Beyond far plane culled");
    rt(!render_view_in_frustum(tv,5000,0,0,50),"Outside side plane culled");

    // render_orbit lifecycle (Z-up and Y-up): frame_bounds, begin/move/end, pivot anchor, rim roll, zoom, save/load, view cube
    let orb=render_orbit(RENDER_UP_Z);
    let low_b=demo_vector(-100000000,-50000000,0);let high_b=demo_vector(100000000,50000000,40000000);
    rt(render_orbit_frame_bounds(orb,low_b,high_b) && render_orbit_radius(orb)==200,"Orbit frame bounds radius");
    rt(render_orbit_standard_view(orb,0) && render_orbit_sync_view(orb,tv,800,600),"Orbit Z-up sync");
    let snap=alloc(render_orbit_state_bytes());let orb2=render_orbit(RENDER_UP_Z);
    render_orbit_save(orb,snap);
    let hit_pt=demo_vector(50000000,0,20000000);
    rt(render_orbit_begin(orb,tv,RENDER_DRAG_ORBIT,480,300,hit_pt,800,600),"Orbit begin with anchor hit");
    rt(!render_orbit_move(orb,tv,481,301,800,600) && !render_orbit_moved(orb),"Orbit move deadzone keeps moved=0");
    rt(render_orbit_move(orb,tv,560,330,800,600) && render_orbit_moved(orb),"Orbit drag moves camera");
    rt(render_view_project_nm(tv,50000000,0,20000000,xyd) && render__abs(load64(xyd)-480)<=2 && render__abs(load64(xyd+8)-300)<=2,"Orbit preserves anchored pivot point");
    rt(render_orbit_end(orb) && !render_orbit_active(orb),"Orbit end clears active");
    // Rim roll gesture near edge
    rt(render_orbit_begin(orb,tv,RENDER_DRAG_ORBIT,790,300,0,800,600) && render_orbit_move(orb,tv,790,380,800,600) && render_orbit_end(orb),"Orbit rim roll drag");
    // Ortho focal projection & zoom cursor anchor
    render_orbit_set_ortho(orb,1);
    rt(render_orbit_zoom_wheel(orb,tv,2,500,250,800,600,1) && render_orbit_zoom(orb)<280,"Orbit cursor zoom");
    rt(render_view_project_nm(tv,0,0,0,xyd) && render_view_unproject_ray(tv,load64(xyd),load64(xyd+8),vo,vd),"Ortho-focal project/unproject");
    // Save / load / copy restore
    render_orbit_load(orb,snap);
    render_orbit_copy(orb2,orb);
    rt(render_orbit_zoom(orb2)==280 && render_orbit_ortho(orb2)==0,"Orbit save/load/copy restores state");

    // View cube pick Z-up and Y-up
    let cf=alloc(48);
    render_orbit_standard_view(orb,0);
    rt(render_view_cube_pick(render_orbit_basis(orb),RENDER_UP_Z,48,48,96,cf)==0,"View cube Z-up front pick");
    render_orbit_standard_view(orb,2);
    rt(render_view_cube_pick(render_orbit_basis(orb),RENDER_UP_Z,48,48,96,cf)==2,"View cube Z-up top pick");
    let orby=render_orbit(RENDER_UP_Y);
    render_orbit_standard_view(orby,0);
    rt(render_view_cube_pick(render_orbit_basis(orby),RENDER_UP_Y,48,48,96,cf)==0,"View cube Y-up front pick");
    render_orbit_standard_view(orby,1);
    rt(render_view_cube_pick(render_orbit_basis(orby),RENDER_UP_Y,48,48,96,cf)==1,"View cube Y-up right pick");
    render_orbit_standard_view(orby,2);
    rt(render_view_cube_pick(render_orbit_basis(orby),RENDER_UP_Y,48,48,96,cf)==2,"View cube Y-up top pick");

    syscall(11,tv,render_view_bytes(),0,0,0,0);syscall(11,cb_mat,64,0,0,0,0);syscall(11,cb_basis,72,0,0,0,0);
    syscall(11,xyd,24,0,0,0,0);syscall(11,vo,24,0,0,0,0);syscall(11,vd,24,0,0,0,0);syscall(11,vp,24,0,0,0,0);
    syscall(11,orb,render_orbit_bytes(),0,0,0,0);syscall(11,orb2,render_orbit_bytes(),0,0,0,0);
    syscall(11,orby,render_orbit_bytes(),0,0,0,0);syscall(11,snap,render_orbit_state_bytes(),0,0,0,0);
    syscall(11,cf,48,0,0,0,0);
    let gpu=0;let i=1;while i<argc {if h_equal(load64(argv+i*8),"--gpu") {gpu=1;}i=i+1;}
    if gpu {rt_device(b_option(argc,argv,"--shaders","build/render"));}
    h_print(1,h_cat(h_int(rt_checks)," renderer checks passed\n"));return 0;
}
