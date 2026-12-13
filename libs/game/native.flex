// Native OpenGL adapter for the portable game_scene vertex stream.
// The application owns the window and supplies its own SetaScript materials.
import "../render.flex";
import "../game.flex";
import "view.flex";

fn game_batch_mesh(device) {
    let a=gui__zero(alloc(144),144);
    store64(a+8,3);store64(a+16,0x1402);
    store64(a+48,1);store64(a+56,3);store64(a+64,0x1402);store64(a+72,1);store64(a+80,6);
    store64(a+96,2);store64(a+104,4);store64(a+112,0x1401);store64(a+120,1);store64(a+128,12);
    let mesh=render_mesh(device,16,a,3);
    syscall(11,a,144,0,0,0,0);return mesh;
}
fn game_renderer(device,vs,fs,depth_vs,depth_fs,resolution) {
    let material=render_material(device,vs,fs);
    if !material {return 0;}
    if !render_depth_variant(material,depth_vs,depth_fs) {render_material_close(material);return 0;}
    let mesh=game_batch_mesh(device);
    if !mesh {render_material_close(material);return 0;}
    let shadow=render_depth_target(device,resolution,resolution);
    if !shadow {render_mesh_close(mesh);render_material_close(material);return 0;}
    let r=alloc(32);
    store64(r,device);store64(r+8,material);store64(r+16,mesh);store64(r+24,shadow);
    return r;
}
fn game_renderer_close(r) {
    if !r || !load64(r) {return 0;}
    render_target_close(load64(r+24));render_mesh_close(load64(r+16));
    render_material_close(load64(r+8));store64(r,0);return 1;
}
// Bindings 0/1 are the view and light matrices, 2 the depth texture.
// Pass only the shadow-casting prefix of the batch to the depth pass.
fn game_draw(r,scene,view,light,width,height,casters) {
    if !r || !load64(r) || !game_scene_ok(scene) {return 0;}
    let count=game_count(scene);
    if casters<0 || casters>count || casters%3 {return 0;}
    let d=load64(r);let m=load64(r+8);let mesh=load64(r+16);let shadow=load64(r+24);
    if !render_mesh_upload(mesh,game_vertices(scene),count,0x88e0) {return 0;}
    if !render_begin(d,shadow,width,height) {return 0;}
    if casters && (!render_block(m,2,"sw_block1",1,light,64) ||
        !render_mesh_draw(mesh,m,2,0,casters)) {return 0;}
    return render_begin(d,0,width,height) &&
        render_block(m,0,"sw_block0",0,view,64) &&
        render_block(m,0,"sw_block1",1,light,64) &&
        render_texture(m,0,"sw_r4002",2,0x0de1,render_target_texture(shadow)) &&
        render_mesh_draw(mesh,m,0,0,count);
}
