import "../math/fixed3.flex";
import "numeric.flex";
import "matrix.flex";
// Unified device-free 3D view, perspective/orthographic camera, orbit/pan/roll
// controller, screen-space projection, frustum culling, and view-cube math.
// Coordinates use millimetres for camera eye/target and nanometres for world hits.
// Basis vectors use millionths; angles use millidegrees. Zero syscalls/FFI/f64.

global RENDER_UP_Z=0;
global RENDER_UP_Y=1;
global RENDER_PROJ_PERSPECTIVE=0;
global RENDER_PROJ_ORTHO_FOCAL=1;
global RENDER_PROJ_ORTHO_BOX=2;
global RENDER_DRAG_NONE=0;
global RENDER_DRAG_ORBIT=1;
global RENDER_DRAG_PAN=2;

fn render__abs(n) {if n<0 {return -n;}return n;}
fn render__limit(v,low,high) {if v<low {return low;}if v>high {return high;}return v;}
fn render__view_zero(p,bytes) {let i=0;while i<bytes {store8(p+i,0);i=i+1;}return p;}
fn render__view_copy(dst,src,bytes) {let i=0;while i<bytes {store8(dst+i,load8(src+i));i=i+1;}return dst;}
fn render__sin(angle) {return fixed3_sin(angle);}
fn render__cos(angle) {return fixed3_cos(angle);}

fn render__dot_1e9(a,b) {
    return (load64(a)*load64(b)+load64(a+8)*load64(b+8)+load64(a+16)*load64(b+16))/1000000000;
}
fn render__cross_raw(out,a,b) {
    store64(out,load64(a+8)*load64(b+16)-load64(a+16)*load64(b+8));
    store64(out+8,load64(a+16)*load64(b)-load64(a)*load64(b+16));
    store64(out+16,load64(a)*load64(b+8)-load64(a+8)*load64(b));
    return 0;
}

// Canonical 72-byte basis layout: right (+0), up (+24), forward (+48), each 3xi64 in 1e-6.
fn render_basis_orthonormalize(basis) {
    if !basis {return 0;}
    let right=basis;let up=basis+24;let forward=basis+48;
    if !render_normalize(forward) {return 0;}
    render_cross(right,forward,up);if !render_normalize(right) {return 0;}
    render_cross(up,right,forward);if !render_normalize(up) {return 0;}
    return 1;
}

fn render_basis_roll(dst,src,angle_mdeg) {
    if !dst || !src {return 0;}
    let c=render__cos(angle_mdeg);let s=render__sin(angle_mdeg);let k=0;
    while k<24 {
        let r=load64(src+k);let u=load64(src+24+k);let f=load64(src+48+k);
        store64(dst+k,(c*r-s*u)/1000000);
        store64(dst+24+k,(c*u+s*r)/1000000);
        store64(dst+48+k,f);
        k=k+8;
    }
    return render_basis_orthonormalize(dst);
}

fn render_basis_angles_up(basis,yaw_mdeg,pitch_mdeg,roll_mdeg,up_axis) {
    if !basis {return 0;}
    let right=basis;let up=basis+24;let forward=basis+48;
    let cp=render__cos(pitch_mdeg);let sp=render__sin(pitch_mdeg);
    let cy=render__cos(yaw_mdeg);let sy=render__sin(yaw_mdeg);
    if up_axis==RENDER_UP_Y {
        store64(forward,-cp*sy/1000000);store64(forward+8,-sp);store64(forward+16,-cp*cy/1000000);
        render_normalize(forward);
        store64(up,0);store64(up+8,1000000);store64(up+16,0);
        if !load64(forward) && !load64(forward+16) {
            store64(up+8,0);store64(up+16,-1000000);
            if load64(forward+8)>0 {store64(up+16,1000000);}
        }
    }else {
        store64(forward,-cp*cy/1000000);store64(forward+8,cp*sy/1000000);store64(forward+16,-sp);
        render_normalize(forward);
        store64(up,0);store64(up+8,0);store64(up+16,1000000);
        if !load64(forward) && !load64(forward+8) {
            store64(up+8,1000000);store64(up+16,0);
            if load64(forward+16)>0 {store64(up+8,-1000000);}
        }
    }
    render_cross(right,forward,up);render_normalize(right);
    render_cross(up,right,forward);render_normalize(up);
    if roll_mdeg {return render_basis_roll(basis,basis,roll_mdeg);}
    return 1;
}

fn render_basis_angles(basis,yaw_mdeg,pitch_mdeg,roll_mdeg) {
    return render_basis_angles_up(basis,yaw_mdeg,pitch_mdeg,roll_mdeg,RENDER_UP_Z);
}

