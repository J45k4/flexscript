// Camera positions/targets are millimetres; up and focal length are millionths.
// Output is a column-major binary32 view/projection matrix for OpenGL.
fn render_root(n) {
    if n<=0 {return 0;}let bit=4611686018427387904;let r=0;
    while bit>n {bit=bit>>2;}
    while bit {if n>=r+bit {n=n-r-bit;r=(r>>1)+bit;}else {r=r>>1;}bit=bit>>2;}return r;
}
fn render_normalize(v) {
    let largest=0;let i=0;while i<3 {let x=load64(v+i*8);if x<0 {x=-x;}if x>largest {largest=x;}i=i+1;}
    if !largest {return 0;}let scale=(largest+999999)/1000000;
    i=0;let length=0;while i<3 {let x=load64(v+i*8)/scale;store64(v+i*8,x);length=length+x*x;i=i+1;}
    length=render_root(length);if !length {return 0;}
    i=0;while i<3 {store64(v+i*8,load64(v+i*8)*1000000/length);i=i+1;}return 1;
}
fn render_cross(out,a,b) {
    store64(out,(load64(a+8)*load64(b+16)-load64(a+16)*load64(b+8))/1000000);
    store64(out+8,(load64(a+16)*load64(b)-load64(a)*load64(b+16))/1000000);
    store64(out+16,(load64(a)*load64(b+8)-load64(a+8)*load64(b))/1000000);return 0;
}
fn render_identity(out) {
    let i=0;while i<16 {render_float(out+i*4,i%5==0,1);i=i+1;}return out;
}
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
fn render_camera_basis(forward,right,vertical,eye,target,up) {
    if !forward || !right || !vertical || !eye || !target || !up {return gui__fail("Invalid camera basis pointers");}
    let i=0;
    while i<3 {
        let e=load64(eye+i*8);let t=load64(target+i*8);let u=load64(up+i*8);
        if e< -1000000000 || e>1000000000 || t< -1000000000 || t>1000000000 || u< -1000000 || u>1000000 {return gui__fail("Camera vector exceeds local frame");}
        store64(forward+i*8,t-e);i=i+1;
    }
    let valid=render_normalize(forward);render_cross(right,forward,up);valid=valid && render_normalize(right);render_cross(vertical,right,forward);
    if !valid {return gui__fail("Camera direction and up must be independent");}
    return 1;
}
fn render_camera(out,eye,target,up,width,height,focal,near,far) {
    if !out || !eye || !target || !up || width<1 || width>16384 || height<1 || height>16384 || width>height*64 || height>width*64 || focal<1 || focal>10000000 || near<1 || far<=near || far>1000000000 {return gui__fail("Invalid renderer camera");}
    let vectors=alloc(72);let forward=vectors;let right=vectors+24;let vertical=vectors+48;
    if !render_camera_basis(forward,right,vertical,eye,target,up) {syscall(11,vectors,72,0,0,0,0);return 0;}
    let sx=focal*height/width;let tx=0;let ty=0;let tz=0;let i=0;
    while i<3 {
        let r=load64(right+i*8);let u=load64(vertical+i*8);let f=load64(forward+i*8);let e=load64(eye+i*8);
        render_float(out+i*16,r*sx,1000000000000);render_float(out+i*16+4,u*focal,1000000000000);
        render_float(out+i*16+8,f*(far+near),1000000*(far-near));render_float(out+i*16+12,f,1000000);
        tx=tx+r*e;ty=ty+u*e;tz=tz+f*e;i=i+1;
    }
    render_float(out+48,-(tx/1000000)*sx,1000000000);render_float(out+52,-(ty/1000000)*focal,1000000000);
    render_float(out+56,-((tz/1000000)*(far+near)+2*far*near),1000*(far-near));render_float(out+60,-tz,1000000000);
    syscall(11,vectors,72,0,0,0,0);return 1;
}

// World-to-clip transform with explicit right, up and forward vectors stored
// consecutively in basis as three int64 vectors in millionths. Center and
// half-extents are in millimetres. Forward points toward increasing clip Z.
fn render_orthographic_view(out, center, basis, half_width, half_height, half_depth) {
    if !out || !center || !basis || half_width <= 0 || half_height <= 0 || half_depth <= 0 ||
       half_width > 1000000000 || half_height > 1000000000 || half_depth > 1000000000 {
        return 0;
    }
    render_identity(out);
    let axis = 0;
    while axis < 3 {
        let extent = half_width;
        if axis == 1 { extent = half_height; }
        if axis == 2 { extent = half_depth; }
        let vector = basis + axis * 24;
        let dot = 0;
        let i = 0;
        while i < 3 {
            let coefficient = load64(vector + i * 8);
            render_float(out + i * 16 + axis * 4, coefficient, extent * 1000);
            dot = dot + coefficient * load64(center + i * 8);
            i = i + 1;
        }
        render_float(out + 48 + axis * 4, -(dot / 1000000), extent);
        axis = axis + 1;
    }
    return out;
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
