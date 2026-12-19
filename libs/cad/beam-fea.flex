// 3D 6-DOF Euler-Bernoulli / Timoshenko Spaceframe Beam FEA.
// Internal consistent units: mm, N, MPa (N/mm^2), N*mm, radians.
import "linalg.flex";
import "section-props.flex";
import "mass.flex";

// Model struct (128 bytes):
//   +0   nnodes, +8 max_nodes
//   +16  nelems, +24 max_elems
//   +32  node_xyz (3*max_nodes*8 f64 mm)
//   +40  node_fix (max_nodes*8 i64 bitmask: bits 0..5 = ux,uy,uz,rx,ry,rz)
//   +48  node_load (6*max_nodes*8 f64 N / N*mm)
//   +56  elems (max_elems * 128 bytes)
// Element struct (128 bytes):
//   +0   n0 (i64), +8 n1 (i64)
//   +16  E_mpa, +24 G_mpa, +32 A_mm2, +40 Iy_mm4, +48 Iz_mm4, +56 J_mm4
//   +64  ky_shear (0 = Euler-Bernoulli), +72 kz_shear
//   +80  yield_mpa, +88 rho_kg_m3
//   +96  cy_mm (half width in local y), +104 cz_mm (half height in local z)
//   +112 K_buckle (default 1.0), +120 group_id (i64)

fn cad_beam_model_new(max_nodes, max_elems) {
    if max_nodes < 2 { max_nodes = 2; }
    if max_elems < 1 { max_elems = 1; }
    let m = cad_sim_alloc(128);
    if !m { return 0; }
    let xyz = cad_sim_alloc(max_nodes * 24);
    let fix = cad_sim_alloc(max_nodes * 8);
    let loads = cad_sim_alloc(max_nodes * 48);
    let elems = cad_sim_alloc(max_elems * 128);
    if !xyz || !fix || !loads || !elems {
        cad_sim_free(xyz, max_nodes * 24);
        cad_sim_free(fix, max_nodes * 8);
        cad_sim_free(loads, max_nodes * 48);
        cad_sim_free(elems, max_elems * 128);
        cad_sim_free(m, 128);
        return 0;
    }
    store64(m + 0, 0); store64(m + 8, max_nodes);
    store64(m + 16, 0); store64(m + 24, max_elems);
    store64(m + 32, xyz); store64(m + 40, fix);
    store64(m + 48, loads); store64(m + 56, elems);
    return m;
}

fn cad_beam_model_free(m) {
    if !m { return 0; }
    let mn = load64(m + 8);
    let me = load64(m + 24);
    cad_sim_free(load64(m + 32), mn * 24);
    cad_sim_free(load64(m + 40), mn * 8);
    cad_sim_free(load64(m + 48), mn * 48);
    cad_sim_free(load64(m + 56), me * 128);
    cad_sim_free(m, 128);
    return 0;
}

fn cad_beam_add_node(m, x, y, z) {
    let n = load64(m);
    if n >= load64(m + 8) { return -1; }
    let p = load64(m + 32) + n * 24;
    store64(p + 0, x); store64(p + 8, y); store64(p + 16, z);
    store64(m, n + 1);
    return n;
}

fn cad_beam_set_fix(m, node_id, mask) {
    if node_id < 0 || node_id >= load64(m) { return 0; }
    store64(load64(m + 40) + node_id * 8, mask);
    return 1;
}

fn cad_beam_clear_loads(m) {
    let nn = load64(m);
    cad_la_zero(load64(m + 48), nn * 6);
    return 1;
}

fn cad_beam_add_load(m, node_id, dof, val) {
    if node_id < 0 || node_id >= load64(m) || dof < 0 || dof >= 6 { return 0; }
    let p = load64(m + 48) + (node_id * 6 + dof) * 8;
    store64(p, f64_add(load64(p), val));
    return 1;
}