fn render_basis_align_normal_up(basis,normal,up_axis) {
    if !basis || !normal {return 0;}
    let right=basis;let up=basis+24;let forward=basis+48;
    store64(forward,-load64(normal)/1000);
    store64(forward+8,-load64(normal+8)/1000);
    store64(forward+16,-load64(normal+16)/1000);
    if !render_normalize(forward) {return 0;}
    if up_axis==RENDER_UP_Y {
        store64(up,0);store64(up+8,1000000);store64(up+16,0);
        if render__abs(load64(forward+8))>990000 {
            store64(up+8,0);store64(up+16,-1000000);
            if load64(forward+8)>0 {store64(up+16,1000000);}
        }
    }else {
        store64(up,0);store64(up+8,0);store64(up+16,1000000);
        if render__abs(load64(forward+16))>990000 {
            store64(up+8,1000000);store64(up+16,0);
            if load64(forward+16)>0 {store64(up+8,-1000000);}
        }
    }
    render_cross(right,forward,up);render_normalize(right);
    render_cross(up,right,forward);render_normalize(up);
    return 1;
}

fn render_basis_align_normal(basis,normal) {
    return render_basis_align_normal_up(basis,normal,RENDER_UP_Z);
}

fn render_basis_rotate(basis,yaw_delta_mdeg,pitch_delta_mdeg) {
    if !basis {return 0;}
    if !yaw_delta_mdeg && !pitch_delta_mdeg {return 1;}
    let right=basis;let up=basis+24;let forward=basis+48;
    if yaw_delta_mdeg {
        let c=render__cos(yaw_delta_mdeg);let s=render__sin(yaw_delta_mdeg);let k=0;
        while k<24 {
            let f=load64(forward+k);let r=load64(right+k);
            store64(forward+k,(c*f+s*r)/1000000);
            store64(right+k,(c*r-s*f)/1000000);
            k=k+8;
        }
    }
    if pitch_delta_mdeg {
        let c=render__cos(pitch_delta_mdeg);let s=render__sin(pitch_delta_mdeg);let k=0;
        while k<24 {
            let f=load64(forward+k);let u=load64(up+k);
            store64(forward+k,(c*f-s*u)/1000000);
            store64(up+k,(c*u+s*f)/1000000);
            k=k+8;
        }
    }
    return render_basis_orthonormalize(basis);
}

fn render_basis_standard_view_up(basis,face,up_axis) {
    let yaw=45000;let pitch=35264;
    if up_axis==RENDER_UP_Y {
        if face==0 {yaw=0;pitch=0;}
        else if face==1 {yaw=90000;pitch=0;}
        else if face==2 {yaw=0;pitch=90000;}
        else if face==3 {yaw=180000;pitch=0;}
        else if face==4 {yaw=-90000;pitch=0;}
        else if face==5 {yaw=0;pitch=-90000;}
    }else {
        if face==0 {yaw=90000;pitch=0;}
        else if face==1 {yaw=0;pitch=0;}
        else if face==2 {yaw=90000;pitch=90000;}
        else if face==3 {yaw=-90000;pitch=0;}
        else if face==4 {yaw=180000;pitch=0;}
        else if face==5 {yaw=90000;pitch=-90000;}
    }
    return render_basis_angles_up(basis,yaw,pitch,0,up_axis);
}

fn render_basis_standard_view(basis,face) {
    return render_basis_standard_view_up(basis,face,RENDER_UP_Z);
}

fn render_orbit_eye(out_eye,target,basis,distance_mm) {
    if !out_eye || !target || !basis {return 0;}
    let forward=basis+48;let k=0;
    while k<24 {
        store64(out_eye+k,load64(target+k)-distance_mm*load64(forward+k)/1000000);
        k=k+8;
    }
    return 1;
}

fn render_ray_point(out_nm,orig_nm,dir,depth_um) {
    if !out_nm || !orig_nm || !dir {return 0;}
    let k=0;while k<24 {
        store64(out_nm+k,load64(orig_nm+k)+load64(dir+k)*depth_um/1000);
        k=k+8;
    }
    return 1;
}

