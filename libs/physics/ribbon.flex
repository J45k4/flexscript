// Host-side finite-width ribbons over shared rigid-body contacts.
// The four axial fibers, shear and torsion use the existing rigid world.
// See ribbon.md for the API, stability bounds and model limitations.
import "physics.flex";
import "soft-chain-core.flex";
import "../../lib/f64-math.flex";

// Chain: the first 80 bytes match sc_chain, followed by half width, half
// thickness, scratch and torsion factor. Each fiber has seven 64-bit words.
fn rc_anchor(body,y,z,out) {
    let k=0; while k<3 {
        store64(out+k*8,ph_add(ph_mul(load64(body+280+k*8),y),ph_mul(load64(body+304+k*8),z))); k=k+1;
    }
    ph_cross(out+24,body+88,out);
    k=0; while k<3 { store64(out+24+k*8,ph_add(load64(out+24+k*8),load64(body+64+k*8))); k=k+1; }
    return 1;
}
fn rc_check(chain) {
    if !sc_check(chain) { return 0; }
    let world=load64(chain); let dt=load64(world+120);
    let w2=ph_mul(load64(chain+80),load64(chain+80)); let t2=ph_mul(load64(chain+88),load64(chain+88));
    let i=0; while i<load64(chain+8) {
        let body=ph_body(world,load64(load64(chain+24)+i*8)); let axis=0;
        while axis<3 {
            let inv=load64(body+120+axis*8); if !ph_finite(inv) || ph_lt(inv,0) { return 0; }
            // Two neighbors, four quarter-weight fibers: sum k*r_perp^2.
            let r2=ph_add(w2,t2); if axis==1 { r2=t2; } if axis==2 { r2=w2; }
            let spring=ph_mul(ph_mul(load64(chain+48),r2),inv);
            let damp=ph_mul(ph_mul(load64(chain+64),r2),inv);
            // Rest-state midpoint-director angular stiffness/damping screen.
            // Nonlinear/contact dynamics still require explicit qualification.
            if axis!=0 {
                let rest=load64(load64(chain+32)+16); let l2=ph_mul(rest,rest);
                spring=ph_add(spring,ph_mul(ph_mul(ph_mul(load64(chain+48),0x3eaaaaab),ph_mul(l2,0x3f000000)),inv));
                damp=ph_add(damp,ph_mul(ph_mul(ph_mul(load64(chain+64),0x3eaaaaab),ph_mul(l2,0x3f000000)),inv));
            }
            if axis==0 {
                let factor=ph_mul(load64(chain+104),0x40000000);
                spring=ph_add(spring,ph_mul(ph_mul(load64(chain+48),factor),inv));
                damp=ph_add(damp,ph_mul(ph_mul(load64(chain+64),factor),inv));
            }
            if ph_lt(0x3e800000,ph_mul(spring,ph_mul(dt,dt))) || ph_lt(0x3e000000,ph_mul(damp,dt)) { return 0; }
            axis=axis+1;
        } i=i+1;
    } return 1;
}
// Saint-Venant rectangular-section factor (MIT OCW Connor11-3, eq11-41).
// K1=1-192/(pi^5*r)*sum_odd tanh(n*pi*r/2)/n^5; r=width/thickness.
// k=GJ/L=stretch*(2*halfThickness)^2*K1/9 with nominal G/E=1/3.
fn rc_torsion_factor(width,thickness) {
    h_assert(!ph_lt(width,thickness),"ribbon width must be at least thickness");
    let r=f64_div(gpu_f32_unpack(width),gpu_f32_unpack(thickness));
    let pi=f64_div(f64_from_i64(3141592653589793),f64_from_i64(1000000000000000)); let one=f64_from_i64(1); let sum=0; let n=1;
    while n<128 {
        let nf=f64_from_i64(n); let e=f64_exp(f64_sub(0,f64_mul(f64_mul(pi,r),nf)));
        let tanh=f64_div(f64_sub(one,e),f64_add(one,e)); let n2=f64_mul(nf,nf); let n5=f64_mul(f64_mul(n2,n2),nf);
        sum=f64_add(sum,f64_div(tanh,n5)); n=n+2;
    }
    let pi2=f64_mul(pi,pi); let pi5=f64_mul(f64_mul(pi2,pi2),pi);
    let correction=f64_sub(one,f64_div(f64_mul(f64_from_i64(192),sum),f64_mul(pi5,r)));
    let t=gpu_f32_unpack(thickness);
    return gpu_f32_pack(f64_div(f64_mul(f64_mul(f64_mul(t,t),f64_from_i64(4)),correction),f64_from_i64(9)));
}

