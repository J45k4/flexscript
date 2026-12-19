// 3D SIMP Topology Optimization using matrix-free PCG H8 solid FEA,
// cone sensitivity filtering, and Optimality Criteria (OC) bisection updates.
import "solid-fea.flex";

// out_res (48 bytes):
//   +0   converged (i64)
//   +8   initial_compliance (f64)
//   +16  final_compliance (f64)
//   +24  initial_vol_frac (f64)
//   +32  final_vol_frac (f64)
//   +40  iterations (i64)
fn cad_topo_run(g, E_mpa, nu, fixed_u8, F_vec, vol_frac, r_min_cells, max_iter, out_res) {
    let z = 0;
    while z < 48 { store64(out_res + z, 0); z = z + 8; }
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    let ncells = load64(g + 80);
    let ndof = (nx + 1) * (ny + 1) * (nz + 1) * 3;
    let occ = load64(g + 56);
    let role = load64(g + 64);
    let rho = load64(g + 72);
    if max_iter < 1 { max_iter = 20; }
    let active_total = 0;
    let keep_total = 0;
    let i = 0;
    while i < ncells {
        if load8(occ + i) {
            active_total = active_total + 1;
            if load8(role + i) & 1 {
                store64(rho + i * 8, cad_f64_one());
                keep_total = keep_total + 1;
            } else {
                store64(rho + i * 8, vol_frac);
            }
        } else {
            store64(rho + i * 8, 0);
        }
        i = i + 1;
    }
    if active_total <= 0 { return 0; }
    let target_sum = f64_mul(vol_frac, f64_from_i64(active_total));
    if f64_lt(target_sum, f64_from_i64(keep_total)) {
        target_sum = f64_from_i64(keep_total);
    }

    let ke = cad_sim_alloc(576 * 8);
    let u = cad_sim_alloc(ndof * 8);
    let dc = cad_sim_alloc(ncells * 8);
    let dcn = cad_sim_alloc(ncells * 8);
    let rho_new = cad_sim_alloc(ncells * 8);
    let d24 = cad_sim_alloc(24 * 8);
    let ue = cad_sim_alloc(24 * 8);
    let comp_ptr = cad_sim_alloc(8);
    cad_sfea_build_ke(nu, ke);

    let E_h = f64_mul(E_mpa, load64(g + 48));
    let emin = cad_f64_pow10(-6);
    let one_m_emin = f64_sub(cad_f64_one(), emin);
    let neg3 = f64_from_i64(-3);
    let rho_min = cad_f64_frac(1, 1000);
    let move = cad_f64_frac(2, 10);
    let r_int = f64_to_i64_trunc(r_min_cells) + 1;
    let init_comp = 0; let final_comp = 0;
    let final_vf = vol_frac;
    let ok = 1;
    let it = 0;
    let done = 0;
    while it < max_iter && !done {
        let pcg = cad_sfea_solve(g, ke, E_mpa, fixed_u8, F_vec, u, 800, cad_f64_pow10(-4), 3, emin, comp_ptr);
        if pcg <= 0 {
            ok = 0;
            done = 1;
        } else {
            let comp = load64(comp_ptr);
            if it == 0 { init_comp = comp; }
            final_comp = comp;
            // Element strain energy sensitivity dc[e] = -3 * rho^2 * (1 - emin) * E_h * (u_e^T K0 u_e).
            let iz = 0;
            while iz < nz {
                let iy = 0;
                while iy < ny {
                    let ix = 0;
                    while ix < nx {
                        let id = cad_vox_idx(g, ix, iy, iz);
                        if load8(occ + id) {
                            cad_sfea_elem_dofs(g, ix, iy, iz, d24);
                            let a = 0;
                            while a < 24 { store64(ue + a * 8, load64(u + load64(d24 + a * 8) * 8)); a = a + 1; }
                            let uku = 0;
                            a = 0;
                            while a < 24 {
                                let s = 0;
                                let row = ke + a * 24 * 8;
                                let b = 0;
                                while b < 24 { s = f64_add(s, f64_mul(load64(row + b * 8), load64(ue + b * 8))); b = b + 1; }
                                uku = f64_add(uku, f64_mul(load64(ue + a * 8), s));
                                a = a + 1;
                            }
                            let re = load64(rho + id * 8);
                            let sens = f64_mul(f64_mul(f64_mul(neg3, f64_mul(re, re)), one_m_emin), f64_mul(E_h, uku));
                            store64(dc + id * 8, sens);
                        } else {
                            store64(dc + id * 8, 0);
                        }
                        ix = ix + 1;
                    }
                    iy = iy + 1;
                }
                iz = iz + 1;
            }
            // Mesh-independence cone sensitivity filter.
            iz = 0;
            while iz < nz {
                let iy = 0;
                while iy < ny {
                    let ix = 0;
                    while ix < nx {
                        let id = cad_vox_idx(g, ix, iy, iz);
                        if load8(occ + id) {
                            let wsum = 0; let num = 0;
                            let kz0 = iz - r_int; if kz0 < 0 { kz0 = 0; }
                            let kz1 = iz + r_int; if kz1 >= nz { kz1 = nz - 1; }
                            let ky0 = iy - r_int; if ky0 < 0 { ky0 = 0; }
                            let ky1 = iy + r_int; if ky1 >= ny { ky1 = ny - 1; }
                            let kx0 = ix - r_int; if kx0 < 0 { kx0 = 0; }
                            let kx1 = ix + r_int; if kx1 >= nx { kx1 = nx - 1; }
                            let kz = kz0;
                            while kz <= kz1 {
                                let dz = f64_from_i64(kz - iz);
                                let ky = ky0;
                                while ky <= ky1 {
                                    let dy = f64_from_i64(ky - iy);
                                    let kx = kx0;
                                    while kx <= kx1 {
                                        let jid = cad_vox_idx(g, kx, ky, kz);
                                        if load8(occ + jid) {
                                            let dx = f64_from_i64(kx - ix);
                                            let dist = f64_sqrt(f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz)));
                                            let w = f64_sub(r_min_cells, dist);
                                            if f64_gt(w, 0) {
                                                wsum = f64_add(wsum, w);
                                                num = f64_add(num, f64_mul(w, f64_mul(load64(rho + jid * 8), load64(dc + jid * 8))));
                                            }
                                        }
                                        kx = kx + 1;
                                    }
                                    ky = ky + 1;
                                }
                                kz = kz + 1;
                            }
                            let re = cad_f64_max(rho_min, load64(rho + id * 8));
                            if f64_gt(wsum, 0) { store64(dcn + id * 8, f64_div(num, f64_mul(re, wsum))); }
                            else { store64(dcn + id * 8, load64(dc + id * 8)); }
                        }
                        ix = ix + 1;
                    }
                    iy = iy + 1;
                }
                iz = iz + 1;
            }
            // Optimality Criteria bisection on Lagrange multiplier lmid.
            let l1 = 0; let l2 = cad_f64_pow10(9);
            let bi = 0;
            let vol_sum = 0;
            while bi < 42 {
                let lmid = f64_mul(cad_f64_half(), f64_add(l1, l2));
                if !f64_gt(lmid, cad_f64_pow10(-15)) { lmid = cad_f64_pow10(-15); }
                vol_sum = 0;
                i = 0;
                while i < ncells {
                    if load8(occ + i) {
                        if load8(role + i) & 1 {
                            store64(rho_new + i * 8, cad_f64_one());
                            vol_sum = f64_add(vol_sum, cad_f64_one());
                        } else {
                            let re = load64(rho + i * 8);
                            let sens_pos = f64_div(cad_f64_neg(load64(dcn + i * 8)), lmid);
                            if f64_lt(sens_pos, 0) { sens_pos = 0; }
                            let cand = f64_mul(re, f64_sqrt(sens_pos));
                            let lo = cad_f64_max(rho_min, f64_sub(re, move));
                            let hi = cad_f64_min(cad_f64_one(), f64_add(re, move));
                            let rv = cad_f64_clamp(cand, lo, hi);
                            store64(rho_new + i * 8, rv);
                            vol_sum = f64_add(vol_sum, rv);
                        }
                    }
                    i = i + 1;
                }
                if f64_gt(vol_sum, target_sum) { l1 = lmid; }
                else { l2 = lmid; }
                bi = bi + 1;
            }
            let max_chg = 0;
            i = 0;
            while i < ncells {
                if load8(occ + i) {
                    let chg = cad_f64_abs(f64_sub(load64(rho_new + i * 8), load64(rho + i * 8)));
                    if f64_gt(chg, max_chg) { max_chg = chg; }
                    store64(rho + i * 8, load64(rho_new + i * 8));
                }
                i = i + 1;
            }
            final_vf = f64_div(vol_sum, f64_from_i64(active_total));
            if it >= 8 && f64_lt(max_chg, cad_f64_frac(1, 100)) { done = 1; }
        }
        it = it + 1;
    }

    store64(out_res + 0, ok);
    store64(out_res + 8, init_comp);
    store64(out_res + 16, final_comp);
    store64(out_res + 24, vol_frac);
    store64(out_res + 32, final_vf);
    store64(out_res + 40, it);

    cad_sim_free(ke, 576 * 8);
    cad_sim_free(u, ndof * 8);
    cad_sim_free(dc, ncells * 8);
    cad_sim_free(dcn, ncells * 8);
    cad_sim_free(rho_new, ncells * 8);
    cad_sim_free(d24, 192);
    cad_sim_free(ue, 192);
    cad_sim_free(comp_ptr, 8);
    return ok;
}