// Invert render_camera() into a world ray (origin in nm, direction unnormalized) using caller scratch (192B).
fn render_unproject_ray_into(out_orig_nm,out_dir,eye_mm,target_mm,up_m,pan_nm,w,h,focal,distance_mm,ortho,x,y,scratch_192) {
    if !scratch_192 || !out_orig_nm || !out_dir || !eye_mm || !target_mm || !up_m || w<1 || h<1 || focal<1000 {
        return gui__fail("Invalid camera");
    }
    let forward=scratch_192;let right=scratch_192+24;let up=scratch_192+48;
    let u=scratch_192+72;let v=scratch_192+96;let f=scratch_192+120;let scaled=scratch_192+144;
    let k=0;
    while k<24 {
        store64(forward+k,load64(target_mm+k)-load64(eye_mm+k));
        store64(scaled+k,load64(eye_mm+k)*1000);
        k=k+8;
    }
    let ok=render_normalize(forward);
    if ok {render_cross(right,forward,up_m);ok=render_normalize(right);}
    if !ok {return gui__fail("Invalid camera");}
    render_cross(up,right,forward);
    render__cross_raw(u,up,forward);
    render__cross_raw(v,forward,right);
    render__cross_raw(f,right,up);
    let determinant=render__dot_1e9(right,u);
    let det_k=determinant/1000;
    if !det_k {return gui__fail("Invalid camera");}
    let ox=render__dot_1e9(scaled,right);
    let oy=render__dot_1e9(scaled,up);
    let oz=render__dot_1e9(scaled,forward);
    let sx=(2*x+1-w)*1000000000000/(focal*h);
    let sy=(h-2*y-1)*1000000000000/(focal*h);
    k=0;
    while k<24 {
        let pshift=0;if pan_nm {pshift=load64(pan_nm+k);}
        let orig_v=pshift+(ox*load64(u+k)+oy*load64(v+k)+oz*load64(f+k))/det_k;
        let dir_v=(load64(u+k)/1000000*sx+load64(v+k)/1000000*sy+load64(f+k))/det_k;
        if ortho {
            let axial=load64(f+k)/det_k;
            orig_v=orig_v+(dir_v-axial)*distance_mm;
            dir_v=axial;
        }
        store64(out_orig_nm+k,orig_v);
        store64(out_dir+k,dir_v);
        k=k+8;
    }
    return 1;
}

// Unified 512-byte 3D view struct: matrix (+0, 64B), eye (+64, 24B mm), target (+88, 24B mm),
// pan (+112, 24B nm), basis (+136, 72B [right, up, forward] 1e-6), width (+208), height (+216),
// focal (+224), near (+232), far (+240), proj (+248), distance (+256), half_w/h/d (+264/+272/+280),
// up_axis (+288), scratch (+296, 192B).
fn render_view_bytes() {return 512;}
fn render_view_init(v) {
    if !v {return 0;}
    render__view_zero(v,512);
    store64(v+224,1900000);
    store64(v+232,1);
    store64(v+240,100000);
    store64(v+288,RENDER_UP_Y);
    return v;
}
fn render_view() {return render_view_init(alloc(512));}

fn render_view_matrix(v) {return v;}
fn render_view_eye(v) {return v+64;}
fn render_view_target(v) {return v+88;}
fn render_view_pan(v) {return v+112;}
fn render_view_basis(v) {return v+136;}
fn render_view_right(v) {return v+136;}
fn render_view_up(v) {return v+160;}
fn render_view_forward(v) {return v+184;}
fn render_view_width(v) {return load64(v+208);}
fn render_view_height(v) {return load64(v+216);}
fn render_view_focal(v) {return load64(v+224);}
fn render_view_proj(v) {return load64(v+248);}
fn render_view_distance(v) {return load64(v+256);}
fn render_view_up_axis(v) {return load64(v+288);}

fn render_view_set_pan(v,px_nm,py_nm,pz_nm) {
    if !v {return 0;}
    store64(v+112,px_nm);store64(v+120,py_nm);store64(v+128,pz_nm);
    return 1;
}

fn render_view_look_at(v,eye,target,up,w,h,focal,near,far) {
    if !v || !eye || !target || !up {return 0;}
    if !render_camera_into(v,eye,target,up,w,h,focal,near,far,v+296) {return 0;}
    if eye!=v+64 {render__view_copy(v+64,eye,24);}
    if target!=v+88 {render__view_copy(v+88,target,24);}
    render__view_zero(v+112,24);
    render__view_copy(v+136,v+320,24);
    render__view_copy(v+160,v+344,24);
    render__view_copy(v+184,v+296,24);
    store64(v+208,w);store64(v+216,h);
    store64(v+224,focal);store64(v+232,near);store64(v+240,far);
    store64(v+248,RENDER_PROJ_PERSPECTIVE);
    store64(v+264,0);store64(v+272,0);store64(v+280,0);
    let dx=load64(v+88)-load64(v+64);
    let dy=load64(v+96)-load64(v+72);
    let dz=load64(v+104)-load64(v+80);
    let sc=1;
    while render__abs(dx)>1000000000 || render__abs(dy)>1000000000 || render__abs(dz)>1000000000 {
        dx=dx/2;dy=dy/2;dz=dz/2;sc=sc*2;
    }
    store64(v+256,render_root(dx*dx+dy*dy+dz*dz)*sc);
    return 1;
}

fn render_view_look_at_xyz(v,ex,ey,ez,tx,ty,tz,ux,uy,uz,w,h,focal,near,far) {
    if !v {return 0;}
    store64(v+64,ex);store64(v+72,ey);store64(v+80,ez);
    store64(v+88,tx);store64(v+96,ty);store64(v+104,tz);
    let up=v+440;
    store64(up,ux);store64(up+8,uy);store64(up+16,uz);
    return render_view_look_at(v,v+64,v+88,up,w,h,focal,near,far);
}

