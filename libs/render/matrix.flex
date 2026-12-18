import "../math/fixed3.flex";
// Camera basis and orthographic transforms shared by native and Wasm.
fn render_root(n) {return fixed3_root(n);}
fn render_normalize(v) {return fixed3_normalize(v);}
fn render_cross(out,a,b) {return fixed3_cross(out,a,b);}
fn render_identity(out) {
    let i=0;while i<16 {render_float(out+i*4,i%5==0,1);i=i+1;}return out;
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
// Pass 72 bytes of caller-owned scratch for a reusable perspective camera.
fn render_camera_into(out,eye,target,up,width,height,focal,near,far,vectors) {
    if !vectors || !out || !eye || !target || !up || width<1 || width>16384 || height<1 || height>16384 || width>height*64 || height>width*64 || focal<1 || focal>10000000 || near<1 || far<=near || far>1000000000 {return gui__fail("Invalid renderer camera");}
    let forward=vectors;let right=vectors+24;let vertical=vectors+48;
    if !render_camera_basis(forward,right,vertical,eye,target,up) {return 0;}
    let sx=focal*height/width;let tx=0;let ty=0;let tz=0;let i=0;
    while i<3 {
        let r=load64(right+i*8);let u=load64(vertical+i*8);let f=load64(forward+i*8);let e=load64(eye+i*8);
        render_float(out+i*16,r*sx,1000000000000);render_float(out+i*16+4,u*focal,1000000000000);
        render_float(out+i*16+8,f*(far+near),1000000*(far-near));render_float(out+i*16+12,f,1000000);
        tx=tx+r*e;ty=ty+u*e;tz=tz+f*e;i=i+1;
    }
    render_float(out+48,-(tx/1000000)*sx,1000000000);render_float(out+52,-(ty/1000000)*focal,1000000000);
    render_float(out+56,-((tz/1000000)*(far+near)+2*far*near),1000*(far-near));render_float(out+60,-tz,1000000000);
    return 1;
}
fn render_tan_millionths(angle_urad) {
    let half=1570796;if angle_urad<0 {half= -1570796;}
    let mdeg=(angle_urad*180000+half)/3141593;
    let s=fixed3_sin(mdeg);let c=fixed3_cos(mdeg);
    if c<=1000 {return 0;}
    return s*1000000/c;
}
// Build a 72-byte camera basis (forward, right, up in millionths) from a unit quaternion (x,y,z,w in millionths).
fn render_quat_basis(basis,qx,qy,qz,qw) {
    if !basis {return gui__fail("Invalid quaternion basis pointer");}
    let largest=qx;if largest<0 {largest= -largest;}
    let ay=qy;if ay<0 {ay= -ay;}if ay>largest {largest=ay;}
    let az=qz;if az<0 {az= -az;}if az>largest {largest=az;}
    let aw=qw;if aw<0 {aw= -aw;}if aw>largest {largest=aw;}
    if !largest {return gui__fail("Zero quaternion");}
    let sc=(largest+999999)/1000000;
    qx=qx/sc;qy=qy/sc;qz=qz/sc;qw=qw/sc;
    let len=fixed3_root(qx*qx+qy*qy+qz*qz+qw*qw);
    if !len {return gui__fail("Zero quaternion");}
    qx=qx*1000000/len;qy=qy*1000000/len;qz=qz*1000000/len;qw=qw*1000000/len;
    let xx=qx*qx/1000000;let yy=qy*qy/1000000;let zz=qz*qz/1000000;
    let xy=qx*qy/1000000;let xz=qx*qz/1000000;let yz=qy*qz/1000000;
    let xw=qx*qw/1000000;let yw=qy*qw/1000000;let zw=qz*qw/1000000;
    let forward=basis;let right=basis+24;let up=basis+48;
    store64(forward,-2*(xz+yw));store64(forward+8,-2*(yz-xw));store64(forward+16,2*(xx+yy)-1000000);
    store64(up,2*(xy-zw));store64(up+8,1000000-2*(xx+zz));store64(up+16,2*(yz+xw));
    if !render_normalize(forward) {return 0;}
    render_cross(right,forward,up);
    if !render_normalize(right) {return 0;}
    render_cross(up,right,forward);
    return 1;
}
// Build an off-axis / asymmetric perspective view-projection matrix from explicit tangents (millionths).
fn render_frustum_into(out,eye,basis,tan_left,tan_right,tan_down,tan_up,near,far) {
    if !out || !eye || !basis || tan_right<=tan_left || tan_up<=tan_down ||
       near<1 || far<=near || far>1000000000 {return gui__fail("Invalid frustum camera");}
    let i=0;
    while i<3 {
        let e=load64(eye+i*8);
        if e< -1000000000 || e>1000000000 {return gui__fail("Camera eye exceeds local frame");}
        i=i+1;
    }
    let forward=basis;let right=basis+24;let vertical=basis+48;
    let w_span=tan_right-tan_left;let h_span=tan_up-tan_down;
    let sx=2000000*1000000/w_span;let sy=2000000*1000000/h_span;
    let ax=(tan_right+tan_left)*1000000/w_span;let ay=(tan_up+tan_down)*1000000/h_span;
    let tx=0;let ty=0;let tz=0;i=0;
    while i<3 {
        let r=load64(right+i*8);let u=load64(vertical+i*8);let f=load64(forward+i*8);let e=load64(eye+i*8);
        render_float(out+i*16,r*sx-f*ax,1000000000000);
        render_float(out+i*16+4,u*sy-f*ay,1000000000000);
        render_float(out+i*16+8,f*(far+near),1000000*(far-near));
        render_float(out+i*16+12,f,1000000);
        tx=tx+r*e;ty=ty+u*e;tz=tz+f*e;i=i+1;
    }
    render_float(out+48,-(tx/1000000)*sx+(tz/1000000)*ax,1000000000);
    render_float(out+52,-(ty/1000000)*sy+(tz/1000000)*ay,1000000000);
    render_float(out+56,-((tz/1000000)*(far+near)+2*far*near),1000*(far-near));
    render_float(out+60,-tz,1000000000);
    return 1;
}
fn render_stereo_eye(out,eye_out,head_eye,head_basis,eye_index,ipd_mm,focus_mm,width,height,focal,near,far) {
    if !out || !eye_out || !head_eye || !head_basis || width<1 || height<1 || focal<1 {return 0;}
    let half_ipd=ipd_mm/2;
    let dir= -1;if eye_index {dir=1;}
    let right=head_basis+24;
    let i=0;
    while i<3 {
        store64(eye_out+i*8,load64(head_eye+i*8)+dir*half_ipd*load64(right+i*8)/1000000);
        i=i+1;
    }
    let th=1000000*1000000/focal;
    let tw=th*width/height;
    let shift=0;
    if focus_mm>0 {shift=half_ipd*1000000/focus_mm;}
    let tl= -tw;let tr=tw;
    if eye_index {tl=tl-shift;tr=tr-shift;}
    else {tl=tl+shift;tr=tr+shift;}
    return render_frustum_into(out,eye_out,head_basis,tl,tr,-th,th,near,far);
}

// Build perspective view-projection from a canonical 72B [right, up, forward] basis.
fn render_camera_from_basis(out,eye,basis,width,height,focal,near,far) {
    if !out || !eye || !basis || width<1 || width>16384 || height<1 || height>16384 || width>height*64 || height>width*64 || focal<1 || focal>10000000 || near<1 || far<=near || far>1000000000 {
        return gui__fail("Invalid renderer camera");
    }
    let right=basis;let vertical=basis+24;let forward=basis+48;
    let sx=focal*height/width;let tx=0;let ty=0;let tz=0;let i=0;
    while i<3 {
        let e=load64(eye+i*8);
        if e< -1000000000 || e>1000000000 {return gui__fail("Camera vector exceeds local frame");}
        let r=load64(right+i*8);let u=load64(vertical+i*8);let f=load64(forward+i*8);
        render_float(out+i*16,r*sx,1000000000000);render_float(out+i*16+4,u*focal,1000000000000);
        render_float(out+i*16+8,f*(far+near),1000000*(far-near));render_float(out+i*16+12,f,1000000);
        tx=tx+r*e;ty=ty+u*e;tz=tz+f*e;i=i+1;
    }
    render_float(out+48,-(tx/1000000)*sx,1000000000);render_float(out+52,-(ty/1000000)*focal,1000000000);
    render_float(out+56,-((tz/1000000)*(far+near)+2*far*near),1000*(far-near));render_float(out+60,-tz,1000000000);
    return 1;
}