fn cad_beam_add_elem(m, n0, n1, E_mpa, G_mpa, sec_props, yield_mpa, rho_kg_m3, group_id) {
    let ne = load64(m + 16);
    if ne >= load64(m + 24) || n0 < 0 || n1 < 0 || n0 == n1 { return -1; }
    let e = load64(m + 56) + ne * 128;
    store64(e + 0, n0); store64(e + 8, n1);
    store64(e + 16, E_mpa); store64(e + 24, G_mpa);
    store64(e + 32, load64(sec_props + 0));   // A
    // Map section Y (vertical height) bending -> local Iyy (bending about z uses Izz/Iz).
    // Standard: Ixx in section-props is bending about horizontal axis -> beam Iy (w, ry) and Iyy -> beam Iz (v, rz).
    store64(e + 40, load64(sec_props + 24));  // Iy
    store64(e + 48, load64(sec_props + 32));  // Iz
    store64(e + 56, load64(sec_props + 88));  // J
    store64(e + 64, 0); store64(e + 72, 0);   // Euler-Bernoulli default
    store64(e + 80, yield_mpa); store64(e + 88, rho_kg_m3);
    let cy = cad_f64_max(cad_f64_abs(f64_sub(load64(sec_props + 120), load64(sec_props + 8))),
                         cad_f64_abs(f64_sub(load64(sec_props + 8), load64(sec_props + 112))));
    let cz = cad_f64_max(cad_f64_abs(f64_sub(load64(sec_props + 136), load64(sec_props + 16))),
                         cad_f64_abs(f64_sub(load64(sec_props + 16), load64(sec_props + 128))));
    store64(e + 96, cy); store64(e + 104, cz);
    store64(e + 112, cad_f64_one());
    store64(e + 120, group_id);
    store64(m + 16, ne + 1);
    return ne;
}

fn cad_beam_update_elem_section(m, elem_id, sec_props) {
    if elem_id < 0 || elem_id >= load64(m + 16) { return 0; }
    let e = load64(m + 56) + elem_id * 128;
    store64(e + 32, load64(sec_props + 0));
    store64(e + 40, load64(sec_props + 24));
    store64(e + 48, load64(sec_props + 32));
    store64(e + 56, load64(sec_props + 88));
    let cy = cad_f64_max(cad_f64_abs(f64_sub(load64(sec_props + 120), load64(sec_props + 8))),
                         cad_f64_abs(f64_sub(load64(sec_props + 8), load64(sec_props + 112))));
    let cz = cad_f64_max(cad_f64_abs(f64_sub(load64(sec_props + 136), load64(sec_props + 16))),
                         cad_f64_abs(f64_sub(load64(sec_props + 16), load64(sec_props + 128))));
    store64(e + 96, cy); store64(e + 104, cz);
    return 1;
}

// Compute element length L (mm) and orthonormal 3x3 direction cosine matrix R (rows = ex, ey, ez).
fn cad_beam_frame(m, e, R9) {
    let xyz = load64(m + 32);
    let p0 = xyz + load64(e + 0) * 24;
    let p1 = xyz + load64(e + 8) * 24;
    let dx = f64_sub(load64(p1), load64(p0));
    let dy = f64_sub(load64(p1 + 8), load64(p0 + 8));
    let dz = f64_sub(load64(p1 + 16), load64(p0 + 16));
    let L = f64_sqrt(f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz)));
    if !f64_gt(L, cad_f64_pow10(-6)) { return 0; }
    let ex = f64_div(dx, L); let ey = f64_div(dy, L); let ez = f64_div(dz, L);
    // Reference vector: (0,0,1) unless beam is nearly vertical.
    let rx = 0; let ry = 0; let rz = cad_f64_one();
    if f64_gt(cad_f64_abs(ez), cad_f64_frac(99, 100)) {
        rx = 0; ry = cad_f64_one(); rz = 0;
    }
    // local y = normalize(ref x ex)
    let yx = f64_sub(f64_mul(ry, ez), f64_mul(rz, ey));
    let yy = f64_sub(f64_mul(rz, ex), f64_mul(rx, ez));
    let yz = f64_sub(f64_mul(rx, ey), f64_mul(ry, ex));
    let ly = f64_sqrt(f64_add(f64_add(f64_mul(yx, yx), f64_mul(yy, yy)), f64_mul(yz, yz)));
    yx = f64_div(yx, ly); yy = f64_div(yy, ly); yz = f64_div(yz, ly);
    // local z = ex x local y
    let zx = f64_sub(f64_mul(ey, yz), f64_mul(ez, yy));
    let zy = f64_sub(f64_mul(ez, yx), f64_mul(ex, yz));
    let zz = f64_sub(f64_mul(ex, yy), f64_mul(ey, yx));
    store64(R9 + 0, ex); store64(R9 + 8, ey); store64(R9 + 16, ez);
    store64(R9 + 24, yx); store64(R9 + 32, yy); store64(R9 + 40, yz);
    store64(R9 + 48, zx); store64(R9 + 56, zy); store64(R9 + 64, zz);
    return L;
}

fn cad_beam_kset(k, r, c, v) {
    store64(k + (r * 12 + c) * 8, v);
    store64(k + (c * 12 + r) * 8, v);
    return 0;
}