fn render_view_ortho(v,cx,cy,cz,dx,dy,dz,half_w,half_h,half_d,w,h,up_axis) {
    if !v || w<1 || h<1 || half_w<1 || half_h<1 || half_d<1 {return 0;}
    store64(v+64,cx);store64(v+72,cy);store64(v+80,cz);
    store64(v+88,cx);store64(v+96,cy);store64(v+104,cz);
    render__view_zero(v+112,24);
    let right=v+136;let up=v+160;let forward=v+184;
    store64(forward,dx);store64(forward+8,dy);store64(forward+16,dz);
    if !render_normalize(forward) {return 0;}
    if up_axis==RENDER_UP_Y {
        store64(up,0);store64(up+8,1000000);store64(up+16,0);
        if render__abs(load64(forward+8))>990000 {
            store64(up+8,0);store64(up+16,-1000000);
            if load64(forward+8)>0 {store64(up+16,1000000);}
        }
    }else {
        store64(up,0);store64(up+8,0);store64(up+16,1000000);
        if render__abs(load64(forward+16))>990000 {
            store64(up+8,1000000);store64(up+16,0);
            if load64(forward+16)>0 {store64(up+8,-1000000);}
        }
    }
    render_cross(right,forward,up);
    if !render_normalize(right) {return 0;}
    render_cross(up,right,forward);
    if !render_normalize(up) {return 0;}
    if !render_orthographic_view(v,v+88,right,half_w,half_h,half_d) {return 0;}
    store64(v+208,w);store64(v+216,h);
    store64(v+248,RENDER_PROJ_ORTHO_BOX);
    store64(v+256,half_d);
    store64(v+264,half_w);store64(v+272,half_h);store64(v+280,half_d);
    store64(v+288,up_axis);
    return 1;
}

fn render_view_from_orbit(v,eye,target,basis,pan,w,h,focal,near,far,distance,ortho) {
    if !v || !eye || !target || !basis {return 0;}
    if eye!=v+64 {render__view_copy(v+64,eye,24);}
    if target!=v+88 {render__view_copy(v+88,target,24);}
    if pan {
        if pan!=v+112 {render__view_copy(v+112,pan,24);}
    }else {
        render__view_zero(v+112,24);
    }
    if !render_camera_into(v,v+64,v+88,basis+24,w,h,focal,near,far,v+296) {return 0;}
    render__view_copy(v+136,v+320,24);
    render__view_copy(v+160,v+344,24);
    render__view_copy(v+184,v+296,24);
    store64(v+208,w);store64(v+216,h);
    store64(v+224,focal);store64(v+232,near);store64(v+240,far);
    let mode=RENDER_PROJ_PERSPECTIVE;if ortho {mode=RENDER_PROJ_ORTHO_FOCAL;}
    store64(v+248,mode);
    store64(v+256,distance);
    store64(v+264,0);store64(v+272,0);store64(v+280,0);
    return 1;
}

fn render__view_project_um(v,rx_um,ry_um,rz_um,out_xyd) {
    if !v || !out_xyd {return 0;}
    let w=load64(v+208);let h=load64(v+216);
    if w<1 || h<1 {return 0;}
    let right=v+136;let up=v+160;let fwd=v+184;
    let vx=(load64(right)*rx_um+load64(right+8)*ry_um+load64(right+16)*rz_um)/1000000;
    let vy=(load64(up)*rx_um+load64(up+8)*ry_um+load64(up+16)*rz_um)/1000000;
    let vz=(load64(fwd)*rx_um+load64(fwd+8)*ry_um+load64(fwd+16)*rz_um)/1000000;
    let proj=load64(v+248);
    if proj==RENDER_PROJ_ORTHO_BOX {
        let hd_um=load64(v+280)*1000;
        if vz< -hd_um || vz>hd_um {return 0;}
        let hw_um=load64(v+264)*1000;let hh_um=load64(v+272)*1000;
        while render__abs(vx)>1000000000 || render__abs(vy)>1000000000 || hw_um>1000000000 || hh_um>1000000000 {
            vx=vx/10;vy=vy/10;hw_um=hw_um/10;hh_um=hh_um/10;
        }
        if hw_um<=0 || hh_um<=0 {return 0;}
        store64(out_xyd,w/2+(vx*w)/(2*hw_um));
        store64(out_xyd+8,h/2-(vy*h)/(2*hh_um));
        store64(out_xyd+16,vz);
        return 1;
    }
    let den=vz;
    if proj==RENDER_PROJ_ORTHO_FOCAL {den=load64(v+256)*1000;}
    let near=load64(v+232);
    let min_z=100;
    if proj==RENDER_PROJ_PERSPECTIVE && near>1 {min_z=near*1000;}
    if den<=min_z {return 0;}
    while render__abs(vx)>100000000 || render__abs(vy)>100000000 || den>100000000 {
        vx=vx/10;vy=vy/10;den=den/10;
    }
    if den<=0 {return 0;}
    let f_k=load64(v+224)/1000;if f_k<1 {f_k=1;}
    store64(out_xyd,w/2+(vx*f_k*h)/(den*2000));
    store64(out_xyd+8,h/2-(vy*f_k*h)/(den*2000));
    store64(out_xyd+16,vz);
    return 1;
}