fn rc_chain(world,ids,count,stretch,bend,damping,width,thickness) {
    h_assert(ph_positive(width) && ph_positive(thickness),"invalid ribbon cross-section");
    // Reuse original ID/material/translation validation, then replace its links.
    let base=sc_chain(world,ids,count,stretch,bend,damping); let chain=alloc(120);
    let k=0; while k<10 { store64(chain+k*8,load64(base+k*8)); k=k+1; }
    let nlinks=(count-1)*4+count-2; let links=alloc(nlinks*56); let scratch=alloc(280);
    store64(chain+16,nlinks); store64(chain+32,links); store64(chain+40,alloc(count*48)); store64(chain+72,chain);
    store64(chain+80,width); store64(chain+88,thickness); store64(chain+96,scratch); store64(chain+104,rc_torsion_factor(width,thickness));
    let old=load64(base+32); let index=0; let i=0;
    while i<count*2-3 {
        let copies=1; if i<count-1 { copies=4; } let j=0;
        while j<copies {
            let link=links+index*56; store64(link,load64(old+i*40)); store64(link+8,load64(old+i*40+8));
            let spring=load64(old+i*40+24); let damp=load64(old+i*40+32); let y=0; let z=0;
            if copies==4 {
                spring=ph_mul(spring,0x3e800000); damp=ph_mul(damp,0x3e800000);
                if j==0 { y=width; } if j==1 { y=ph_neg(width); } if j==2 { z=thickness; } if j==3 { z=ph_neg(thickness); }
            }
            store64(link+24,spring); store64(link+32,damp); store64(link+40,y); store64(link+48,z);
            let a=ph_body(world,load64(link)); let b=ph_body(world,load64(link+8));
            rc_anchor(a,y,z,scratch); rc_anchor(b,y,z,scratch+48); k=0;
            while k<3 { store64(scratch+96+k*8,ph_sub(ph_add(load64(b+8+k*8),load64(scratch+48+k*8)),ph_add(load64(a+8+k*8),load64(scratch+k*8)))); k=k+1; }
            let rest=ph_sqrt(ph_vdot(scratch+96,scratch+96)); h_assert(ph_positive(rest),"invalid fiber rest length"); store64(link+16,rest);
            index=index+1; j=j+1;
        } i=i+1;
    }
    syscall(11,old,(count*2-3)*40,0,0,0,0); syscall(11,load64(base+40),count*24,0,0,0,0); syscall(11,base,80,0,0,0,0);
    store64(chain+112,0);
    h_assert(rc_check(chain),"ribbon explicit integration screening failed"); return chain;
}
// Midpoint-director shear: U = ks/2 * |d - m(m.d)|^2,
// m=(aX+bX)/|aX+bX|. Midpoint avoids penalizing pure bending as shear
// to first order. ks=stretch/3 assumes nominal incompressible isotropic G/E.
// This is an explicit, uncalibrated material assumption, not fitted to carry.
// Rayleigh damping uses transverse(vB-vA - avg(omegaA,omegaB) cross d).
// Independent Flexscript reference for the experimental folded-link shear.
// The chain's scratch buffer has 280 bytes. This helper uses 264.
fn rcf_get(p,i) { return load64(p+i*8); }
fn rcf_put(p,i,value) { store64(p+i*8,value); }
fn rcf_dot(a,b) {
    return f64_add(f64_add(f64_mul(rcf_get(a,0),rcf_get(b,0)),f64_mul(rcf_get(a,1),rcf_get(b,1))),f64_mul(rcf_get(a,2),rcf_get(b,2)));
}
fn rcf_cross(out,a,b) {
    let i=0; while i<3 {
        let j=(i+1)%3; let k=(i+2)%3;
        rcf_put(out,i,f64_sub(f64_mul(rcf_get(a,j),rcf_get(b,k)),f64_mul(rcf_get(a,k),rcf_get(b,j))));
        i=i+1;
    }
}
fn rcf_load(body,offset,i) { return gpu_f32_unpack(load64(body+offset+i*8)); }
fn rcf_shear(a,b,ks,cs,scratch) {
    let d=scratch; let u=d+24; let dv=u+24; let omega=dv+24;
    let da=omega+24; let db=da+24; let cross=db+24; let damp=cross+24;
    let moment=damp+24; let dir=moment+24; let damp_torque=dir+24;
    let one=f64_from_i64(1); let two=f64_from_i64(2); let half=f64_div(one,two);
    let cutoff=f64_div(one,f64_from_i64(4)); let j=0;
    while j<3 {
        rcf_put(da,j,rcf_load(a,256,j)); rcf_put(db,j,rcf_load(b,256,j));
        rcf_put(u,j,f64_add(rcf_get(da,j),rcf_get(db,j)));
        rcf_put(d,j,f64_sub(rcf_load(b,8,j),rcf_load(a,8,j)));
        rcf_put(omega,j,f64_mul(half,f64_add(rcf_load(b,88,j),rcf_load(a,88,j))));
        rcf_put(dv,j,f64_sub(rcf_load(b,64,j),rcf_load(a,64,j))); j=j+1;
    }
    let ratio=f64_div(rcf_dot(u,u),cutoff); let rest=f64_sub(one,ratio);
    let mean=f64_div(f64_sub(two,ratio),cutoff); let end=f64_mul(rest,rest);
    let slope=f64_div(f64_mul(two,rest),cutoff);
    let ha=rcf_dot(d,da); let hb=rcf_dot(d,db); let h=f64_add(ha,hb);
    let shape=f64_sub(f64_div(f64_mul(f64_sub(0,h),h),f64_mul(cutoff,cutoff)),
        f64_mul(f64_mul(slope,half),f64_add(f64_mul(ha,ha),f64_mul(hb,hb))));
    rcf_cross(cross,omega,d);
    j=0; while j<3 {rcf_put(dv,j,f64_sub(rcf_get(dv,j),rcf_get(cross,j))); j=j+1;}
    let va=rcf_dot(dv,da); let vb=rcf_dot(dv,db); let blend=f64_mul(half,end);
    j=0; while j<3 {
        let x=rcf_get(da,j); let y=rcf_get(db,j); let sum=rcf_get(u,j);
        let vel=f64_sub(f64_sub(rcf_get(dv,j),f64_mul(f64_mul(mean,f64_add(va,vb)),sum)),f64_mul(blend,f64_add(f64_mul(va,x),f64_mul(vb,y))));
        rcf_put(damp,j,f64_mul(gpu_f32_unpack(cs),vel));
        let elastic=f64_sub(f64_sub(rcf_get(d,j),f64_mul(f64_mul(mean,h),sum)),f64_mul(blend,f64_add(f64_mul(ha,x),f64_mul(hb,y))));
        let force=gpu_f32_pack(f64_add(f64_mul(gpu_f32_unpack(ks),elastic),rcf_get(damp,j)));
        if !ph_finite(force) {return 0;}
        store64(a+144+j*8,ph_add(load64(a+144+j*8),force));
        store64(b+144+j*8,ph_sub(load64(b+144+j*8),force)); j=j+1;
    }
    rcf_cross(damp_torque,d,damp);
    let side=0; while side<2 {
        let body=a; let axis=da; let other=db; let longitudinal=ha;
        if side {body=b; axis=db; other=da; longitudinal=hb;}
        let local=f64_add(f64_mul(mean,h),f64_mul(blend,longitudinal));
        j=0; while j<3 {
            rcf_put(dir,j,f64_add(f64_mul(shape,rcf_get(other,j)),f64_mul(local,rcf_get(d,j)))); j=j+1;
        }
        rcf_cross(moment,axis,dir);
        j=0; while j<3 {
            let torque=gpu_f32_pack(f64_add(f64_mul(gpu_f32_unpack(ks),rcf_get(moment,j)),f64_mul(half,rcf_get(damp_torque,j))));
            if !ph_finite(torque) {return 0;}
            store64(body+168+j*8,ph_add(load64(body+168+j*8),torque)); j=j+1;
        }
        side=side+1;
    }
    return 1;
}

