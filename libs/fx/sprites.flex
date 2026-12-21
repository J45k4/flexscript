import "gpu.flex";
import "particles.flex";
import "../render.flex";
// One instanced draw per simulation. Premultiplied output with zero alpha for
// additive instances allows a mixed batch without changing submission order.
fn fx_sprites_new(d) {
    if !render_live(d) || render_is_webgpu(d) {return 0;}
    let m=render_material(d,fx_shader_sprites_vertex(),fx_shader_sprites_fragment());
    if !m {return 0;}
    render_material_state(m,1,0);render_material_blend(m,3);render_material_depth(m,0,0);
    let s=gui__zero(alloc(160),160);store64(s,d);store64(s+8,m);
    store64(s+16,render_array(d));store64(s+24,render_buffer(d));
    if !load64(s+16) || !load64(s+24) {fx_sprites_close(s);return 0;}
    fx_gpu__instances(d,load64(s+16),load64(s+24),7,1);
    fx_sprites_atlas(s,0,1,1);return s;
}
fn fx_sprites_atlas(s,texture,cols,rows) {
    if !s || !load64(s) || cols<1 || rows<1 || cols>4096 || rows>4096 {return 0;}
    store64(s+32,texture);store64(s+40,cols);store64(s+48,rows);return 1;
}
fn fx_sprites_draw(s,sim,view,depth,x,y,z) {
    if !s || !load64(s) || !sim || !view || load64(view+248)!=0 || !depth || !load64(depth+16) {return 0;}
    let d=load64(s);let m=load64(s+8);let count=fx_sim_count(sim);
    if load64(depth)!=d || load64(depth+24)!=render_view_width(view) || load64(depth+32)!=render_view_height(view) {return 0;}
    if !count {return 1;}
    if !render_upload(d,load64(s+24),0x8892,count*112,sim+24,0x88e0) {return 0;}
    // SpriteView contains the matrix, origin + atlas flag, grid + clip planes.
    let block=s+64;let matrix=render_view_matrix(view);
    let i=0;while i<64 {store64(block+i,load64(matrix+i));i=i+8;}
    gui__put32(block+64,x);gui__put32(block+68,y);gui__put32(block+72,z);gui__put32(block+76,load64(s+32)!=0);
    gui__put32(block+80,load64(s+40));gui__put32(block+84,load64(s+48));
    gui__put32(block+88,load64(view+232));gui__put32(block+92,load64(view+240));
    if !render_block(m,1,"sw_block4",4,block,96) {return 0;}
    render_gl(d,"glBindTextureUnit",0,render_target_texture(depth),0,0,0,0);
    render_gl(d,"glBindTextureUnit",1,load64(s+32),0,0,0,0);
    render_gl(d,"glBindVertexArray",load64(s+16),0,0,0,0,0);
    render_gl(d,"glDrawArraysInstanced",5,0,4,count,0,0);return 1;
}
fn fx_sprites_close(s) {
    if !s || !load64(s) {return 1;}
    render_material_close(load64(s+8));render_delete(load64(s),3,load64(s+16));render_delete(load64(s),2,load64(s+24));
    store64(s,0);return 1;
}
