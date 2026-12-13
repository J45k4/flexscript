import "matrix.flex";
// Camera positions/targets are millimetres; up and focal length are millionths.
// Output is a column-major binary32 view/projection matrix for OpenGL.
fn render_transform(out,x_mm,y_mm,z_mm,sx_m,sy_m,sz_m) {
    render_identity(out);render_float(out,sx_m,1000);render_float(out+20,sy_m,1000);render_float(out+40,sz_m,1000);
    render_float(out+48,x_mm,1000);render_float(out+52,y_mm,1000);render_float(out+56,z_mm,1000);return out;
}
// Right-handed Y-up model matrix: Yaw * Pitch * Roll + translation (mm).
// Sine/cosine components are millionths (-1000000..+1000000).
fn render_mat_ypr(out,x_mm,y_mm,z_mm,sy,cy,sp,cp,sr,cr) {
    let sy_sp=(sy*sp)/1000000;let cy_sp=(cy*sp)/1000000;
    render_float(out+0,(cy*cr+sy_sp*sr)/1000000,1000000);
    render_float(out+4,-(cp*sr)/1000000,1000000);
    render_float(out+8,(sy*cr-cy_sp*sr)/1000000,1000000);
    render_float(out+12,0,1);
    render_float(out+16,(cy*sr-sy_sp*cr)/1000000,1000000);
    render_float(out+20,(cp*cr)/1000000,1000000);
    render_float(out+24,(sy*sr+cy_sp*cr)/1000000,1000000);
    render_float(out+28,0,1);
    render_float(out+32,-(sy*cp)/1000000,1000000);
    render_float(out+36,-sp,1000000);
    render_float(out+40,(cy*cp)/1000000,1000000);
    render_float(out+44,0,1);
    render_float(out+48,x_mm,1000);
    render_float(out+52,y_mm,1000);
    render_float(out+56,z_mm,1000);
    render_float(out+60,1,1);
    return out;
}
fn render_camera(out,eye,target,up,width,height,focal,near,far) {
    let vectors=alloc(72);
    let ok=render_camera_into(out,eye,target,up,width,height,focal,near,far,vectors);
    syscall(11,vectors,72,0,0,0,0);return ok;
}

// Orthographic view/projection matrix deriving the orthonormal basis from
// forward (direction) and up (millionths), delegating to render_orthographic_view.
fn render_ortho_camera(out,center,forward,up,half_w,half_h,half_d) {
    if !out || !center || !forward || !up || half_w<1 || half_w>1000000000 || half_h<1 || half_h>1000000000 || half_d<1 || half_d>1000000000 {return gui__fail("Invalid orthographic camera");}
    let basis=alloc(72);let r=basis;let u=basis+24;let f=basis+48;let i=0;
    while i<3 {
        let c=load64(center+i*8);let d=load64(forward+i*8);let v=load64(up+i*8);
        if c< -1000000000 || c>1000000000 || d< -1000000000 || d>1000000000 || v< -1000000 || v>1000000 {syscall(11,basis,72,0,0,0,0);return gui__fail("Camera vector exceeds local frame");}
        store64(f+i*8,d);i=i+1;
    }
    let valid=render_normalize(f);render_cross(r,f,up);valid=valid && render_normalize(r);render_cross(u,r,f);
    if !valid {syscall(11,basis,72,0,0,0,0);return gui__fail("Camera direction and up must be independent");}
    let ok=render_orthographic_view(out,center,basis,half_w,half_h,half_d)!=0;
    syscall(11,basis,72,0,0,0,0);return ok;
}