fn rc_shear(chain) {
    let world=load64(chain); let ids=load64(chain+24); let s=load64(chain+96);
    let ks=ph_mul(load64(chain+48),0x3eaaaaab); let cs=ph_mul(load64(chain+64),0x3eaaaaab);
    let i=0; while i+1<load64(chain+8) {
        let a=ph_body(world,load64(ids+i*8)); let b=ph_body(world,load64(ids+(i+1)*8)); let k=0;
        while k<3 {
            store64(s+k*8,ph_sub(load64(b+8+k*8),load64(a+8+k*8)));
            store64(s+24+k*8,ph_add(load64(a+256+k*8),load64(b+256+k*8)));
            store64(s+120+k*8,ph_mul(ph_add(load64(a+88+k*8),load64(b+88+k*8)),0x3f000000)); k=k+1;
        }
        let n2=ph_vdot(s+24,s+24); if !ph_finite(n2) { return 0; }
        if load64(chain+112) && ph_lt(n2,0x3e800000) {
            if !rcf_shear(a,b,ks,cs,s) { return 0; }
        } else {
            if ph_lt(n2,0x2b8cbccc) { return 0; }
            let inv=ph_rcp(ph_sqrt(n2)); k=0;
            while k<3 { store64(s+24+k*8,ph_mul(load64(s+24+k*8),inv)); k=k+1; }
            let h=ph_vdot(s,s+24); ph_cross(s+168,s+120,s); k=0;
            while k<3 {
                store64(s+48+k*8,ph_sub(load64(s+k*8),ph_mul(h,load64(s+24+k*8))));
                store64(s+144+k*8,ph_sub(ph_sub(load64(b+64+k*8),load64(a+64+k*8)),load64(s+168+k*8))); k=k+1;
            }
            let longitudinal=ph_vdot(s+144,s+24); k=0;
            while k<3 {
                let damp=ph_mul(cs,ph_sub(load64(s+144+k*8),ph_mul(longitudinal,load64(s+24+k*8))));
                store64(s+144+k*8,damp);
                let f=ph_add(ph_mul(ks,load64(s+48+k*8)),damp); if !ph_finite(f) { return 0; }
                store64(a+144+k*8,ph_add(load64(a+144+k*8),f)); store64(b+144+k*8,ph_sub(load64(b+144+k*8),f)); k=k+1;
            }
            // Split damping torque equally; elastic director derivative is exact.
            ph_cross(s+168,s,s+144); let scale=ph_mul(ph_mul(ks,h),inv); let side=0;
            while side<2 {
                let body=a; if side { body=b; } ph_cross(s+96,body+256,s+48); k=0;
                while k<3 {
                    let torque=ph_add(ph_mul(scale,load64(s+96+k*8)),ph_mul(load64(s+168+k*8),0x3f000000));
                    if !ph_finite(torque) { return 0; } store64(body+168+k*8,ph_add(load64(body+168+k*8),torque)); k=k+1;
                } side=side+1;
            }
        }
        i=i+1;
    } return 1;
}

