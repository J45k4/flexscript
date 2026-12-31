// First-order triangular magnetostatic elements. Coordinates and stack
// length in metres, Az in Wb/m, J in A/m², B in tesla. Weak form scaled
// by mu0. The Dirichlet mask identifies prescribed Az nodes.
// Element storage: vertex indices, three gradients of N, area, 1/mu_r.
import "drive-common.flex";

global DRV_TRI_BYTES=88;
fn drv_mu0() {return f64_mul(cad_f64_pi(),cad_f64_frac(4,10000000));}
fn drv_triangle(t,xy,a,b,c,mu) {
    store64(t,a);store64(t+8,b);store64(t+16,c);
    let u=xy+a*16;let v=xy+b*16;let w=xy+c*16;
    let det=f64_sub(f64_mul(f64_sub(load64(v),load64(u)),f64_sub(load64(w+8),load64(u+8))),
                    f64_mul(f64_sub(load64(w),load64(u)),f64_sub(load64(v+8),load64(u+8))));
    if !f64_is_finite(det) || f64_le(cad_f64_abs(det),cad_f64_pow10(-20)) || !f64_gt(mu,0) || !f64_is_finite(mu) {return 0;}
    let i=0;
    while i<3 {
        let q=xy+16*load64(t+8*((i+1)%3));let r=xy+16*load64(t+8*((i+2)%3));
        store64(t+24+16*i,f64_div(f64_sub(load64(q+8),load64(r+8)),det));
        store64(t+32+16*i,f64_div(f64_sub(load64(r),load64(q)),det));
        i=i+1;
    }
    store64(t+72,drv_ratio(cad_f64_abs(det),2));store64(t+80,f64_div(cad_f64_one(),mu));
    return 1;
}

// Eliminate constrained columns and rows together to preserve SPD.
fn drv_stiffness(t,coo,fixed,values,rhs) {
    let factor=f64_mul(load64(t+72),load64(t+80));let i=0;
    while i<3 {
        let row=load64(t+8*i);
        if !load8(fixed+row) {
            let g=t+24+16*i;let j=0;
            while j<3 {
                let col=load64(t+8*j);let h=t+24+16*j;
                let dot=f64_add(f64_mul(load64(g),load64(h)),f64_mul(load64(g+8),load64(h+8)));
                let k=f64_mul(factor,dot);
                if load8(fixed+col) {
                    if values {drv_acc(rhs+row*8,cad_f64_neg(f64_mul(k,load64(values+col*8))));}
                }else if !cad_coo_add(coo,row,col,k) {return 0;}
                j=j+1;
            }
        }
        i=i+1;
    }
    return 1;
}
fn drv_source(t,fixed,rhs,jz,bx,by) {
    let i=0;let j=drv_ratio(f64_mul(drv_mu0(),jz),3);
    while i<3 {
        let row=load64(t+8*i);
        if !load8(fixed+row) {
            let g=t+24+16*i;
            let src=f64_sub(f64_mul(bx,load64(g+8)),f64_mul(by,load64(g)));
            let density=f64_add(j,f64_mul(load64(t+80),src));
            drv_acc(rhs+8*row,f64_mul(load64(t+72),density));
        }
        i=i+1;
    }
    return 0;
}
fn drv_field(t,az,b) {
    let x=0;let y=0;let i=0;
    while i<3 {
        let v=load64(az+8*load64(t+8*i));
        x=f64_add(x,f64_mul(v,load64(t+32+16*i)));
        y=f64_sub(y,f64_mul(v,load64(t+24+16*i)));i=i+1;
    }
    store64(b,x);store64(b+8,y);return f64_add(drv_sq(x),drv_sq(y));
}
fn drv_matrix(t,nt,n,fixed,values,rhs) {
    let coo=cad_coo_new(nt*9+n);if !coo {return 0;}
    let i=0;let ok=1;
    while i<n && ok {
        if load8(fixed+i) {
            ok=cad_coo_add(coo,i,i,cad_f64_one());
            if values {store64(rhs+i*8,load64(values+i*8));}
        }
        i=i+1;
    }
    i=0;
    while i<nt && ok {
        ok=drv_stiffness(t+i*DRV_TRI_BYTES,coo,fixed,values,rhs);i=i+1;
    }
    let csr=0;if ok {csr=cad_coo_to_csr(coo,n);}
    cad_coo_free(coo);return csr;
}

fn drv_component(parents,i) {
    while i!=load64(parents+i*8) {
        let p=load64(parents+i*8);store64(parents+i*8,load64(parents+8*p));i=p;
    }
    return i;
}
// Low-level planar API for an arbitrary mesh. Per node: xy two f64,
// fixed u8, prescribed Az f64. Per cell: three i64 node indices followed
// by mu_r, Jz, Brx, Bry (four f64). Caller supplies n f64 Az and 2*nt
// f64 element field outputs. Return PCG iterations or zero on failure.
fn cad_magnetic_plane(n,xy,fixed,values,nt,cells,az,fields) {
    if n<3 || n>32768 || nt<1 || nt>65536 || !xy || !fixed || !values || !cells || !az || !fields {return 0;}
    let i=0;let boundary=0;
    while i<n {
        if load8(fixed+i) {
            if !f64_is_finite(load64(values+8*i)) {return 0;}
            boundary=boundary+1;
        }
        i=i+1;
    }
    if !boundary {return 0;}
    let mark=m_mark();
    let parents=drv_zeros(n*8);let touched=drv_zeros(n*8);let constrained=drv_zeros(n*8);
    i=0;while i<n {store64(parents+8*i,i);i=i+1;}
    let t=drv_zeros(nt*DRV_TRI_BYTES);let rhs=drv_zeros(n*8);let ok=1;i=0;
    while i<nt && ok {
        let r=cells+i*56;let tri=t+i*DRV_TRI_BYTES;
        let a=load64(r);let b=load64(r+8);let c=load64(r+16);
        if a<0 || b<0 || c<0 || a>=n || b>=n || c>=n ||
           !f64_is_finite(load64(r+32)) || !f64_is_finite(load64(r+40)) || !f64_is_finite(load64(r+48)) {ok=0;}
        else {
            let root=drv_component(parents,a);
            store64(parents+8*drv_component(parents,b),root);store64(parents+8*drv_component(parents,c),root);
            store64(touched+8*a,1);store64(touched+8*b,1);store64(touched+8*c,1);
            ok=drv_triangle(tri,xy,a,b,c,load64(r+24));
            if ok {drv_source(tri,fixed,rhs,load64(r+32),load64(r+40),load64(r+48));}
        }
        i=i+1;
    }
    // A disconnected free region can otherwise return success for zero
    // current, despite the constant-potential nullspace on that island.
    i=0;
    while i<n && ok {
        if !load64(touched+8*i) {ok=0;}
        if load8(fixed+i) {store64(constrained+8*drv_component(parents,i),1);}
        i=i+1;
    }
    i=0;
    while i<n && ok {ok=load64(constrained+8*drv_component(parents,i));i=i+1;}
    let iterations=0;
    if ok {
        let csr=drv_matrix(t,nt,n,fixed,values,rhs);
        if csr {
            cad_la_zero(az,n);
            iterations=cad_la_csr_pcg(csr,rhs,az,3000,cad_f64_pow10(-10));cad_csr_free(csr);
            i=0;
            while i<nt && iterations {
                if !f64_is_finite(drv_field(t+i*DRV_TRI_BYTES,az,fields+i*16)) {iterations=0;}
                i=i+1;
            }
        }
    }
    m_reset(mark);return iterations;
}
