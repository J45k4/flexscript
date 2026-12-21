import "shaders-compiled.flex";
import "../render.flex";
fn fx_screen(d,vs,fs) {
    let m=render_material(d,vs,fs);
    if m {render_material_state(m,0,0);render_material_depth(m,0,0);}
    return m;
}
fn fx_sampler(m,name,unit,target) {
    return render_texture(m,0,name,unit,0x0de1,render_target_texture(target));
}
fn fx_post_default(d,w,h) {
    return fx_post_new(d,w,h,fx_shader_screen_vertex(),fx_shader_bloom_fragment(),fx_shader_composite_fragment());
}
// Four progressively wider bloom scales, followed by the 64-byte Settings
// block at +72 and a 16-byte bloom level block at +136.
fn fx_post_new(d,w,h,vs,down,composite) {
    if w<16 || h<16 {return 0;}
    let p=gui__zero(alloc(152),152);store64(p,d);store64(p+8,w);store64(p+16,h);
    store64(p+24,fx_screen(d,vs,down));store64(p+32,fx_screen(d,vs,composite));
    if !load64(p+24) || !load64(p+32) {fx_post_close(p);return 0;}
    let i=0;while i<4 {
        w=w/2;h=h/2;let t=render_hdr_target(d,w,h);
        if !t {fx_post_close(p);return 0;}
        store64(p+40+i*8,t);i=i+1;
    }
    fx_post_set(p,"exposure",1000);fx_post_set(p,"bloom",280);fx_post_set(p,"focus",100);
    fx_post_set(p,"rangeMM",100000);fx_post_set(p,"tanHalf",460);fx_post_set(p,"saturation",1000);
    return p;
}
fn fx_post_set(p,name,value) {
    if !p || !load64(p) || !name {return 0;}
    let names="exposure bloom focus aperture ao fog distortion shutter motionX motionY nearMM rangeMM tanHalf reflections saturation fringe";
    let slot=0;
    while slot<16 {
        let i=0;
        while load8(names+i)>32 && load8(names+i)==load8(name+i) {i=i+1;}
        if load8(names+i)<=32 && !load8(name+i) {gui__put32(p+72+slot*4,value);return 1;}
        while load8(names)>32 {names=names+1;}
        names=names+1;slot=slot+1;
    }
    return 0;
}
fn fx_post_view(p,v) {
    if !v || render_view_proj(v)!=0 || load64(v+224)<=0 {return 0;}
    return fx_post_set(p,"nearMM",load64(v+232)) && fx_post_set(p,"rangeMM",load64(v+240)) &&
        fx_post_set(p,"tanHalf",1000000000/load64(v+224));
}
fn fx_post_bloom(p,scene) {
    let d=load64(p);let src=scene;let m=load64(p+24);
    let i=0;while i<4 {
        let t=load64(p+40+i*8);
        gui__put32(p+136,i);
        if !render_begin(d,t,1,1) || !fx_sampler(m,"sw_r4002",0,src) || !render_block(m,0,"sw_block0",0,p+136,16) || !render_fullscreen(m,0) {return 0;}
        src=t;i=i+1;
    }
    return 1;
}
fn fx_post_draw(p,scene,depth,destination) {
    if !p || !load64(p) || !scene || !depth || destination==scene || destination==depth {return 0;}
    if load64(scene)!=load64(p) || load64(depth)!=load64(p) || !load64(scene+16) || !load64(depth+16) {return 0;}
    if !fx_post_bloom(p,scene) {return 0;}
    let d=load64(p);let m=load64(p+32);
    return render_begin(d,destination,load64(p+8),load64(p+16)) &&
        render_block(m,0,"sw_block0",0,p+72,64) &&
        fx_sampler(m,"sw_r4002",0,scene) && fx_sampler(m,"sw_r4004",1,depth) &&
        fx_sampler(m,"sw_r4006",2,load64(p+40)) && fx_sampler(m,"sw_r4008",3,load64(p+48)) &&
        fx_sampler(m,"sw_r4010",4,load64(p+56)) && fx_sampler(m,"sw_r4012",5,load64(p+64)) && render_fullscreen(m,0);
}
fn fx_post_close(p) {
    if !p || !load64(p) {return 1;}
    render_material_close(load64(p+24));render_material_close(load64(p+32));
    let i=0;while i<4 {render_color_target_close(load64(p+40+i*8));i=i+1;}
    store64(p,0);return 1;
}
fn fx_noise_volume(d,seed) {
    let n=64*64*64;let data=alloc(n);let i=0;
    while i<n {
        seed=(seed*1664525+1013904223)&0xffffffff;
        store8(data+i,seed>>24);i=i+1;
    }
    let tex=render_volume_r8(d,64,data,n);syscall(11,data,n,0,0,0,0);return tex;
}
// Volume block matches the typed declaration in volume-fragment.seta.
fn fx_volume_new(d) {
    let m=fx_screen(d,fx_shader_screen_vertex(),fx_shader_volume_fragment());
    if !m {return 0;}
    let v=gui__zero(alloc(120),120);store64(v,m);
    fx_volume_ring(v,0,3000,0,2700,1000);
    fx_volume_projection(v,0,100000,460);
    return v;
}
fn fx_volume_ring(v,x,y,z,radius,density) {
    if !v || !load64(v) || radius<=0 || density<0 {return 0;}
    gui__put32(v+72,x);gui__put32(v+76,y);gui__put32(v+80,z);
    gui__put32(v+84,radius);gui__put32(v+100,density);return 1;
}
fn fx_volume_projection(v,near_mm,far_mm,tan_half) {
    if !v || !load64(v) || near_mm<0 || far_mm<=near_mm || tan_half<=0 {return 0;}
    gui__put32(v+88,near_mm);gui__put32(v+92,far_mm);gui__put32(v+96,tan_half);return 1;
}
fn fx_volume_draw(v,depth,noise,camera_to_world,time_ms) {
    if !v || !load64(v) || !depth || !noise || !camera_to_world {return 0;}
    let m=load64(v);
    render__view_copy(v+8,camera_to_world,64);gui__put32(v+104,time_ms);
    return render_block(m,0,"sw_block0",0,v+8,112) &&
        fx_sampler(m,"sw_r4002",0,depth) && render_texture(m,0,"sw_r4004",1,0x806f,noise) &&
        render_material_blend(m,2) && render_fullscreen(m,1);
}
fn fx_volume_close(v) {
    if !v || !load64(v) {return 1;}
    render_material_close(load64(v));store64(v,0);return 1;
}