// Exact 12x12 local stiffness matrix (Euler-Bernoulli, optional Timoshenko shear ky/kz).
// Local DOF order: [u0, v0, w0, rx0, ry0, rz0, u1, v1, w1, rx1, ry1, rz1].
fn cad_beam_local_k(e, L, k12) {
    cad_la_zero(k12, 144);
    let E = load64(e + 16); let G = load64(e + 24);
    let A = load64(e + 32); let Iy = load64(e + 40);
    let Iz = load64(e + 48); let J = load64(e + 56);
    let ky = load64(e + 64); let kz = load64(e + 72);
    let L2 = f64_mul(L, L); let L3 = f64_mul(L2, L);
    let d2 = cad_f64_two(); let d4 = f64_from_i64(4);
    let d6 = f64_from_i64(6); let d12 = f64_from_i64(12);
    // Axial
    let ea = f64_div(f64_mul(E, A), L);
    cad_beam_kset(k12, 0, 0, ea); cad_beam_kset(k12, 6, 6, ea);
    cad_beam_kset(k12, 0, 6, cad_f64_neg(ea));
    // Torsion
    let gj = f64_div(f64_mul(G, J), L);
    cad_beam_kset(k12, 3, 3, gj); cad_beam_kset(k12, 9, 9, gj);
    cad_beam_kset(k12, 3, 9, cad_f64_neg(gj));
    // Bending in local x-y plane (v, rz) -> uses Iz
    let phi_y = 0;
    if f64_gt(ky, 0) && f64_gt(G, 0) && f64_gt(A, 0) {
        phi_y = f64_div(f64_mul(d12, f64_mul(E, Iz)), f64_mul(f64_mul(ky, G), f64_mul(A, L2)));
    }
    let den_y = f64_add(cad_f64_one(), phi_y);
    let eiz = f64_mul(E, Iz);
    let cy1 = f64_div(f64_mul(d12, eiz), f64_mul(L3, den_y));
    let cy2 = f64_div(f64_mul(d6, eiz), f64_mul(L2, den_y));
    let cy3 = f64_div(f64_mul(f64_add(d4, phi_y), eiz), f64_mul(L, den_y));
    let cy4 = f64_div(f64_mul(f64_sub(d2, phi_y), eiz), f64_mul(L, den_y));
    cad_beam_kset(k12, 1, 1, cy1); cad_beam_kset(k12, 7, 7, cy1);
    cad_beam_kset(k12, 1, 7, cad_f64_neg(cy1));
    cad_beam_kset(k12, 1, 5, cy2); cad_beam_kset(k12, 1, 11, cy2);
    cad_beam_kset(k12, 5, 7, cad_f64_neg(cy2)); cad_beam_kset(k12, 7, 11, cad_f64_neg(cy2));
    cad_beam_kset(k12, 5, 5, cy3); cad_beam_kset(k12, 11, 11, cy3);
    cad_beam_kset(k12, 5, 11, cy4);
    // Bending in local x-z plane (w, ry) -> uses Iy (right-hand rule: +w slope = -ry)
    let phi_z = 0;
    if f64_gt(kz, 0) && f64_gt(G, 0) && f64_gt(A, 0) {
        phi_z = f64_div(f64_mul(d12, f64_mul(E, Iy)), f64_mul(f64_mul(kz, G), f64_mul(A, L2)));
    }
    let den_z = f64_add(cad_f64_one(), phi_z);
    let eiy = f64_mul(E, Iy);
    let cz1 = f64_div(f64_mul(d12, eiy), f64_mul(L3, den_z));
    let cz2 = f64_div(f64_mul(d6, eiy), f64_mul(L2, den_z));
    let cz3 = f64_div(f64_mul(f64_add(d4, phi_z), eiy), f64_mul(L, den_z));
    let cz4 = f64_div(f64_mul(f64_sub(d2, phi_z), eiy), f64_mul(L, den_z));
    cad_beam_kset(k12, 2, 2, cz1); cad_beam_kset(k12, 8, 8, cz1);
    cad_beam_kset(k12, 2, 8, cad_f64_neg(cz1));
    cad_beam_kset(k12, 2, 4, cad_f64_neg(cz2)); cad_beam_kset(k12, 2, 10, cad_f64_neg(cz2));
    cad_beam_kset(k12, 4, 8, cz2); cad_beam_kset(k12, 8, 10, cz2);
    cad_beam_kset(k12, 4, 4, cz3); cad_beam_kset(k12, 10, 10, cz3);
    cad_beam_kset(k12, 4, 10, cz4);
    return 1;
}