// Periodic twist energy U=2*k*qrel.x^2/(qrel.x^2+qrel.w^2).
// Its small-angle torsion is k. The rectangular torsion factor is computed
// at construction from geometry; nominal G/E=1/3 remains uncalibrated.
// Exact twist-angle Jacobian yields equal/opposite elastic/damping torques.
fn rc_torsion(chain) {
    let world=load64(chain); let ids=load64(chain+24); let s=load64(chain+96);
    let factor=load64(chain+104);
    let stiffness=ph_mul(load64(chain+48),factor); let damping=ph_mul(load64(chain+64),factor);
    let i=0; while i+1<load64(chain+8) {
        let a=ph_body(world,load64(ids+i*8)); let b=ph_body(world,load64(ids+(i+1)*8)); let k=0;
        while k<3 { store64(s+192+k*8,ph_neg(load64(a+32+k*8))); k=k+1; } store64(s+216,load64(a+56));
        ph_qmul(s+224,s+192,b+32);
        let x=load64(s+224); let y=load64(s+232); let z=load64(s+240); let w=load64(s+248);
        let den=ph_add(ph_mul(x,x),ph_mul(w,w)); if !ph_finite(den) || ph_lt(den,0x2b8cbccc) { return 0; }
        let inv=ph_rcp(den);
        ph_vset(s+256,0x3f800000,ph_mul(ph_add(ph_mul(w,z),ph_mul(x,y)),inv),ph_mul(ph_sub(ph_mul(x,z),ph_mul(w,y)),inv));
        ph_rotate(s+24,a+256,s+256); let rate=0; k=0;
        while k<3 { rate=ph_add(rate,ph_mul(load64(s+24+k*8),ph_sub(load64(b+88+k*8),load64(a+88+k*8)))); k=k+1; }
        let sine=ph_mul(ph_mul(ph_mul(x,w),0x40000000),inv);
        let magnitude=ph_add(ph_mul(stiffness,sine),ph_mul(damping,rate)); if !ph_finite(magnitude) { return 0; }
        k=0; while k<3 {
            let torque=ph_mul(magnitude,load64(s+24+k*8)); if !ph_finite(torque) { return 0; }
            store64(a+168+k*8,ph_add(load64(a+168+k*8),torque)); store64(b+168+k*8,ph_sub(load64(b+168+k*8),torque)); k=k+1;
        }
        i=i+1;
    } return 1;
}

