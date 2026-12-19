// 3D 8-node hexahedral (H8) linear elastic solid FEA with matrix-free Jacobi PCG.
// Consistent units: mm, N, MPa (N/mm^2). Single precomputed unit-cube stiffness matrix K0.
import "voxel.flex";

fn cad_sfea_node_sign(a, axis) {
    // 0:(-1,-1,-1), 1:(+1,-1,-1), 2:(+1,+1,-1), 3:(-1,+1,-1),
    // 4:(-1,-1,+1), 5:(+1,-1,+1), 6:(+1,+1,+1), 7:(-1,+1,+1)
    let v = -1;
    if axis == 0 {
        if a == 1 || a == 2 || a == 5 || a == 6 { v = 1; }
    } else if axis == 1 {
        if a == 2 || a == 3 || a == 6 || a == 7 { v = 1; }
    } else {
        if a >= 4 { v = 1; }
    }
    return f64_from_i64(v);
}

fn cad_sfea_build_D(nu, D36) {
    cad_la_zero(D36, 36);
    let one = cad_f64_one();
    let two = cad_f64_two();
    let denom = f64_mul(f64_add(one, nu), f64_sub(one, f64_mul(two, nu)));
    let c1 = f64_div(f64_sub(one, nu), denom);
    let c2 = f64_div(nu, denom);
    let c3 = f64_div(one, f64_mul(two, f64_add(one, nu)));
    // Normal stress block
    store64(D36 + (0 * 6 + 0) * 8, c1); store64(D36 + (0 * 6 + 1) * 8, c2); store64(D36 + (0 * 6 + 2) * 8, c2);
    store64(D36 + (1 * 6 + 0) * 8, c2); store64(D36 + (1 * 6 + 1) * 8, c1); store64(D36 + (1 * 6 + 2) * 8, c2);
    store64(D36 + (2 * 6 + 0) * 8, c2); store64(D36 + (2 * 6 + 1) * 8, c2); store64(D36 + (2 * 6 + 2) * 8, c1);
    // Shear block (gamma_xy, gamma_yz, gamma_xz)
    store64(D36 + (3 * 6 + 3) * 8, c3);
    store64(D36 + (4 * 6 + 4) * 8, c3);
    store64(D36 + (5 * 6 + 5) * 8, c3);
    return 1;
}

// Compute 6x24 strain-displacement matrix B at natural coord (xi, eta, zeta) for unit cube h=1.
// Physical strain for voxel edge h is (1/h) * B * u_e.
fn cad_sfea_build_B(xi, eta, zeta, B144) {
    cad_la_zero(B144, 144);
    let one = cad_f64_one();
    let qtr = cad_f64_frac(1, 4); // (1/8) * (d/dxi) * (2/h=2) = 1/4
    let a = 0;
    while a < 8 {
        let sx = cad_sfea_node_sign(a, 0);
        let sy = cad_sfea_node_sign(a, 1);
        let sz = cad_sfea_node_sign(a, 2);
        let px = f64_add(one, f64_mul(sx, xi));
        let py = f64_add(one, f64_mul(sy, eta));
        let pz = f64_add(one, f64_mul(sz, zeta));
        let nx = f64_mul(f64_mul(qtr, sx), f64_mul(py, pz));
        let ny = f64_mul(f64_mul(qtr, sy), f64_mul(px, pz));
        let nz = f64_mul(f64_mul(qtr, sz), f64_mul(px, py));
        let col = a * 3;
        store64(B144 + (0 * 24 + col + 0) * 8, nx);
        store64(B144 + (1 * 24 + col + 1) * 8, ny);
        store64(B144 + (2 * 24 + col + 2) * 8, nz);
        store64(B144 + (3 * 24 + col + 0) * 8, ny);
        store64(B144 + (3 * 24 + col + 1) * 8, nx);
        store64(B144 + (4 * 24 + col + 1) * 8, nz);
        store64(B144 + (4 * 24 + col + 2) * 8, ny);
        store64(B144 + (5 * 24 + col + 0) * 8, nz);
        store64(B144 + (5 * 24 + col + 2) * 8, nx);
        a = a + 1;
    }
    return 1;
}