fn cad_beam_build_T(R9, T12) {
    cad_la_zero(T12, 144);
    let b = 0;
    while b < 4 {
        let off = b * 3;
        let r = 0;
        while r < 3 {
            let c = 0;
            while c < 3 {
                store64(T12 + ((off + r) * 12 + (off + c)) * 8, load64(R9 + (r * 3 + c) * 8));
                c = c + 1;
            }
            r = r + 1;
        }
        b = b + 1;
    }
    return 1;
}

fn cad_beam_total_mass(m) {
    let ne = load64(m + 16);
    let elems = load64(m + 56);
    let R9 = cad_sim_alloc(72);
    let scale = cad_f64_pow10(-9);
    let total = 0;
    let i = 0;
    while i < ne {
        let e = elems + i * 128;
        let L = cad_beam_frame(m, e, R9);
        if f64_gt(L, 0) {
            total = f64_add(total, f64_mul(f64_mul(load64(e + 32), L), f64_mul(load64(e + 88), scale)));
        }
        i = i + 1;
    }
    cad_sim_free(R9, 72);
    return total;
}

// Add lumped gravity loads (gx, gy, gz in m/s^2, e.g. gz = -9.80665).
fn cad_beam_add_gravity(m, gx, gy, gz) {
    let ne = load64(m + 16);
    let elems = load64(m + 56);
    let R9 = cad_sim_alloc(72);
    let half_scale = f64_mul(cad_f64_half(), cad_f64_pow10(-9));
    let i = 0;
    while i < ne {
        let e = elems + i * 128;
        let L = cad_beam_frame(m, e, R9);
        let mass_kg = f64_mul(f64_mul(load64(e + 32), L), f64_mul(load64(e + 88), cad_f64_pow10(-9)));
        let half_m = f64_mul(mass_kg, cad_f64_half());
        let n0 = load64(e + 0); let n1 = load64(e + 8);
        cad_beam_add_load(m, n0, 0, f64_mul(half_m, gx));
        cad_beam_add_load(m, n0, 1, f64_mul(half_m, gy));
        cad_beam_add_load(m, n0, 2, f64_mul(half_m, gz));
        cad_beam_add_load(m, n1, 0, f64_mul(half_m, gx));
        cad_beam_add_load(m, n1, 1, f64_mul(half_m, gy));
        cad_beam_add_load(m, n1, 2, f64_mul(half_m, gz));
        i = i + 1;
    }
    cad_sim_free(R9, 72);
    let _unused = half_scale;
    return 1;
}

