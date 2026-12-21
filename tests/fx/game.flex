import "shaders-compiled.flex";
import "../../libs/fx.flex";
import "../../scripts/lib/build.flex";
fn energy(d,t) {
    let px=alloc(320*180*4);
    render_gl(d,"glGetTextureImage",render_target_texture(t),0,0x1903,0x1406,320*180*4,px);
    let sum=0;let i=0;
    while i<320*180 {sum=sum+render_load_f32(px+4*i,10000);i=i+1;}
    syscall(11,px,320*180*4,0,0,0,0);
    h_assert(!render_gl(d,"glGetError",0,0,0,0,0,0),"GL error");
    return sum;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let asset=0;if argc>1 {asset=fx_asset_load(load64(argv+8));}else {asset=fx_preset_fire();}
    h_assert(asset,"Cannot load asset");
    let sim=fx_sim_new(4096);
    h_assert(fx_sim_step(sim,asset,450)>0,"Empty simulation");
    let d=render_open_headless(320,180,1);h_assert(d,gui_error);
    let hdr=render_hdr_target(d,320,180);let aux=render_hdr_target(d,320,180);
    let depth=render_depth_target(d,320,180);let v=render_view();
    h_assert(render_view_look_at_xyz(v,3200,2100,7000,0,1200,0,0,1000000,0,320,180,1800000,100,100000),"View");
    h_assert(render_color_aux(hdr,aux) && render_color_depth(hdr,depth) && render_begin(d,hdr,320,180),"Attachments");
    let m=fx_screen(d,fx_shader_screen_vertex(),fx_shader_attachments_fragment());
    h_assert(m && render_fullscreen(m,0),gui_error);
    h_assert(energy(d,aux)>320*180*20000 && !energy(d,hdr),"HDR multiple outputs");
    h_assert(render_color_aux(hdr,0) && render_color_depth(hdr,0),"Detach");
    let sprites=fx_sprites_new(d);h_assert(sprites,gui_error);
    h_assert(fx_sprites_draw(sprites,sim,v,depth,0,0,0) && energy(d,hdr)>0,"Sprite batch");
    let post=fx_post_default(d,320,180);
    h_assert(post && fx_post_view(post,v) && fx_post_set(post,"ao",300) && fx_post_set(post,"reflections",200),gui_error);
    h_assert(fx_post_draw(post,hdr,depth,aux) && energy(d,aux)>0,"Post-processing");
    fx_post_close(post);
    let g=fx_gpu_new(d,1024);h_assert(g && fx_gpu_perspective(g,render_view_matrix(v),100,100000),"GPU camera");
    render_begin(d,hdr,320,180);
    h_assert(fx_gpu_draw(g,456,320,180,render_target_texture(depth)) && energy(d,hdr)>0,"Perspective embers");
    render_begin(d,hdr,320,180);
    render_gl(d,"glClearTexImage",render_target_texture(depth),0,0x1902,0x1406,0,0);
    h_assert(fx_gpu_draw(g,456,320,180,render_target_texture(depth)) && fx_sprites_draw(sprites,sim,v,depth,0,0,0) && !energy(d,hdr),"Occlusion");
    fx_gpu_close(g);fx_sprites_close(sprites);render_close(d);
    h_print(1,"Game camera and particle assets passed\n");return 0;
}
