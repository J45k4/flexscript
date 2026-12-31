import "math.flex";
import "traversal.flex";
import "barycentric.flex";
import "../materials/sample.flex";
// Intersections are measured in world space even for a scaled BLAS.
fn pt_sphere(x,y,z,a,b,c,r) {
    let mid= -((x*a+y*b+z*c)>>16);
    if mid< -r {return 0;}
    x=x+pt_mul(a,mid);y=y+pt_mul(b,mid);z=z+pt_mul(c,mid);
    let square=r*r-x*x-y*y-z*z;
    if square<0 {return 0;}
    let chord=pt_sqrt(square);
    if mid-chord>5 {return mid-chord;}return mid+chord;
}
fn pt_box(o,p) {
    let near= -2147483647;let far=2147483647;let k=0;
    while k<24 {
        let d=pt_direction(o,p,k);let a=pt_local(o,p,k);
        let b=load64(o+136+k);
        if !d {if film_abs(a)>b {return 0;}}
        else {
            let inv=gpu_f32_mul(gpu_f32_rcp_approx(pt_small(d)),0x47800000);
            let u=pt_int(gpu_f32_mul(pt_float(-b-a),inv));
            let v=pt_int(gpu_f32_mul(pt_float(b-a),inv));
            near=pt_max(near,pt_min(u,v));far=pt_min(far,pt_max(u,v));
            if far<near || far<6 {return 0;}
        }
        k=k+8;
    }
    if near>5 {return near;}return far;
}
fn pt_cylinder(o,p) {
    let x=pt_local(o,p,0);let y=pt_local(o,p,8);let z=pt_local(o,p,16);
    let a=pt_direction(o,p,0);let b=pt_direction(o,p,8);let c=pt_direction(o,p,16);
    let r=load64(o+136);let h=load64(o+144);let best=2147483647;
    let f=pt_len(a,0,c);
    if f>0 {
        let t=pt_sphere(x,0,z,pt_div16(a,f),0,pt_div16(c,f),r);
        if t>0 {
            let d=pt_div16(t,f);
            if d>5 && film_abs(y+pt_mul(d,b))<=h {best=d;}
        }
    }
    if b {
        let cap=h;if b>0 {cap= -h;}
        let d=pt_div16(cap-y,b);
        if d<6 {d=pt_div16(-cap-y,b);}
        if d>5 && d<best {
            let u=x+pt_mul(d,a);let v=z+pt_mul(d,c);
            if u*u+v*v<=r*r {best=d;}
        }
    }
    return best;
}
fn pt_mesh(o,p) {
    let scale=load64(o+136);
    let x=pt_div16(pt_local(o,p,0),scale);
    let y=pt_div16(pt_local(o,p,8),scale);
    let z=pt_div16(pt_local(o,p,16),scale);
    let dx=pt_direction(o,p,0);let dy=pt_direction(o,p,8);let dz=pt_direction(o,p,16);
    let near=0;let layers=0;
    // Continue through cutouts within the same bottom-level tree. A shadow
    // segment uses identical geometry, so gaps also let light through.
    while layers<64 {
        let hit=pt_mesh_hit(load64(o+24),load64(o+32),x+pt_mul(dx,near),y+pt_mul(dy,near),z+pt_mul(dz,near),dx,dy,dz);
        if !hit {return 0;}
        let d=near+(hit&4294967295);
        let id=load64(o+8);
        if !id {id=((hit>>32)&65535)+load64(o+248);}
        let m=load64(gpu_launch_word(2)+360)+id*96;
        let keep=1;
        if load64(m+72)<0 && (load64(m+80)&3) {
            let tri=(hit>>48)&65535;
            let bary=pt_weights(load64(o+32)+tri*64,x+pt_mul(dx,d),y+pt_mul(dy,d),z+pt_mul(dz,d));
            let seed=pt_pixel(gpu_block_x()*64+gpu_thread_x())+gpu_launch_word(3)*17993+load64(o+16)*5719+tri*109;
            keep=mt_keep(m,load64(o+232)+tri*128,bary,seed);
        }
        // A self-hit below the world-space ray bias must not hide a
        // later opaque face in the same mesh.
        let t=(d*scale)>>16;
        if keep && t>5 && t<=4294967295 {return (hit&0xffffffff00000000)|t;}
        near=d+3;layers=layers+1;
    }
    return 0;
}
fn pt_test(o,p) {
    let kind=load64(o);
    if kind==1 {
        return pt_sphere(load64(p)-load64(o+40),load64(p+8)-load64(o+48),load64(p+16)-load64(o+56),
                          load64(p+24),load64(p+32),load64(p+40),load64(o+136));
    }
    if kind==2 {return pt_box(o,p);}
    if kind==4 {return pt_cylinder(o,p);}
    return pt_mesh(o,p);
}
// The retained glass material describes one dielectric pane per instance.
// For a direct light connection approximate the two interfaces at normal
// incidence, tinting the segment once. Continue looking for opaque blockers.
// Camera and bounce rays still refract at the actual surfaces.
fn pt_window(p,w,o) {
    let m=load64(w+360)+load64(o+8)*96;
    if !load64(m+32) {return 0;}
    let pass=4096-pt_dielectric_f0(load64(m+40));
    let c=film_scale(pt_product(load64(p+56),load64(m)),(pass*pass)>>12);
    store64(p+56,c);return c;
}
// Scene pointer at launch word 2. Store object and primitive in the ray
// record. A shadow segment stops at the first opaque occluder in range.
fn pt_trace(p,best,shadow) {
    let w=gpu_launch_word(2);let q=load64(w+376);let end=q+load64(w+392);
    let target=0;let hit=0;let limit=pt_limit(best);
    let x=pt_float(load64(p));let y=pt_float(load64(p+8));let z=pt_float(load64(p+16));
    let u=pt_inverse(pt_small(load64(p+24)));let v=pt_inverse(pt_small(load64(p+32)));let s=pt_inverse(pt_small(load64(p+40)));
    while q<end {
        let step=32;
        if pt_slab(q,x,y,z,u,v,s,limit) {
            let id=load64(q)>>32;
            if id {
                let o=load64(w+368)+(id-1)*256;
                let candidate=0;
                // A retained backdrop can be visible to camera and bounce
                // rays while leaving direct illumination unobstructed.
                if !shadow || !(gpu_launch_word(7)&128) || !(load64(o+248)&1) {candidate=pt_test(o,p);}
                let t=candidate&4294967295;
                if t>5 && t<best && !(shadow && load64(o)==1 && load64(o+24)) {
                    if shadow {
                        if !(gpu_launch_word(7)&128) || !pt_window(p,w,o) {return 1;}
                    }else {
                        best=t;target=o;hit=candidate;limit=pt_limit(t);
                    }
                }
            }
        }else {step=load64(q)&4294967295;}
        q=q+step;
    }
    if !shadow {store64(p+64,target);store64(p+72,hit);}
    return 0;
}