// Solve 3D spaceframe linear statics.
// out_res (88 bytes):
//   +0   converged (i64: 1 or 0)
//   +8   total_mass_kg (f64)
//   +16  max_disp_mm (f64)
//   +24  max_vm_mpa (f64)
//   +32  min_sf (f64)
//   +40  min_buckling (f64)
//   +48  compliance_Nmm (f64)
//   +56  u_full_ptr (6*nnodes f64, caller frees if non-zero)
//   +64  elem_res_ptr (nelems * 80 bytes: [N, Vy, Vz, T, My_max, Mz_max, sigma_vm, sf, lambda_b, strain_energy], caller frees)
//   +72  reactions_ptr (6*nnodes f64, caller frees)
//   +80  nnodes (i64)
fn cad_beam_solve(m, out_res) {
    let z = 0;
    while z < 88 { store64(out_res + z, 0); z = z + 8; }
    let nn = load64(m);
    let ne = load64(m + 16);
    if nn < 2 || ne < 1 { return 0; }
    let ndof = nn * 6;
    let dof_map = cad_sim_alloc(ndof * 8);
    let fix = load64(m + 40);
    let nfree = 0;
    let i = 0;
    while i < nn {
        let mask = load64(fix + i * 8);
        let d = 0;
        while d < 6 {
            if (mask & (1 << d)) == 0 {
                store64(dof_map + (i * 6 + d) * 8, nfree);
                nfree = nfree + 1;
            } else {
                store64(dof_map + (i * 6 + d) * 8, -1);
            }
            d = d + 1;
        }
        i = i + 1;
    }
    if nfree <= 0 {
        cad_sim_free(dof_map, ndof * 8);
        return 0;
    }
    let use_dense = nfree <= 360;
    let K_dense = 0;
    let coo = 0;
    if use_dense {
        K_dense = cad_sim_alloc(nfree * nfree * 8);
        if !K_dense { cad_sim_free(dof_map, ndof * 8); return 0; }
    } else {
        coo = cad_coo_new(ne * 144 + 16);
        if !coo { cad_sim_free(dof_map, ndof * 8); return 0; }
    }
    let F_red = cad_sim_alloc(nfree * 8);
    let u_red = cad_sim_alloc(nfree * 8);
    let u_full = cad_sim_alloc(ndof * 8);
    let reactions = cad_sim_alloc(ndof * 8);
    let elem_res = cad_sim_alloc(ne * 80);
    let R9 = cad_sim_alloc(72);
    let T12 = cad_sim_alloc(144 * 8);
    let k12 = cad_sim_alloc(144 * 8);
    let kg12 = cad_sim_alloc(144 * 8);
    let gidx = cad_sim_alloc(12 * 8);
    let loads = load64(m + 48);
    i = 0;
    while i < ndof {
        let fidx = load64(dof_map + i * 8);
        if fidx >= 0 { store64(F_red + fidx * 8, load64(loads + i * 8)); }
        store64(reactions + i * 8, cad_f64_neg(load64(loads + i * 8)));
        i = i + 1;
    }
    // Assemble global stiffness matrix.
    let elems = load64(m + 56);
    let eidx = 0;
    let ok = 1;
    while eidx < ne && ok {
        let e = elems + eidx * 128;
        let L = cad_beam_frame(m, e, R9);
        if !f64_gt(L, 0) { ok = 0; }
        else {
            cad_beam_local_k(e, L, k12);
            cad_beam_build_T(R9, T12);
            cad_la_bt_a_b(T12, k12, kg12, 12);
            let n0 = load64(e + 0); let n1 = load64(e + 8);
            let d = 0;
            while d < 6 {
                store64(gidx + d * 8, n0 * 6 + d);
                store64(gidx + (d + 6) * 8, n1 * 6 + d);
                d = d + 1;
            }
            let r = 0;
            while r < 12 {
                let gr = load64(gidx + r * 8);
                let fr = load64(dof_map + gr * 8);
                if fr >= 0 {
                    let c = 0;
                    while c < 12 {
                        let gc = load64(gidx + c * 8);
                        let fc = load64(dof_map + gc * 8);
                        if fc >= 0 {
                            let val = load64(kg12 + (r * 12 + c) * 8);
                            if use_dense {
                                let p = K_dense + (fr * nfree + fc) * 8;
                                store64(p, f64_add(load64(p), val));
                            } else {
                                cad_coo_add(coo, fr, fc, val);
                            }
                        }
                        c = c + 1;
                    }
                }
                r = r + 1;
            }
        }
        eidx = eidx + 1;
    }
    if ok {
        if use_dense {
            ok = cad_la_cholesky_solve(K_dense, F_red, u_red, nfree);
            if !ok { ok = cad_la_lu_solve(K_dense, F_red, u_red, nfree); }
        } else {
            let csr = cad_coo_to_csr(coo, nfree);
            if !csr { ok = 0; }
            else {
                ok = cad_la_csr_pcg(csr, F_red, u_red, 4000, cad_f64_pow10(-9)) > 0;
                cad_csr_free(csr);
            }
        }
    }
    let total_mass = cad_beam_total_mass(m);
    let max_disp = 0;
    let max_vm = 0;
    let min_sf = f64_from_i64(999);
    let min_buck = f64_from_i64(999);
    let compliance = 0;
    if ok {
        i = 0;
        while i < ndof {
            let fidx = load64(dof_map + i * 8);
            if fidx >= 0 {
                store64(u_full + i * 8, load64(u_red + fidx * 8));
                compliance = f64_add(compliance, f64_mul(load64(loads + i * 8), load64(u_red + fidx * 8)));
            }
            i = i + 1;
        }
        i = 0;
        while i < nn {
            let ux = load64(u_full + (i * 6 + 0) * 8);
            let uy = load64(u_full + (i * 6 + 1) * 8);
            let uz = load64(u_full + (i * 6 + 2) * 8);
            let umag = f64_sqrt(f64_add(f64_add(f64_mul(ux, ux), f64_mul(uy, uy)), f64_mul(uz, uz)));
            if f64_gt(umag, max_disp) { max_disp = umag; }
            i = i + 1;
        }
        // Element forces, stresses, buckling, strain energy, and nodal reactions.
        let ug = cad_sim_alloc(12 * 8);
        let ul = cad_sim_alloc(12 * 8);
        let fl = cad_sim_alloc(12 * 8);
        let fg = cad_sim_alloc(12 * 8);
        let pi2 = f64_mul(cad_f64_pi(), cad_f64_pi());
        let eps_small = cad_f64_pow10(-6);
        eidx = 0;
        while eidx < ne {
            let e = elems + eidx * 128;
            let L = cad_beam_frame(m, e, R9);
            cad_beam_local_k(e, L, k12);
            cad_beam_build_T(R9, T12);
            cad_la_bt_a_b(T12, k12, kg12, 12);
            let n0 = load64(e + 0); let n1 = load64(e + 8);
            let d = 0;
            while d < 6 {
                store64(ug + d * 8, load64(u_full + (n0 * 6 + d) * 8));
                store64(ug + (d + 6) * 8, load64(u_full + (n1 * 6 + d) * 8));
                store64(gidx + d * 8, n0 * 6 + d);
                store64(gidx + (d + 6) * 8, n1 * 6 + d);
                d = d + 1;
            }
            cad_la_matvec(T12, ug, ul, 12, 12);
            cad_la_matvec(k12, ul, fl, 12, 12);
            cad_la_matvec(kg12, ug, fg, 12, 12);
            d = 0;
            while d < 12 {
                let gd = load64(gidx + d * 8);
                let pr = reactions + gd * 8;
                store64(pr, f64_add(load64(pr), load64(fg + d * 8)));
                d = d + 1;
            }
            // Strain energy U_e = 0.5 * u_g^T * K_g * u_g
            let ue = f64_mul(cad_f64_half(), cad_la_dot(ug, fg, 12));
            // Local element end forces (tension positive at end 1).
            let N = load64(fl + 6 * 8);
            let Vy = load64(fl + 7 * 8);
            let Vz = load64(fl + 8 * 8);
            let T = load64(fl + 9 * 8);
            let my_max = cad_f64_max(cad_f64_abs(load64(fl + 4 * 8)), cad_f64_abs(load64(fl + 10 * 8)));
            let mz_max = cad_f64_max(cad_f64_abs(load64(fl + 5 * 8)), cad_f64_abs(load64(fl + 11 * 8)));
            let A = load64(e + 32); let Iy = load64(e + 40);
            let Iz = load64(e + 48); let J = load64(e + 56);
            let cy = load64(e + 96); let cz = load64(e + 104);
            let sig_ax = f64_div(cad_f64_abs(N), A);
            let sig_b = f64_add(f64_div(f64_mul(my_max, cz), Iy), f64_div(f64_mul(mz_max, cy), Iz));
            let cmax = cad_f64_max(cy, cz);
            let tau_t = 0;
            if f64_gt(J, 0) { tau_t = f64_div(f64_mul(cad_f64_abs(T), cmax), J); }
            let sig_tot = f64_add(sig_ax, sig_b);
            let vm = f64_sqrt(f64_add(f64_mul(sig_tot, sig_tot), f64_mul(f64_from_i64(3), f64_mul(tau_t, tau_t))));
            let sf = f64_from_i64(999);
            if f64_gt(vm, eps_small) {
                sf = f64_div(load64(e + 80), vm);
                if f64_gt(sf, f64_from_i64(999)) { sf = f64_from_i64(999); }
            }
            let lam_b = f64_from_i64(999);
            if f64_lt(N, cad_f64_neg(eps_small)) {
                let imin = cad_f64_min(Iy, Iz);
                let leff = f64_mul(load64(e + 112), L);
                let pcr = f64_div(f64_mul(f64_mul(pi2, load64(e + 16)), imin), f64_mul(leff, leff));
                lam_b = f64_div(pcr, cad_f64_abs(N));
                if f64_gt(lam_b, f64_from_i64(999)) { lam_b = f64_from_i64(999); }
            }
            if f64_gt(vm, max_vm) { max_vm = vm; }
            if f64_lt(sf, min_sf) { min_sf = sf; }
            if f64_lt(lam_b, min_buck) { min_buck = lam_b; }
            let er = elem_res + eidx * 80;
            store64(er + 0, N); store64(er + 8, Vy); store64(er + 16, Vz);
            store64(er + 24, T); store64(er + 32, my_max); store64(er + 40, mz_max);
            store64(er + 48, vm); store64(er + 56, sf);
            store64(er + 64, lam_b); store64(er + 72, ue);
            eidx = eidx + 1;
        }
        cad_sim_free(ug, 96); cad_sim_free(ul, 96);
        cad_sim_free(fl, 96); cad_sim_free(fg, 96);
    }
    cad_sim_free(dof_map, ndof * 8);
    if use_dense { cad_sim_free(K_dense, nfree * nfree * 8); }
    else { cad_coo_free(coo); }
    cad_sim_free(F_red, nfree * 8);
    cad_sim_free(u_red, nfree * 8);
    cad_sim_free(R9, 72);
    cad_sim_free(T12, 144 * 8);
    cad_sim_free(k12, 144 * 8);
    cad_sim_free(kg12, 144 * 8);
    cad_sim_free(gidx, 12 * 8);
    if !ok {
        cad_sim_free(u_full, ndof * 8);
        cad_sim_free(reactions, ndof * 8);
        cad_sim_free(elem_res, ne * 80);
        return 0;
    }
    store64(out_res + 0, 1);
    store64(out_res + 8, total_mass);
    store64(out_res + 16, max_disp);
    store64(out_res + 24, max_vm);
    store64(out_res + 32, min_sf);
    store64(out_res + 40, min_buck);
    store64(out_res + 48, compliance);
    store64(out_res + 56, u_full);
    store64(out_res + 64, elem_res);
    store64(out_res + 72, reactions);
    store64(out_res + 80, nn);
    return 1;
}

