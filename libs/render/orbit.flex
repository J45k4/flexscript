import "view.flex";
import "../../lib/f64.flex";
// Screen-to-world ray picking and plane/segment hit tests over render/view.flex.
// Coordinates use millimetres for camera eye/target and nanometres for world hits.
// Basis vectors use millionths; normalized ray directions use thousandths of millionths (1e9).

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

// Invert render_camera() into a world ray (origin in nm, direction unnormalized).
fn render_unproject_ray(out_orig_nm,out_dir,eye_mm,target_mm,up_m,pan_nm,w,h,focal,distance_mm,ortho,x,y) {
    let buf=alloc(192);
    let ok=render_unproject_ray_into(out_orig_nm,out_dir,eye_mm,target_mm,up_m,pan_nm,w,h,focal,distance_mm,ortho,x,y,buf);
    syscall(11,buf,192,0,0,0,0);
    return ok;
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