fn render_view_project_nm(v,px_nm,py_nm,pz_nm,out_xyd) {
    if !v || !out_xyd {return 0;}
    let rx_um=px_nm/1000-load64(v+112)/1000-load64(v+64)*1000;
    let ry_um=py_nm/1000-load64(v+120)/1000-load64(v+72)*1000;
    let rz_um=pz_nm/1000-load64(v+128)/1000-load64(v+80)*1000;
    return render__view_project_um(v,rx_um,ry_um,rz_um,out_xyd);
}

fn render_view_project_mm(v,px_mm,py_mm,pz_mm,out_xyd) {
    if !v || !out_xyd {return 0;}
    let rx_um=(px_mm-load64(v+64))*1000-load64(v+112)/1000;
    let ry_um=(py_mm-load64(v+72))*1000-load64(v+120)/1000;
    let rz_um=(pz_mm-load64(v+80))*1000-load64(v+128)/1000;
    return render__view_project_um(v,rx_um,ry_um,rz_um,out_xyd);
}

fn render_view_unproject_ray(v,x,y,out_orig_nm,out_dir) {
    if !v || !out_orig_nm || !out_dir {return 0;}
    let w=load64(v+208);let h=load64(v+216);
    if w<1 || h<1 {return 0;}
    if load64(v+248)==RENDER_PROJ_ORTHO_BOX {
        let hw=load64(v+264);let hh=load64(v+272);
        let nx_um=(2*x+1-w)*hw*1000/w;
        let ny_um=(h-2*y-1)*hh*1000/h;
        let k=0;
        while k<24 {
            let orig_v=load64(v+88+k)*1000000+load64(v+112+k)
                +load64(v+136+k)*nx_um/1000+load64(v+160+k)*ny_um/1000;
            store64(out_orig_nm+k,orig_v);
            store64(out_dir+k,load64(v+184+k));
            k=k+8;
        }
        return 1;
    }
    return render_unproject_ray_into(out_orig_nm,out_dir,v+64,v+88,v+160,v+112,
        w,h,load64(v+224),load64(v+256),load64(v+248)==RENDER_PROJ_ORTHO_FOCAL,x,y,v+296);
}

fn render_view_in_frustum(v,x_mm,y_mm,z_mm,radius_mm) {
    if !v || radius_mm<0 {return 0;}
    let w=load64(v+208);let h=load64(v+216);
    if w<1 || h<1 {return 0;}
    let rx=x_mm-load64(v+64)-load64(v+112)/1000000;
    let ry=y_mm-load64(v+72)-load64(v+120)/1000000;
    let rz=z_mm-load64(v+80)-load64(v+128)/1000000;
    let right=v+136;let up=v+160;let fwd=v+184;
    let vx=(load64(right)*rx+load64(right+8)*ry+load64(right+16)*rz)/1000000;
    let vy=(load64(up)*rx+load64(up+8)*ry+load64(up+16)*rz)/1000000;
    let vz=(load64(fwd)*rx+load64(fwd+8)*ry+load64(fwd+16)*rz)/1000000;
    let proj=load64(v+248);
    if proj==RENDER_PROJ_ORTHO_BOX {
        return render__abs(vx)<=load64(v+264)+radius_mm
            && render__abs(vy)<=load64(v+272)+radius_mm
            && render__abs(vz)<=load64(v+280)+radius_mm;
    }
    let near=load64(v+232);let far=load64(v+240);
    if vz+radius_mm<near || vz-radius_mm>far {return 0;}
    let focal=load64(v+224);if focal<1 {return 0;}
    if proj==RENDER_PROJ_ORTHO_FOCAL {
        let half_y=load64(v+256)*1000000/focal;
        let half_x=half_y*w/h;
        return render__abs(vy)<=half_y+radius_mm && render__abs(vx)<=half_x+radius_mm;
    }
    let sy=1000000000/focal;
    let sx_f=focal*h/w;if sx_f<1 {sx_f=1;}
    let sx=1000000000/sx_f;
    let pad_y=radius_mm+radius_mm*sy/1000;
    let pad_x=radius_mm+radius_mm*sx/1000;
    let lim_y=0;
    if sy>1000000 {lim_y=(vz/1000)*sy+pad_y;}
    else {lim_y=vz*sy/1000+pad_y;}
    let lim_x=0;
    if sx>1000000 {lim_x=(vz/1000)*sx+pad_x;}
    else {lim_x=vz*sx/1000+pad_x;}
    return render__abs(vy)<=lim_y && render__abs(vx)<=lim_x;
}