// Build unit-cube H8 stiffness matrix K0 (24x24 f64) for E=1, h=1 using 2x2x2 Gauss quadrature.
// Physical element stiffness = E_e * h_mm * K0.
fn cad_sfea_build_ke(nu, ke576) {
    cad_la_zero(ke576, 576);
    let D = cad_sim_alloc(36 * 8);
    let B = cad_sim_alloc(144 * 8);
    let DB = cad_sim_alloc(144 * 8);
    cad_sfea_build_D(nu, D);
    let gp = f64_div(cad_f64_one(), f64_sqrt(f64_from_i64(3)));
    let ngp = cad_f64_neg(gp);
    let detJ = cad_f64_frac(1, 8); // (h/2)^3 = 1/8 for h=1
    let gz = 0;
    while gz < 2 {
        let zeta = ngp; if gz == 1 { zeta = gp; }
        let gy = 0;
        while gy < 2 {
            let eta = ngp; if gy == 1 { eta = gp; }
            let gx = 0;
            while gx < 2 {
                let xi = ngp; if gx == 1 { xi = gp; }
                cad_sfea_build_B(xi, eta, zeta, B);
                cad_la_matmul(D, B, DB, 6, 6, 24);
                let i = 0;
                while i < 24 {
                    let j = i;
                    while j < 24 {
                        let s = 0;
                        let k = 0;
                        while k < 6 {
                            s = f64_add(s, f64_mul(load64(B + (k * 24 + i) * 8), load64(DB + (k * 24 + j) * 8)));
                            k = k + 1;
                        }
                        let inc = f64_mul(s, detJ);
                        let p = ke576 + (i * 24 + j) * 8;
                        store64(p, f64_add(load64(p), inc));
                        j = j + 1;
                    }
                    i = i + 1;
                }
                gx = gx + 1;
            }
            gy = gy + 1;
        }
        gz = gz + 1;
    }
    // Mirror upper triangle to lower.
    let i = 0;
    while i < 24 {
        let j = i + 1;
        while j < 24 {
            store64(ke576 + (j * 24 + i) * 8, load64(ke576 + (i * 24 + j) * 8));
            j = j + 1;
        }
        i = i + 1;
    }
    cad_sim_free(D, 36 * 8);
    cad_sim_free(B, 144 * 8);
    cad_sim_free(DB, 144 * 8);
    return 1;
}

fn cad_sfea_elem_dofs(g, ix, iy, iz, d24) {
    let n0 = cad_vox_node_idx(g, ix, iy, iz);
    let n1 = cad_vox_node_idx(g, ix + 1, iy, iz);
    let n2 = cad_vox_node_idx(g, ix + 1, iy + 1, iz);
    let n3 = cad_vox_node_idx(g, ix, iy + 1, iz);
    let n4 = cad_vox_node_idx(g, ix, iy, iz + 1);
    let n5 = cad_vox_node_idx(g, ix + 1, iy, iz + 1);
    let n6 = cad_vox_node_idx(g, ix + 1, iy + 1, iz + 1);
    let n7 = cad_vox_node_idx(g, ix, iy + 1, iz + 1);
    let ns = d24;
    store64(ns + 0 * 8, n0 * 3); store64(ns + 1 * 8, n0 * 3 + 1); store64(ns + 2 * 8, n0 * 3 + 2);
    store64(ns + 3 * 8, n1 * 3); store64(ns + 4 * 8, n1 * 3 + 1); store64(ns + 5 * 8, n1 * 3 + 2);
    store64(ns + 6 * 8, n2 * 3); store64(ns + 7 * 8, n2 * 3 + 1); store64(ns + 8 * 8, n2 * 3 + 2);
    store64(ns + 9 * 8, n3 * 3); store64(ns + 10 * 8, n3 * 3 + 1); store64(ns + 11 * 8, n3 * 3 + 2);
    store64(ns + 12 * 8, n4 * 3); store64(ns + 13 * 8, n4 * 3 + 1); store64(ns + 14 * 8, n4 * 3 + 2);
    store64(ns + 15 * 8, n5 * 3); store64(ns + 16 * 8, n5 * 3 + 1); store64(ns + 17 * 8, n5 * 3 + 2);
    store64(ns + 18 * 8, n6 * 3); store64(ns + 19 * 8, n6 * 3 + 1); store64(ns + 20 * 8, n6 * 3 + 2);
    store64(ns + 21 * 8, n7 * 3); store64(ns + 22 * 8, n7 * 3 + 1); store64(ns + 23 * 8, n7 * 3 + 2);
    return 1;
}

