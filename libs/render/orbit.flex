import "../../lib/f64.flex";
// Interactive orbit basis, screen-to-world ray unprojection, and ray picking.
// Coordinates use millimetres for camera eye/target and nanometres for world hits.
// Basis vectors use millionths; normalized ray directions use thousandths of millionths (1e9).

fn render__abs(n) {if n<0 {return -n;}return n;}
fn render__limit(v,low,high) {if v<low {return low;}if v>high {return high;}return v;}

fn render__sin(angle) {
    if angle%180000==0 {return 0;}
    if angle%360000==90000 || angle%360000==-270000 {return 1000000;}
    if angle%360000==-90000 || angle%360000==270000 {return -1000000;}
    while angle>180000 {angle=angle-360000;}
    while angle<-180000 {angle=angle+360000;}
    if angle>90000 {angle=180000-angle;}
    if angle<-90000 {angle=-180000-angle;}
    let x=angle*3141593/180000;
    let sq=x*x/1000000;
    let term=x;let sum=x;let i=1;
    while i<8 {
        term=-term*sq/(1000000*(i*2)*(i*2+1));
        sum=sum+term;i=i+1;
    }
    return sum;
}
fn render__cos(angle) {return render__sin(angle+90000);}

fn render__dot_1e9(a,b) {
    return (load64(a)*load64(b)+load64(a+8)*load64(b+8)+load64(a+16)*load64(b+16))/1000000000;
}
fn render__cross_raw(out,a,b) {
    store64(out,load64(a+8)*load64(b+16)-load64(a+16)*load64(b+8));
    store64(out+8,load64(a+16)*load64(b)-load64(a)*load64(b+16));
    store64(out+16,load64(a)*load64(b+8)-load64(a+8)*load64(b));
}
fn render__along(out,a,d,n,scale) {
    store64(out,load64(a)+load64(d)*n/scale);
    store64(out+8,load64(a+8)+load64(d+8)*n/scale);
    store64(out+16,load64(a+16)+load64(d+16)*n/scale);
}
fn render__perp(out,v,axis) {
    return render__along(out,v,axis,-render__dot_1e9(v,axis),1000000000);
}
fn render__norm2(v) {
    let x=load64(v);let y=load64(v+8);let z=load64(v+16);
    return x*x+y*y+z*z;
}
fn render__normalize_1e9(out,a) {
    let largest=render__abs(load64(a));
    let y_a=render__abs(load64(a+8));if y_a>largest {largest=y_a;}
    let z_a=render__abs(load64(a+16));if z_a>largest {largest=z_a;}
    if !largest {return 0;}
    let divisor=largest/1000000000+1;
    let x=load64(a)/divisor;let y=load64(a+8)/divisor;let z=load64(a+16)/divisor;
    let length=render_root(x*x+y*y+z*z);
    if !length {return 0;}
    store64(out,x*1000000000/length);
    store64(out+8,y*1000000000/length);
    store64(out+16,z*1000000000/length);
    return 1;
}

// Basis layout (72 bytes): right (+0), up (+24), forward (+48), each 3xi64 in 1e-6.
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

fn render_basis_angles(basis,yaw_mdeg,pitch_mdeg,roll_mdeg) {
    if !basis {return 0;}
    let right=basis;let up=basis+24;let forward=basis+48;
    let cp=render__cos(pitch_mdeg);let sp=render__sin(pitch_mdeg);
    let cy=render__cos(yaw_mdeg);let sy=render__sin(yaw_mdeg);
    store64(forward,-cp*cy/1000000);store64(forward+8,cp*sy/1000000);store64(forward+16,-sp);
    render_normalize(forward);
    store64(up,0);store64(up+8,0);store64(up+16,1000000);
    if !load64(forward) && !load64(forward+8) {
        store64(up+8,1000000);store64(up+16,0);
        if load64(forward+16)>0 {store64(up+8,-1000000);}
    }
    render_cross(right,forward,up);render_normalize(right);
    render_cross(up,right,forward);render_normalize(up);
    if roll_mdeg {return render_basis_roll(basis,basis,roll_mdeg);}
    return 1;
}