// Orbit/pan/roll/zoom camera controller (448 bytes; persistent state prefix = 192 bytes).
// State prefix: basis (+0, 72B), center (+72, 24B mm), pan (+96, 24B nm),
// radius (+120), zoom (+128), ortho (+136), up_axis (+144), focal (+152),
// pan_limit_nm (+160), zoom_min (+168), zoom_max (+176), reserved (+184).
// Transient: start_basis (+192, 72B), anchor_point (+264, 24B nm), anchor_depth (+288),
// rim (+296), drag_mode (+304), start_x (+312), start_y (+320), prev_x (+328), prev_y (+336),
// moved (+344), eye_scratch (+352, 24B), ray_scratch (+376, 48B), pt_scratch (+424, 24B).
fn render_orbit_bytes() {return 448;}
fn render_orbit_state_bytes() {return 192;}

fn render_orbit_init(o,up_axis) {
    if !o {return 0;}
    render__view_zero(o,448);
    store64(o+120,50);
    store64(o+128,280);
    store64(o+144,up_axis);
    store64(o+152,1900000);
    store64(o+160,5000000000);
    store64(o+168,12);
    store64(o+176,20000);
    store64(o+296,-1);
    render_basis_angles_up(o,42000,26000,0,up_axis);
    return o;
}

fn render_orbit(up_axis) {return render_orbit_init(alloc(448),up_axis);}

fn render_orbit_save(o,dst_192) {
    if !o || !dst_192 {return 0;}
    render__view_copy(dst_192,o,192);
    return 1;
}

fn render_orbit_load(o,src_192) {
    if !o || !src_192 {return 0;}
    render__view_copy(o,src_192,192);
    if load64(o+120)<1 {store64(o+120,1);}
    store64(o+304,0);store64(o+288,0);store64(o+296,-1);store64(o+344,0);
    return 1;
}

fn render_orbit_copy(dst_o,src_o) {return render_orbit_load(dst_o,src_o);}

fn render_orbit_basis(o) {return o;}
fn render_orbit_center(o) {return o+72;}
fn render_orbit_pan(o) {return o+96;}
fn render_orbit_radius(o) {return load64(o+120);}
fn render_orbit_set_radius(o,r) {if !o {return 0;}if r<1 {r=1;}store64(o+120,r);return 1;}
fn render_orbit_zoom(o) {return load64(o+128);}
fn render_orbit_set_zoom(o,z) {
    if !o {return 0;}
    store64(o+128,render__limit(z,load64(o+168),load64(o+176)));
    return 1;
}
fn render_orbit_ortho(o) {return load64(o+136);}
fn render_orbit_set_ortho(o,flag) {if !o {return 0;}store64(o+136,flag!=0);return 1;}
fn render_orbit_up_axis(o) {return load64(o+144);}
fn render_orbit_set_up_axis(o,axis) {if !o {return 0;}store64(o+144,axis);return 1;}
fn render_orbit_focal(o) {return load64(o+152);}
fn render_orbit_set_focal(o,focal) {if !o || focal<1000 {return 0;}store64(o+152,focal);return 1;}
fn render_orbit_set_limits(o,pan_limit_nm,zoom_min,zoom_max) {
    if !o || pan_limit_nm<0 || zoom_min<1 || zoom_max<zoom_min {return 0;}
    store64(o+160,pan_limit_nm);store64(o+168,zoom_min);store64(o+176,zoom_max);
    store64(o+128,render__limit(load64(o+128),zoom_min,zoom_max));
    return 1;
}
fn render_orbit_distance(o) {return load64(o+120)*load64(o+128)/100+2;}
fn render_orbit_active(o) {return load64(o+304)!=0;}
fn render_orbit_moved(o) {return load64(o+344)!=0;}

fn render_orbit_set_angles(o,yaw_mdeg,pitch_mdeg,roll_mdeg) {
    if !o {return 0;}
    return render_basis_angles_up(o,yaw_mdeg,pitch_mdeg,roll_mdeg,load64(o+144));
}
fn render_orbit_align_normal(o,normal) {
    if !o {return 0;}
    return render_basis_align_normal_up(o,normal,load64(o+144));
}
fn render_orbit_rotate(o,yaw_delta_mdeg,pitch_delta_mdeg) {
    if !o {return 0;}
    return render_basis_rotate(o,yaw_delta_mdeg,pitch_delta_mdeg);
}
fn render_orbit_roll(o,angle_mdeg) {
    if !o {return 0;}
    return render_basis_roll(o,o,angle_mdeg);
}
fn render_orbit_standard_view(o,face) {
    if !o {return 0;}
    return render_basis_standard_view_up(o,face,load64(o+144));
}

fn render_orbit_frame_bounds(o,low_nm,high_nm) {
    if !o || !low_nm || !high_nm {return 0;}
    let size=0;let k=0;
    while k<24 {
        let a=load64(low_nm+k);let b=load64(high_nm+k);
        store64(o+72+k,(a+b)/2000000);
        if b-a>size {size=b-a;}
        k=k+8;
    }
    let rad=(size+999999)/1000000;
    if !rad {rad=50;}
    store64(o+120,rad);
    return 1;
}