fn cad_beam_free_result(res) {
    if !res { return 0; }
    let nn = load64(res + 80);
    cad_sim_free(load64(res + 56), nn * 48);
    cad_sim_free(load64(res + 72), nn * 48);
    // elem_res freed separately when ne is known (or via cad_beam_free_result_n)
    return 0;
}

fn cad_beam_free_result_n(res, ne) {
    if !res { return 0; }
    let nn = load64(res + 80);
    cad_sim_free(load64(res + 56), nn * 48);
    cad_sim_free(load64(res + 64), ne * 80);
    cad_sim_free(load64(res + 72), nn * 48);
    store64(res + 56, 0); store64(res + 64, 0); store64(res + 72, 0);
    return 0;
}

// Automotive chassis torsional stiffness Kt (N*m/deg).
// Fixes rear_L (ux,uy,uz) and rear_R (ux,uz) + anti-rigid-body, applies +force_N/-force_N Z couple at front_L/R.
fn cad_beam_torsional_stiffness(m, front_L, front_R, rear_L, rear_R, force_N, out_res) {
    let nn = load64(m);
    let ne = load64(m + 16);
    let fix_saved = cad_sim_alloc(nn * 8);
    let load_saved = cad_sim_alloc(nn * 48);
    if !fix_saved || !load_saved {
        cad_sim_free(fix_saved, nn * 8);
        cad_sim_free(load_saved, nn * 48);
        return 0;
    }
    let i = 0;
    while i < nn {
        store64(fix_saved + i * 8, load64(load64(m + 40) + i * 8));
        store64(load64(m + 40) + i * 8, 0);
        i = i + 1;
    }
    cad_la_copy(load_saved, load64(m + 48), nn * 6);
    cad_beam_clear_loads(m);
    // Statically determinate rear support + front lateral hold (prevents rigid-body modes without artificially stiffening twist).
    cad_beam_set_fix(m, rear_L, 7);  // ux, uy, uz
    cad_beam_set_fix(m, rear_R, 5);  // ux, uz
    cad_beam_set_fix(m, front_L, 1); // ux (prevents yaw around Z if needed, leaves uz free)
    // Wait: if rear_L fixes ux,uy,uz and rear_R fixes ux,uz -> yaw around Z is constrained by ux on rear_L+rear_R,
    // roll around X constrained by uz on rear_L+rear_R, pitch constrained by front twist? No, free rigid pitch around Y!
    // Apply symmetric +F/-F at front_L/front_R with rear_L/rear_R fixed in rx too, or clamp rear_L/R translations+rx (4 DOFs) + ry.
    // Fixing rear_L (ux,uy,uz,rx,ry,rz) and rear_R (ux,uy,uz,rx,ry,rz) gives classic cantilever-chassis torsion test rig.
    cad_beam_set_fix(m, rear_L, 63);
    cad_beam_set_fix(m, rear_R, 63);
    cad_beam_add_load(m, front_L, 2, force_N);
    cad_beam_add_load(m, front_R, 2, cad_f64_neg(force_N));
    let ok = cad_beam_solve(m, out_res);
    let kt = 0;
    if ok {
        let xyz = load64(m + 32);
        let u = load64(out_res + 56);
        let dy = cad_f64_abs(f64_sub(load64(xyz + front_L * 24 + 8), load64(xyz + front_R * 24 + 8)));
        let uz_l = load64(u + (front_L * 6 + 2) * 8);
        let uz_r = load64(u + (front_R * 6 + 2) * 8);
        let du = cad_f64_abs(f64_sub(uz_l, uz_r));
        if f64_gt(dy, 0) && f64_gt(du, cad_f64_pow10(-12)) {
            let theta_rad = f64_atan2(du, dy);
            let theta_deg = f64_div(f64_mul(theta_rad, f64_from_i64(180)), cad_f64_pi());
            let torque_Nm = f64_mul(f64_mul(cad_f64_abs(force_N), dy), cad_f64_pow10(-3));
            kt = f64_div(torque_Nm, theta_deg);
        }
    }
    // Restore original boundary conditions and loads.
    i = 0;
    while i < nn {
        store64(load64(m + 40) + i * 8, load64(fix_saved + i * 8));
        i = i + 1;
    }
    cad_la_copy(load64(m + 48), load_saved, nn * 6);
    cad_sim_free(fix_saved, nn * 8);
    cad_sim_free(load_saved, nn * 48);
    if !ok { return 0; }
    return kt;
}