// SIMP penalized effective stiffness factor: (E_min_ratio + (1 - E_min_ratio) * rho^pen) * E * h.
fn cad_sfea_elem_scale(rho, E_h, pen_int, e_min_ratio) {
    let rp = rho;
    let p = 1;
    while p < pen_int { rp = f64_mul(rp, rho); p = p + 1; }
    if pen_int <= 0 { rp = cad_f64_one(); }
    let blend = f64_add(e_min_ratio, f64_mul(f64_sub(cad_f64_one(), e_min_ratio), rp));
    return f64_mul(E_h, blend);
}

fn cad_sfea_matvec(g, ke, E_h, pen_int, e_min_ratio, fixed_u8, x, y, d24, lx, ly) {
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    let ndof = (nx + 1) * (ny + 1) * (nz + 1) * 3;
    cad_la_zero(y, ndof);
    let occ = load64(g + 56);
    let rho_arr = load64(g + 72);
    let iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let ix = 0;
            while ix < nx {
                let id = cad_vox_idx(g, ix, iy, iz);
                if load8(occ + id) {
                    let scale = cad_sfea_elem_scale(load64(rho_arr + id * 8), E_h, pen_int, e_min_ratio);
                    cad_sfea_elem_dofs(g, ix, iy, iz, d24);
                    let a = 0;
                    while a < 24 {
                        let gd = load64(d24 + a * 8);
                        if load8(fixed_u8 + gd) { store64(lx + a * 8, 0); }
                        else { store64(lx + a * 8, load64(x + gd * 8)); }
                        a = a + 1;
                    }
                    a = 0;
                    while a < 24 {
                        let s = 0;
                        let row = ke + a * 24 * 8;
                        let b = 0;
                        while b < 24 {
                            s = f64_add(s, f64_mul(load64(row + b * 8), load64(lx + b * 8)));
                            b = b + 1;
                        }
                        store64(ly + a * 8, f64_mul(scale, s));
                        a = a + 1;
                    }
                    a = 0;
                    while a < 24 {
                        let gd = load64(d24 + a * 8);
                        if !load8(fixed_u8 + gd) {
                            let py = y + gd * 8;
                            store64(py, f64_add(load64(py), load64(ly + a * 8)));
                        }
                        a = a + 1;
                    }
                }
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    return 1;
}

// Matrix-free Jacobi-PCG solver on voxel grid. Warm-starts from u_vec.
// Returns iteration count (>0 converged), 0 if failed. Writes compliance F^T u to out_comp_ptr if non-zero.
fn cad_sfea_solve(g, ke, E_mpa, fixed_u8, F_vec, u_vec, max_iter, tol, pen_int, e_min_ratio, out_comp_ptr) {
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    let ndof = (nx + 1) * (ny + 1) * (nz + 1) * 3;
    let E_h = f64_mul(E_mpa, load64(g + 48));
    let occ = load64(g + 56);
    let rho_arr = load64(g + 72);

    let diag = cad_sim_alloc(ndof * 8);
    let r = cad_sim_alloc(ndof * 8);
    let z = cad_sim_alloc(ndof * 8);
    let p = cad_sim_alloc(ndof * 8);
    let Ap = cad_sim_alloc(ndof * 8);
    let d24 = cad_sim_alloc(24 * 8);
    let lx = cad_sim_alloc(24 * 8);
    let ly = cad_sim_alloc(24 * 8);
    if !diag || !r || !z || !p || !Ap {
        cad_sim_free(diag, ndof * 8); cad_sim_free(r, ndof * 8);
        cad_sim_free(z, ndof * 8); cad_sim_free(p, ndof * 8); cad_sim_free(Ap, ndof * 8);
        cad_sim_free(d24, 192); cad_sim_free(lx, 192); cad_sim_free(ly, 192);
        return 0;
    }
    // Build diagonal preconditioner.
    let iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let ix = 0;
            while ix < nx {
                let id = cad_vox_idx(g, ix, iy, iz);
                if load8(occ + id) {
                    let scale = cad_sfea_elem_scale(load64(rho_arr + id * 8), E_h, pen_int, e_min_ratio);
                    cad_sfea_elem_dofs(g, ix, iy, iz, d24);
                    let a = 0;
                    while a < 24 {
                        let gd = load64(d24 + a * 8);
                        if !load8(fixed_u8 + gd) {
                            let pd = diag + gd * 8;
                            store64(pd, f64_add(load64(pd), f64_mul(scale, load64(ke + (a * 24 + a) * 8))));
                        }
                        a = a + 1;
                    }
                }
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    let bnorm2 = 0;
    let i = 0;
    while i < ndof {
        if load8(fixed_u8 + i) {
            store64(u_vec + i * 8, 0);
            store64(diag + i * 8, cad_f64_one());
        } else {
            let d = load64(diag + i * 8);
            if !f64_gt(d, cad_f64_pow10(-24)) {
                store64(diag + i * 8, cad_f64_one());
            } else {
                let fv = load64(F_vec + i * 8);
                bnorm2 = f64_add(bnorm2, f64_mul(fv, fv));
            }
        }
        i = i + 1;
    }
    let bnorm = f64_sqrt(bnorm2);
    if !f64_gt(bnorm, 0) {
        cad_la_zero(u_vec, ndof);
        if out_comp_ptr { store64(out_comp_ptr, 0); }
        cad_sim_free(diag, ndof * 8); cad_sim_free(r, ndof * 8);
        cad_sim_free(z, ndof * 8); cad_sim_free(p, ndof * 8); cad_sim_free(Ap, ndof * 8);
        cad_sim_free(d24, 192); cad_sim_free(lx, 192); cad_sim_free(ly, 192);
        return 1;
    }
    // Initial residual r = b - A*u
    cad_sfea_matvec(g, ke, E_h, pen_int, e_min_ratio, fixed_u8, u_vec, Ap, d24, lx, ly);
    i = 0;
    while i < ndof {
        if !load8(fixed_u8 + i) {
            let rv = f64_sub(load64(F_vec + i * 8), load64(Ap + i * 8));
            store64(r + i * 8, rv);
            let zv = f64_div(rv, load64(diag + i * 8));
            store64(z + i * 8, zv);
            store64(p + i * 8, zv);
        }
        i = i + 1;
    }
    let target = f64_mul(tol, bnorm);
    let rz_old = cad_la_dot(r, z, ndof);
    let it = 0;
    let conv = 0;
    if f64_le(cad_la_norm2(r, ndof), target) { conv = 1; it = 1; }
    while it < max_iter && !conv {
        cad_sfea_matvec(g, ke, E_h, pen_int, e_min_ratio, fixed_u8, p, Ap, d24, lx, ly);
        let pAp = cad_la_dot(p, Ap, ndof);
        if !f64_is_finite(pAp) || !f64_gt(cad_f64_abs(pAp), cad_f64_pow10(-30)) {
            it = max_iter;
        } else {
            let alpha = f64_div(rz_old, pAp);
            cad_la_axpy(u_vec, alpha, p, ndof);
            cad_la_axpy(r, cad_f64_neg(alpha), Ap, ndof);
            it = it + 1;
            let rnorm = cad_la_norm2(r, ndof);
            if !f64_is_finite(rnorm) {
                it = max_iter;
            } else if f64_le(rnorm, target) {
                conv = 1;
            } else {
                i = 0;
                while i < ndof {
                    if !load8(fixed_u8 + i) {
                        store64(z + i * 8, f64_div(load64(r + i * 8), load64(diag + i * 8)));
                    }
                    i = i + 1;
                }
                let rz_new = cad_la_dot(r, z, ndof);
                let beta = f64_div(rz_new, rz_old);
                i = 0;
                while i < ndof {
                    if !load8(fixed_u8 + i) {
                        store64(p + i * 8, f64_add(load64(z + i * 8), f64_mul(beta, load64(p + i * 8))));
                    }
                    i = i + 1;
                }
                rz_old = rz_new;
            }
        }
    }
    if out_comp_ptr {
        let comp = 0;
        i = 0;
        while i < ndof {
            if !load8(fixed_u8 + i) {
                comp = f64_add(comp, f64_mul(load64(F_vec + i * 8), load64(u_vec + i * 8)));
            }
            i = i + 1;
        }
        store64(out_comp_ptr, comp);
    }
    cad_sim_free(diag, ndof * 8); cad_sim_free(r, ndof * 8);
    cad_sim_free(z, ndof * 8); cad_sim_free(p, ndof * 8); cad_sim_free(Ap, ndof * 8);
    cad_sim_free(d24, 192); cad_sim_free(lx, 192); cad_sim_free(ly, 192);
    if conv { return it; }
    return 0;
}

// Compute element-center von Mises stress (MPa) and summary stats.
// out_summary (48 bytes): [max_disp_mm, max_vm_mpa, min_sf, active_voxels(i64), reserved, reserved]
fn cad_sfea_stress(g, E_mpa, nu, yield_mpa, u_vec, out_vm_per_vox, out_summary) {
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    let nnodes = (nx + 1) * (ny + 1) * (nz + 1);
    let h = load64(g + 48);
    let inv_h = f64_div(cad_f64_one(), h);
    let D = cad_sim_alloc(36 * 8);
    let B = cad_sim_alloc(144 * 8);
    let DB = cad_sim_alloc(144 * 8);
    let d24 = cad_sim_alloc(24 * 8);
    let ue = cad_sim_alloc(24 * 8);
    let sig = cad_sim_alloc(6 * 8);
    cad_sfea_build_D(nu, D);
    cad_sfea_build_B(0, 0, 0, B);
    cad_la_matmul(D, B, DB, 6, 6, 24);
    let scale = f64_mul(E_mpa, inv_h);
    let occ = load64(g + 56);
    let max_vm = 0;
    let active = 0;
    let half = cad_f64_half();
    let three = f64_from_i64(3);
    let iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let ix = 0;
            while ix < nx {
                let id = cad_vox_idx(g, ix, iy, iz);
                if load8(occ + id) {
                    active = active + 1;
                    cad_sfea_elem_dofs(g, ix, iy, iz, d24);
                    let a = 0;
                    while a < 24 { store64(ue + a * 8, load64(u_vec + load64(d24 + a * 8) * 8)); a = a + 1; }
                    cad_la_matvec(DB, ue, sig, 6, 24);
                    let sx = f64_mul(scale, load64(sig + 0));
                    let sy = f64_mul(scale, load64(sig + 8));
                    let sz = f64_mul(scale, load64(sig + 16));
                    let txy = f64_mul(scale, load64(sig + 24));
                    let tyz = f64_mul(scale, load64(sig + 32));
                    let txz = f64_mul(scale, load64(sig + 40));
                    let d1 = f64_sub(sx, sy); let d2 = f64_sub(sy, sz); let d3 = f64_sub(sz, sx);
                    let norm_part = f64_mul(half, f64_add(f64_add(f64_mul(d1, d1), f64_mul(d2, d2)), f64_mul(d3, d3)));
                    let sh_part = f64_mul(three, f64_add(f64_add(f64_mul(txy, txy), f64_mul(tyz, tyz)), f64_mul(txz, txz)));
                    let vm = f64_sqrt(f64_add(norm_part, sh_part));
                    if out_vm_per_vox { store64(out_vm_per_vox + id * 8, vm); }
                    if f64_gt(vm, max_vm) { max_vm = vm; }
                } else if out_vm_per_vox {
                    store64(out_vm_per_vox + id * 8, 0);
                }
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    let max_disp = 0;
    let i = 0;
    while i < nnodes {
        let ux = load64(u_vec + (i * 3 + 0) * 8);
        let uy = load64(u_vec + (i * 3 + 1) * 8);
        let uz = load64(u_vec + (i * 3 + 2) * 8);
        let um = f64_sqrt(f64_add(f64_add(f64_mul(ux, ux), f64_mul(uy, uy)), f64_mul(uz, uz)));
        if f64_gt(um, max_disp) { max_disp = um; }
        i = i + 1;
    }
    let min_sf = f64_from_i64(999);
    if f64_gt(max_vm, cad_f64_pow10(-6)) && f64_gt(yield_mpa, 0) {
        min_sf = cad_f64_min(f64_div(yield_mpa, max_vm), f64_from_i64(999));
    }
    store64(out_summary + 0, max_disp);
    store64(out_summary + 8, max_vm);
    store64(out_summary + 16, min_sf);
    store64(out_summary + 24, active);
    cad_sim_free(D, 36 * 8); cad_sim_free(B, 144 * 8); cad_sim_free(DB, 144 * 8);
    cad_sim_free(d24, 192); cad_sim_free(ue, 192); cad_sim_free(sig, 48);
    return 1;
}

// Helper: mark node DOFs fixed (mask bits 0..2) for nodes adjacent to voxels carrying role_bit (e.g. 2=support).
fn cad_sfea_bcs_from_roles(g, fixed_u8, F_vec, load_fx, load_fy, load_fz) {
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    let role = load64(g + 64);
    let load_count = 0;
    let iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let ix = 0;
            while ix < nx {
                let r = load8(role + cad_vox_idx(g, ix, iy, iz));
                if r & 4 { load_count = load_count + 1; }
                if r & 2 {
                    let d24 = cad_sim_alloc(192);
                    cad_sfea_elem_dofs(g, ix, iy, iz, d24);
                    let a = 0;
                    while a < 24 { store8(fixed_u8 + load64(d24 + a * 8), 1); a = a + 1; }
                    cad_sim_free(d24, 192);
                }
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    if load_count > 0 {
        let w = f64_div(cad_f64_one(), f64_mul(f64_from_i64(load_count), f64_from_i64(8)));
        let dfx = f64_mul(load_fx, w);
        let dfy = f64_mul(load_fy, w);
        let dfz = f64_mul(load_fz, w);
        let d24 = cad_sim_alloc(192);
        iz = 0;
        while iz < nz {
            let iy = 0;
            while iy < ny {
                let ix = 0;
                while ix < nx {
                    if load8(role + cad_vox_idx(g, ix, iy, iz)) & 4 {
                        cad_sfea_elem_dofs(g, ix, iy, iz, d24);
                        let a = 0;
                        while a < 8 {
                            let gx = load64(d24 + a * 3 * 8);
                            let gy = load64(d24 + (a * 3 + 1) * 8);
                            let gz = load64(d24 + (a * 3 + 2) * 8);
                            store64(F_vec + gx * 8, f64_add(load64(F_vec + gx * 8), dfx));
                            store64(F_vec + gy * 8, f64_add(load64(F_vec + gy * 8), dfy));
                            store64(F_vec + gz * 8, f64_add(load64(F_vec + gz * 8), dfz));
                            a = a + 1;
                        }
                    }
                    ix = ix + 1;
                }
                iy = iy + 1;
            }
            iz = iz + 1;
        }
        cad_sim_free(d24, 192);
    }
    return load_count;
}