fn render_orbit_fit(o) {
    if !o {return 0;}
    render__view_zero(o+96,24);
    store64(o+128,280);
    return 1;
}

fn render_orbit_shift_pan(o,axis_byte,shift_nm) {
    if !o || (axis_byte!=0 && axis_byte!=8 && axis_byte!=16) {return 0;}
    let p=o+96+axis_byte;
    let lim=load64(o+160);
    store64(p,render__limit(load64(p)+shift_nm,-lim,lim));
    return 1;
}

// Orthographic distance sets the on-screen scale. Keep the eye halfway
// through the scene depth allowance shared with the studio and sketch shaders
// so the near plane and the pick ray stay in front even at maximum zoom.
fn render__orbit_eye_distance(o) {
    if render_orbit_ortho(o) {return (render_orbit_radius(o)*3+10)/2;}
    return render_orbit_distance(o);
}

// Orbiting around an off-centre hit can put part of the pan along the new
// sight line. In a parallel projection that component only shifts clipping.
// Remove it from the view copy, leaving the saved orbit pivot intact.
fn render__ortho_screen_pan(view) {
    let pan=render_view_pan(view);let f=render_view_forward(view);
    let dot=0;let norm=0;let k=0;
    while k<24 {
        let a=load64(f+k);
        dot=dot+load64(pan+k)*a;
        norm=norm+a*a;
        k=k+8;
    }
    let axial=dot/(norm/1000000);
    k=0;while k<24 {
        store64(pan+k,load64(pan+k)-axial*load64(f+k)/1000000);
        k=k+8;
    }
    return 1;
}

fn render_orbit_sync_view(o,view,w,h) {
    if !o || !view || w<1 || h<1 {return 0;}
    let dist=render_orbit_distance(o);
    if !render_orbit_eye(o+352,o+72,o,render__orbit_eye_distance(o)) {return 0;}
    let far=dist+load64(o+120)*3+10;
    if far>1000000000 {far=1000000000;}
    if !render_view_from_orbit(view,o+352,o+72,o,o+96,w,h,load64(o+152),1,far,dist,load64(o+136)) {return 0;}
    if render_orbit_ortho(o) {render__ortho_screen_pan(view);}
    store64(view+288,load64(o+144));
    return 1;
}

fn render_orbit_begin(o,view,mode,x,y,hit_nm_or_0,w,h) {
    if !o {return 0;}
    render__view_copy(o+192,o,72);
    store64(o+304,mode);
    store64(o+312,x);store64(o+320,y);
    store64(o+328,x);store64(o+336,y);
    store64(o+344,0);
    store64(o+296,-1);
    store64(o+288,0);
    if view && w>0 && h>0 && render_orbit_sync_view(o,view,w,h)
        && render_view_unproject_ray(view,x,y,o+376,o+400) {
        if hit_nm_or_0 {
            render__view_copy(o+264,hit_nm_or_0,24);
            let dir=o+400;let axis=0;let k=8;
            while k<24 {if render__abs(load64(dir+k))>render__abs(load64(dir+axis)) {axis=k;}k=k+8;}
            if load64(dir+axis) {
                store64(o+288,(load64(o+264+axis)-load64(o+376+axis))*1000/load64(dir+axis));
            }
        }else if mode==RENDER_DRAG_PAN {
            let depth=render__orbit_eye_distance(o)*1000;
            store64(o+288,depth);
            render_ray_point(o+264,o+376,o+400,depth);
        }
    }
    return 1;
}

fn render_orbit_move(o,view,x,y,w,h) {
    if !o || !load64(o+304) || w<1 || h<1 {return 0;}
    let sx=load64(o+312);let sy=load64(o+320);
    if !load64(o+344) && render__abs(x-sx)+render__abs(y-sy)<4 {return 0;}
    store64(o+344,1);
    let dx=x-load64(o+328);let dy=y-load64(o+336);
    store64(o+328,x);store64(o+336,y);
    let pin_x=x;let pin_y=y;
    if load64(o+304)==RENDER_DRAG_ORBIT {
        let rx=sx-w/2;let ry=sy-h/2;
        if load64(o+296)<0 {
            let tangential=render__abs(rx*dy-ry*dx);
            let radial=render__abs(rx*dx+ry*dy);
            store64(o+296,(render__abs(rx)*100>=44*w || render__abs(ry)*100>=44*h) && 3*tangential>4*radial);
        }
        if load64(o+296) {
            let ex=x-w/2;let ey=y-h/2;
            let delta=fixed3_atan2_mdeg(rx*ey-ry*ex,rx*ex+ry*ey);
            render_basis_roll(o,o+192,delta);
        }else {
            let span=h;if w<span {span=w;}
            render_basis_rotate(o,dx*300000/span,dy*240000/span);
        }
        pin_x=sx;pin_y=sy;
    }
    let depth=load64(o+288);
    if depth && view && render_orbit_sync_view(o,view,w,h)
        && render_view_unproject_ray(view,pin_x,pin_y,o+376,o+400) {
        render_ray_point(o+424,o+376,o+400,depth);
        let k=0;
        while k<24 {
            let shift=load64(o+264+k)-load64(o+424+k);
            render_orbit_shift_pan(o,k,shift+load64(render_view_pan(view)+k)-load64(o+96+k));
            k=k+8;
        }
    }
    if view {render_orbit_sync_view(o,view,w,h);}
    return 1;
}