// Auto-extract a connected spaceframe beam model from axis-aligned part bounding boxes.
// Each part record in `parts` is 80 bytes: [minx, miny, minz, maxx, maxy, maxz, vol_mm3, E_mpa, G_mpa, yield_mpa, rho_kg_m3] -> 88 bytes!
// Clusters endpoints within `snap_mm` into shared nodes and returns a solved-ready beam model.
fn cad_beam_find_or_add_node(m, x, y, z, snap_mm) {
    let nn = load64(m);
    let xyz = load64(m + 32);
    let snap2 = f64_mul(snap_mm, snap_mm);
    let best = -1;
    let best_d2 = snap2;
    let i = 0;
    while i < nn {
        let dx = f64_sub(x, load64(xyz + i * 24));
        let dy = f64_sub(y, load64(xyz + i * 24 + 8));
        let dz = f64_sub(z, load64(xyz + i * 24 + 16));
        let d2 = f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz));
        if f64_le(d2, best_d2) {
            best_d2 = d2;
            best = i;
        }
        i = i + 1;
    }
    if best >= 0 { return best; }
    return cad_beam_add_node(m, x, y, z);
}

fn cad_beam_from_parts(parts, nparts, snap_mm) {
    let m = cad_beam_model_new(nparts * 2 + 8, nparts + 8);
    if !m { return 0; }
    let sec = cad_sim_alloc(160);
    let half = cad_f64_half();
    let i = 0;
    while i < nparts {
        let p = parts + i * 88;
        let x0 = load64(p + 0); let y0 = load64(p + 8); let z0 = load64(p + 16);
        let x1 = load64(p + 24); let y1 = load64(p + 32); let z1 = load64(p + 40);
        let vol = load64(p + 48);
        let E = load64(p + 56); let G = load64(p + 64);
        let sy = load64(p + 72); let rho = load64(p + 80);
        let dx = f64_sub(x1, x0); let dy = f64_sub(y1, y0); let dz = f64_sub(z1, z0);
        let cx = f64_mul(f64_add(x0, x1), half);
        let cy = f64_mul(f64_add(y0, y1), half);
        let cz = f64_mul(f64_add(z0, z1), half);
        // Longest axis becomes beam axis; remaining two define section w x h.
        let ax = 0; let len = dx; let w = dy; let h = dz;
        if f64_gt(dy, len) && f64_ge(dy, dz) { ax = 1; len = dy; w = dx; h = dz; }
        else if f64_gt(dz, len) { ax = 2; len = dz; w = dx; h = dy; }
        if f64_gt(len, cad_f64_one()) && f64_gt(w, cad_f64_one()) && f64_gt(h, cad_f64_one()) {
            let ax0 = cx; let ay0 = cy; let az0 = cz;
            let ax1 = cx; let ay1 = cy; let az1 = cz;
            if ax == 0 { ax0 = x0; ax1 = x1; }
            else if ax == 1 { ay0 = y0; ay1 = y1; }
            else { az0 = z0; az1 = z1; }
            let n0 = cad_beam_find_or_add_node(m, ax0, ay0, az0, snap_mm);
            let n1 = cad_beam_find_or_add_node(m, ax1, ay1, az1, snap_mm);
            if n0 >= 0 && n1 >= 0 && n0 != n1 {
                let area = f64_div(vol, len);
                let bbox_a = f64_mul(w, h);
                let ok_sec = 0;
                if f64_gt(area, 0) && f64_lt(area, f64_mul(bbox_a, cad_f64_frac(9, 10))) {
                    // Infer equivalent hollow wall thickness from area = w*h - (w-2t)*(h-2t).
                    let perim = f64_mul(cad_f64_two(), f64_add(w, h));
                    let t_est = cad_f64_clamp(f64_div(area, perim), cad_f64_one(), f64_mul(cad_f64_min(w, h), cad_f64_frac(45, 100)));
                    ok_sec = cad_sec_hollow_rect(w, h, t_est, sec);
                }
                if !ok_sec { ok_sec = cad_sec_solid_rect(w, h, sec); }
                if ok_sec {
                    cad_beam_add_elem(m, n0, n1, E, G, sec, sy, rho, i);
                }
            }
        }
        i = i + 1;
    }
    cad_sim_free(sec, 160);
    return m;
}
