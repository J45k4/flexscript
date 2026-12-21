import "shaders-compiled.flex";
import "ruins.flex";
import "../../scripts/lib/build.flex";
fn check(ok) {if !ok {h_die(h_cat("Eclipse: ",gui_error));}return ok;}
fn main(argc,argv) {
    h_environment(argc,argv);
    let w=h_number(b_option(argc,argv,"--width","1280"));let h=h_number(b_option(argc,argv,"--height","720"));
    let path=b_option(argc,argv,"--capture",0);let seq=b_option(argc,argv,"--sequence",0);
    let frames=h_number(b_option(argc,argv,"--frames","0"));
    let start=h_number(b_option(argc,argv,"--time","2400"));
    let flags=0;if path || seq {flags=GUI_HIDDEN;if !frames {frames=1;}}
    let d=check(render_open_msaa("ECLIPSE  /  Flexscript",w,h,flags,1));
    let win=render_window(d);w=gui_pixel_width(win);h=gui_pixel_height(win);
    let vs=fx_shader_screen_vertex();
    let scene=check(fx_screen(d,vs,fx_shader_world_fragment()));
    render_material_depth(scene,1,1);
    let color=check(render_hdr_target(d,w,h));let depth=check(render_depth_target(d,w,h));
    let post=check(fx_post_default(d,w,h));
    let mesh=check(render_packed_mesh(d));let vertices=check(ruins(mesh));
    let stone=check(render_material(d,fx_shader_stone_vertex(),fx_shader_stone_fragment()));
    render_material_state(stone,0,0);
    let embers=check(fx_gpu_new(d,6500));
    let fog=check(fx_volume_new(d));
    let noise=check(fx_noise_volume(d,712));
    let pose=alloc(64);render_transform(pose,0,2000,10000,1000,1000,1000);
    let params=gui__zero(alloc(16),16);gui__put32(params+4,w);gui__put32(params+8,h);
    let event=gui_event();let frame=0;let running=1;let clock=gui_ticks();
    while running && (!frames || frame<frames) {
        while gui_poll(event) {
            if gui_event_kind(event)==GUI_QUIT || gui_event_kind(event)==GUI_CLOSE || (gui_event_kind(event)==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE) {running=0;}
        }
        let time=start+gui_ticks()-clock;if frames {time=start+frame*1000/30;}
        check(render_color_depth(color,depth));check(render_begin(d,color,w,h));
        gui__put32(params,time);check(render_block(scene,0,"sw_block0",0,params,16));
        check(render_fullscreen(scene,0));
        check(render_block(stone,0,"sw_block0",0,params,16));
        check(render_mesh_draw(mesh,stone,0,0,vertices));check(render_color_depth(color,0));
        check(fx_volume_draw(fog,depth,noise,pose,time));
        check(fx_gpu_draw(embers,time,w,h,render_target_texture(depth)));
        check(fx_post_draw(post,color,depth,0));
        h_assert(!render_gl(d,"glGetError",0,0,0,0,0,0),"GL error");
        if path && frame==frames-1 {check(render_capture_png(d,path,w,h,0));}
        if seq {let mark=h_mark();check(render_capture_ppm(d,h_cat3(seq,h_int(frame),".ppm")));h_reset(mark);}
        check(gui_gl_swap(win));frame=frame+1;
    }
    fx_volume_close(fog);render_texture_close(d,noise);
    fx_gpu_close(embers);render_material_close(stone);render_mesh_close(mesh);
    fx_post_close(post);render_target_close(depth);render_color_target_close(color);render_material_close(scene);
    render_close(d);gui_quit();return 0;
}