fn render_orbit_end(o) {
    if !o {return 0;}
    let moved=load64(o+344)!=0;
    store64(o+304,0);
    store64(o+288,0);
    store64(o+296,-1);
    return moved;
}

fn render_orbit_zoom_wheel(o,view,dy,cursor_x,cursor_y,w,h,anchor_to_cursor) {
    if !o || !dy {return 0;}
    let old_zoom=load64(o+128);
    let step=render__limit(old_zoom/8,2,1500);
    let new_zoom=render__limit(old_zoom-dy*step,load64(o+168),load64(o+176));
    if new_zoom==old_zoom {return 0;}
    if anchor_to_cursor && view && w>0 && h>0 && render_orbit_sync_view(o,view,w,h)
        && render_view_unproject_ray(view,cursor_x,cursor_y,o+376,o+400) {
        let rad=load64(o+120);
        let d0=rad*old_zoom/100+2;
        let d1=rad*new_zoom/100+2;
        if d0>0 && d1!=d0 {
            render_ray_point(o+424,o+376,o+400,render__orbit_eye_distance(o)*1000);
            let k=0;
            while k<24 {
                let focal=load64(o+72+k)*1000000+load64(render_view_pan(view)+k);
                let off=load64(o+424+k)-focal;
                render_orbit_shift_pan(o,k,off*(d0-d1)/d0);
                k=k+8;
            }
        }
    }
    store64(o+128,new_zoom);
    if view && w>0 && h>0 {render_orbit_sync_view(o,view,w,h);}
    return 1;
}

fn render__axis_comp(vector,axis) {
    if axis<0 {return -load64(vector+(-axis-1)*8);}
    return load64(vector+(axis-1)*8);
}

// Compute 2D projected face geometry [cx, cy, ax, ay, dx, dy] (48B, 1e-6) from canonical [right, up, forward] basis.
fn render_view_cube_face(out_48,basis,face,up_axis) {
    if !out_48 || !basis || face<0 || face>5 {return 0;}
    let normal=0;let across=0;let down=0;
    if up_axis==RENDER_UP_Y {
        if face==0 {normal=3;across=1;down=-2;}
        else if face==1 {normal=1;across=-3;down=-2;}
        else if face==2 {normal=2;across=1;down=3;}
        else if face==3 {normal=-3;across=-1;down=-2;}
        else if face==4 {normal=-1;across=3;down=-2;}
        else {normal=-2;across=1;down=-3;}
    }else {
        if face==0 {normal=-2;across=1;down=-3;}
        else if face==1 {normal=1;across=2;down=-3;}
        else if face==2 {normal=3;across=1;down=-2;}
        else if face==3 {normal=2;across=-1;down=-3;}
        else if face==4 {normal=-1;across=-2;down=-3;}
        else {normal=-3;across=1;down=2;}
    }
    let right=basis;let up=basis+24;let forward=basis+48;
    if render__axis_comp(forward,normal)>=-1 {return 0;}
    store64(out_48,render__axis_comp(right,normal));
    store64(out_48+8,-render__axis_comp(up,normal));
    store64(out_48+16,render__axis_comp(right,across));
    store64(out_48+24,-render__axis_comp(up,across));
    store64(out_48+32,render__axis_comp(right,down));
    store64(out_48+40,-render__axis_comp(up,down));
    return 1;
}

fn render_view_cube_pick(basis,up_axis,local_x,local_y,size,scratch_48) {
    if !basis || !scratch_48 || size<2 || local_x<0 || local_x>=size || local_y<0 || local_y>=size {return -1;}
    let half=size/2;
    let px=(local_x-half)*1800000/half;
    let py=(local_y-half)*1800000/half;
    let i=0;
    while i<6 {
        if render_view_cube_face(scratch_48,basis,i,up_axis) {
            let dx=px-load64(scratch_48);let dy=py-load64(scratch_48+8);
            let a=load64(scratch_48+16);let b=load64(scratch_48+24);
            let c=load64(scratch_48+32);let d=load64(scratch_48+40);
            let det=render__abs(a*d-b*c);
            if det && render__abs(dx*d-dy*c)<=det && render__abs(a*dy-b*dx)<=det {return i;}
        }
        i=i+1;
    }
    return -1;
}