fn render_basis_align_normal(basis,normal) {
    if !basis || !normal {return 0;}
    let right=basis;let up=basis+24;let forward=basis+48;
    store64(forward,-load64(normal)/1000);
    store64(forward+8,-load64(normal+8)/1000);
    store64(forward+16,-load64(normal+16)/1000);
    if !render_normalize(forward) {return 0;}
    store64(up,0);store64(up+8,0);store64(up+16,1000000);
    if render__abs(load64(forward+16))>990000 {
        store64(up+8,1000000);store64(up+16,0);
        if load64(forward+16)>0 {store64(up+8,-1000000);}
    }
    render_cross(right,forward,up);render_normalize(right);
    render_cross(up,right,forward);render_normalize(up);
    return 1;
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

fn render_basis_standard_view(basis,face) {
    let yaw=45000;let pitch=35264;
    if face==0 {yaw=90000;pitch=0;}
    else if face==1 {yaw=0;pitch=0;}
    else if face==2 {yaw=90000;pitch=90000;}
    else if face==3 {yaw=-90000;pitch=0;}
    else if face==4 {yaw=180000;pitch=0;}
    else if face==5 {yaw=90000;pitch=-90000;}
    return render_basis_angles(basis,yaw,pitch,0);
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

// Invert render_camera() into a world ray (origin in nm, direction unnormalized).
fn render_unproject_ray(out_orig_nm,out_dir,eye_mm,target_mm,up_m,pan_nm,w,h,focal,distance_mm,ortho,x,y) {
    if !out_orig_nm || !out_dir || !eye_mm || !target_mm || !up_m || w<1 || h<1 || focal<1000 {
        return gui__fail("Invalid camera");
    }
    let buf=alloc(192);
    let forward=buf;let right=buf+24;let up=buf+48;
    let u=buf+72;let v=buf+96;let f=buf+120;let scaled=buf+144;
    let k=0;
    while k<24 {
        store64(forward+k,load64(target_mm+k)-load64(eye_mm+k));
        store64(scaled+k,load64(eye_mm+k)*1000);
        k=k+8;
    }
    let ok=render_normalize(forward);
    if ok {render_cross(right,forward,up_m);ok=render_normalize(right);}
    if !ok {syscall(11,buf,192,0,0,0,0);return gui__fail("Invalid camera");}
    render_cross(up,right,forward);
    render__cross_raw(u,up,forward);
    render__cross_raw(v,forward,right);
    render__cross_raw(f,right,up);
    let determinant=render__dot_1e9(right,u);
    let det_k=determinant/1000;
    if !det_k {syscall(11,buf,192,0,0,0,0);return gui__fail("Invalid camera");}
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
    syscall(11,buf,192,0,0,0,0);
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

// Intersect a ray with an axis-aligned plane (axis 0=YZ, 1=XZ, 2=XY).
fn render_ray_plane_hit(orig_nm,dir,axis,plane_pos_nm,min_den_1e9,out_u_nm,out_v_nm,out_t_f64) {
    if !orig_nm || !dir || axis<0 || axis>2 {return 0;}
    if min_den_1e9>0 {
        let ndir=alloc(24);
        let ok=render__normalize_1e9(ndir,dir);
        let nd=0;if ok {nd=render__abs(load64(ndir+axis*8));}
        syscall(11,ndir,24,0,0,0,0);
        if !ok || nd<min_den_1e9 {return 0;}
    }
    let ox=load64(orig_nm);let oy=load64(orig_nm+8);let oz=load64(orig_nm+16);
    let dx=load64(dir);let dy=load64(dir+8);let dz=load64(dir+16);
    let oa=ox;let da=dx;let o1=oy;let d1=dy;let o2=oz;let d2=dz;
    if axis==1 {oa=oy;da=dy;o1=ox;d1=dx;o2=oz;d2=dz;}
    else if axis==2 {oa=oz;da=dz;o1=ox;d1=dx;o2=oy;d2=dy;}
    let den_f=f64_from_i64(da);
    if !f64_magnitude(den_f) {return 0;}
    let t=f64_div(f64_sub(f64_from_i64(plane_pos_nm),f64_from_i64(oa)),den_f);
    if !f64_lt(0,t) {return 0;}
    if out_u_nm {store64(out_u_nm,f64_to_i64_round(f64_add(f64_from_i64(o1),f64_mul(t,f64_from_i64(d1)))));}
    if out_v_nm {store64(out_v_nm,f64_to_i64_round(f64_add(f64_from_i64(o2),f64_mul(t,f64_from_i64(d2)))));}
    if out_t_f64 {store64(out_t_f64,t);}
    return 1;
}

// Screen-space tolerance ray test against segment [a_nm, b_nm] (or point if a_nm==b_nm).
// Writes out_hit (40 bytes): d2 (+0), along (+8), px_nm (+16), py_nm (+24), pz_nm (+32).
fn render_ray_segment_hit(a_nm,b_nm,orig_nm,ndir_1e9,px_tol,win_h,distance_mm,ortho,out_hit) {
    if !a_nm || !b_nm || !orig_nm || !ndir_1e9 || win_h<1 {return 0;}
    let buf=alloc(144);
    let off=buf;let run=buf+24;let start=buf+48;let delta=buf+72;let tmp=buf+96;let miss=buf+120;
    let ox=(load64(a_nm)-load64(orig_nm))/1000;
    let oy=(load64(a_nm+8)-load64(orig_nm+8))/1000;
    let oz=(load64(a_nm+16)-load64(orig_nm+16))/1000;
    let rx=(load64(b_nm)-load64(a_nm))/1000;
    let ry=(load64(b_nm+8)-load64(a_nm+8))/1000;
    let rz=(load64(b_nm+16)-load64(a_nm+16))/1000;
    store64(off,ox);store64(off+8,oy);store64(off+16,oz);
    store64(run,rx);store64(run+8,ry);store64(run+16,rz);
    render__perp(start,off,ndir_1e9);
    render__perp(delta,run,ndir_1e9);
    let denom=render__norm2(delta);let t=0;
    if denom {
        let num=-(load64(start)*load64(delta)+load64(start+8)*load64(delta+8)+load64(start+16)*load64(delta+16));
        if num>=denom {t=1000000000;}
        else if num>0 {t=f64_to_i64_round(f64_mul(f64_div(f64_from_i64(num),f64_from_i64(denom)),f64_from_i64(1000000000)));}
    }else if render__dot_1e9(ndir_1e9,run)<0 {t=1000000000;}
    render__along(tmp,off,run,t,1000000000);
    let along=render__dot_1e9(ndir_1e9,tmp);
    if along<=0 {syscall(11,buf,144,0,0,0,0);return 0;}
    let tol=distance_mm*px_tol*1053/win_h;
    if !ortho {tol=along*px_tol*1053/(1000*win_h);}
    tol=render__limit(tol,10,500000);
    render__along(miss,start,delta,t,1000000000);
    let d2=render__norm2(miss);
    if d2>tol*tol {syscall(11,buf,144,0,0,0,0);return 0;}
    if out_hit {
        store64(out_hit,d2);store64(out_hit+8,along);
        store64(out_hit+16,load64(a_nm)+rx*t/1000000);
        store64(out_hit+24,load64(a_nm+8)+ry*t/1000000);
        store64(out_hit+32,load64(a_nm+16)+rz*t/1000000);
    }
    syscall(11,buf,144,0,0,0,0);
    return 1;
}