fn rc_forces(chain) {
    // ph_integrate advances quaternions after the engine's cache pass.
    // Offset forces/directors must use this step's pose, not the prior frame.
    let node=0; while node<load64(chain+8) {
        ph_cache_body(ph_body(load64(chain),load64(load64(chain+24)+node*8))); node=node+1;
    }
    let world=load64(chain); let links=load64(chain+32); let s=load64(chain+96); let i=0;
    while i<load64(chain+16) {
        let link=links+i*56; let a=ph_body(world,load64(link)); let b=ph_body(world,load64(link+8));
        rc_anchor(a,load64(link+40),load64(link+48),s); rc_anchor(b,load64(link+40),load64(link+48),s+48);
        let k=0; while k<3 { store64(s+96+k*8,ph_sub(ph_add(load64(b+8+k*8),load64(s+48+k*8)),ph_add(load64(a+8+k*8),load64(s+k*8)))); k=k+1; }
        let d2=ph_vdot(s+96,s+96); if !ph_finite(d2) || ph_lt(d2,0x2b8cbccc) { return 0; }
        let length=ph_sqrt(d2); let inv=ph_rcp(length); let speed=0; k=0;
        while k<3 {
            let n=ph_mul(load64(s+96+k*8),inv); store64(s+96+k*8,n);
            speed=ph_add(speed,ph_mul(ph_sub(load64(s+72+k*8),load64(s+24+k*8)),n)); k=k+1;
        }
        let magnitude=ph_add(ph_mul(load64(link+24),ph_sub(length,load64(link+16))),ph_mul(load64(link+32),speed));
        if !ph_finite(magnitude) { return 0; }
        k=0; while k<3 {
            let force=ph_mul(magnitude,load64(s+96+k*8)); store64(s+120+k*8,force);
            store64(a+144+k*8,ph_add(load64(a+144+k*8),force)); store64(b+144+k*8,ph_sub(load64(b+144+k*8),force)); k=k+1;
        }
        ph_cross(s+144,s,s+120); k=0; while k<3 { store64(a+168+k*8,ph_add(load64(a+168+k*8),load64(s+144+k*8))); k=k+1; }
        ph_cross(s+144,s+48,s+120); k=0; while k<3 { store64(b+168+k*8,ph_sub(load64(b+168+k*8),load64(s+144+k*8))); k=k+1; }
        i=i+1;
    } if !rc_shear(chain) { return 0; } return rc_torsion(chain);
}
// A group step sums every chain's force before advancing the shared world once.
// Chains may not share particles; use a single chain for connected material.
fn rc_step_group(chains, n) {
    if n < 1 || n > 128 { return 0; }
    let first = load64(chains); if !first { return 0; } let world = load64(first); if load64(world + 192) { return 0; }
    let i = 0; while i < n {
        let c = load64(chains + i * 8); if !c || load64(c) != world || !rc_check(c) { return 0; }
        let j = 0; while j < i {
            let other = load64(chains + j * 8); let a = 0;
            while a < load64(c + 8) { let b = 0; while b < load64(other + 8) {
                if load64(load64(c + 24) + a * 8) == load64(load64(other + 24) + b * 8) { return 0; } b = b + 1;
            } a = a + 1; } j = j + 1;
        } i = i + 1;
    }
    i = 0; while i < n { let c = load64(chains + i * 8); let count = load64(c + 8); let ids = load64(c + 24); let saved = load64(c + 40); let a = 0;
        while a < count { let body = ph_body(world,load64(ids+a*8)); let k = 0; while k < 6 { store64(saved+a*48+k*8,load64(body+144+k*8)); k=k+1; } a=a+1; } i=i+1;
    }
    let valid = 1; i = 0; while i < n && valid { valid = rc_forces(load64(chains + i * 8)); i = i + 1; }
    let result = 0; if valid { result = ph_step(world); } else { store64(world + 192, 2); }
    i = 0; while i < n { let c = load64(chains+i*8); let a = 0; while a < load64(c+8) {
        let body = ph_body(world,load64(load64(c+24)+a*8)); let k = 0; while k < 6 { store64(body+144+k*8,load64(load64(c+40)+a*48+k*8)); k=k+1; } a=a+1;
    } i=i+1; } return result;
}
fn rc_step(chain) { return rc_step_group(chain + 72,1); }
fn rc_close(chain) {
    let count=load64(chain+8); syscall(11,load64(chain+24),count*8,0,0,0,0);
    syscall(11,load64(chain+32),load64(chain+16)*56,0,0,0,0); syscall(11,load64(chain+40),count*48,0,0,0,0);
    syscall(11,load64(chain+96),280,0,0,0,0); return syscall(11,chain,120,0,0,0,0);
}

// Enable the alternate shear law on highly folded links for this ribbon.
fn rc_folded_shear(chain, enable) {
    h_assert(enable == 0 || enable == 1, "invalid ribbon shear mode");
    store64(chain+112,enable);
    return chain;
}
