import "atlas.flex";

// Shared dispatch for OpenGL and browser device adapters. The caller
// supplies the compiled full-screen material with depth testing disabled.
// Four RGBA8 surfaces include one CPU input, two ping-pong buffers and
// the provisional velocity field. No render result returns to gameplay.
fn plume_new(d,material) {
    let p=gui__zero(alloc(216),216);
    store64(p,material);
    let i=8;
    while i<=32 {
        let h=1024;if i==8 {h=512;}
        let field=render_field(d,1024,h);
        if !field {plume_close(p);return 0;}
        store64(p+i,field);i=i+8;
    }
    return p;
}
fn plume_close(p) {
    if !p {return 0;}
    let i=8;
    while i<=32 {
        let t=load64(p+i);
        if t {render_color_target_close(t);store64(p+i,0);}
        i=i+8;
    }
    return 1;
}
fn plume_grid(p) {return p+40;}
fn plume_origin(p) {return p+72;}
fn plume_density(p) {return render_target_texture(load64(p+24));}
fn plume_velocity(p) {return render_target_texture(load64(p+32));}
fn plume_pass(p,stage,target,motion,pressure,w,h) {
    let m=load64(p);
    render_float(p+56,stage,1);
    return render_field_begin(target,w,h) &&
        render_texture(m,0,"sw_r4002",2,0x0de1,render_target_texture(motion)) &&
        render_texture(m,0,"sw_r4006",6,0x0de1,render_target_texture(pressure)) &&
        render_block(m,0,"sw_block10",10,p+56,16) && render_fullscreen(m,0);
}
// Origin is in thousandths of a coarse cell. Use a simulation clock,
// not elapsed wall time. It keeps vortices fixed to world coordinates
// even when the bounds of the active region change.
fn plume_solve(p,a,x,y,z,ms) {
    if !p || !load64(p+8) || !a || !load64(a+48) {return 0;}
    let m=load64(p);let raw=load64(p+8);let v=load64(p+16);
    let b=load64(p+24);let c=load64(p+32);
    let nx=air_atlas_width(a);let ny=air_atlas_height(a);
    if !render_field_upload(raw,nx,ny,a+64,nx*ny*4,p+88) {return 0;}
    let i=0;
    while i<4 {render_float(p+40+i*4,load64(a+24+i*8),1);i=i+1;}
    render_float(p+60,ms-y,1000);render_float(p+64,x,1000);render_float(p+68,z,1000);
    render_float(p+72,x,1000);render_float(p+76,y,1000);render_float(p+80,z,1000);render_float(p+84,ms,1000);
    let w=air_fine_width(a);let h=air_fine_height(a);
    return render_texture(m,0,"sw_r4000",0,0x0de1,render_target_texture(raw)) &&
        render_block(m,0,"sw_block4",4,p+40,16) &&
        plume_pass(p,0,v,raw,raw,w,h) &&
        plume_pass(p,1,b,v,raw,w,h) &&
        plume_pass(p,2,c,v,b,w,h) &&
        plume_pass(p,3,b,v,c,w,h) &&
        plume_pass(p,4,c,v,b,w,h) &&
        plume_pass(p,5,b,c,v,w,h);
}
