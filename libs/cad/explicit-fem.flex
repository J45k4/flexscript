// Explicit central-difference dynamic elastoplastic corotational shell FEM.
// Consistent LS-DYNA unit system: mm, ms, kg, kN, GPa, J (= kN*mm), m/s (= mm/ms).
import "linalg.flex";
import "mass.flex";

// Model struct (176 bytes):
//   +0   nnodes, +8 max_nodes
//   +16  nelems, +24 max_elems
//   +32  nhinges, +40 max_hinges
//   +48  X0 (3*max_nodes*8 f64 mm), +56 X (current mm), +64 V (mm/ms), +72 A (mm/ms^2)
//   +80  F (3*max_nodes*8 kN), +88 M (max_nodes*8 kg), +96 fix (max_nodes*8 bitmask 0..2)
//   +104 elems (max_elems * 160 bytes)
//   +112 hinges (max_hinges * 64 bytes)
//   +120 wn (3*8 f64 wall normal), +128 wd_mm (f64 plane offset: dot(wn, X) >= wd)
//   +136 k_wall (f64 kN/mm), +144 mu_fric (f64), +152 contact_thick (f64 mm)
//   +160 striker_node_flag (max_nodes bytes: 1 if part of striker mass tracking)
//   +168 has_wall (i64)
//
// Element struct (160 bytes):
//   +0   n0, +8 n1, +16 n2 (i64)
//   +24  t_mm, +32 E_gpa, +40 nu, +48 sy_gpa, +56 H_gpa, +64 eps_frac, +72 rho_kg_mm3
//   +80  x1_0, +88 y1_0, +96 x2_0, +104 y2_0, +112 area0 (reference 2D local coords)
//   +120 sxx, +128 syy, +136 txy (plane stress GPa)
//   +144 ep (equiv plastic strain), +152 broken (i64)
//
// Hinge struct (64 bytes): shared edge (a,b) with opposite vertices (c,d)
//   +0 a, +8 b, +16 c, +24 d (i64)
//   +32 rest_angle (f64 rad), +40 k_bend (f64 kN*mm/rad), +48 M_plastic (f64 kN*mm), +56 edge_len

fn cad_crash_model_new(max_nodes, max_elems, max_hinges) {
    if max_nodes < 3 { max_nodes = 3; }
    if max_elems < 1 { max_elems = 1; }
    if max_hinges < 1 { max_hinges = 1; }
    let m = cad_sim_alloc(176);
    if !m { return 0; }
    store64(m + 8, max_nodes);
    store64(m + 24, max_elems);
    store64(m + 40, max_hinges);
    store64(m + 48, cad_sim_alloc(max_nodes * 24));
    store64(m + 56, cad_sim_alloc(max_nodes * 24));
    store64(m + 64, cad_sim_alloc(max_nodes * 24));
    store64(m + 72, cad_sim_alloc(max_nodes * 24));
    store64(m + 80, cad_sim_alloc(max_nodes * 24));
    store64(m + 88, cad_sim_alloc(max_nodes * 8));
    store64(m + 96, cad_sim_alloc(max_nodes * 8));
    store64(m + 104, cad_sim_alloc(max_elems * 192));
    store64(m + 112, cad_sim_alloc(max_hinges * 64));
    store64(m + 120, cad_sim_alloc(24));
    store64(m + 144, cad_f64_frac(2, 10));
    store64(m + 160, cad_sim_alloc(max_nodes + 8));
    return m;
}

fn cad_crash_model_free(m) {
    if !m { return 0; }
    let mn = load64(m + 8);
    let me = load64(m + 24);
    let mh = load64(m + 40);
    cad_sim_free(load64(m + 48), mn * 24);
    cad_sim_free(load64(m + 56), mn * 24);
    cad_sim_free(load64(m + 64), mn * 24);
    cad_sim_free(load64(m + 72), mn * 24);
    cad_sim_free(load64(m + 80), mn * 24);
    cad_sim_free(load64(m + 88), mn * 8);
    cad_sim_free(load64(m + 96), mn * 8);
    cad_sim_free(load64(m + 104), me * 192);
    cad_sim_free(load64(m + 112), mh * 64);
    cad_sim_free(load64(m + 120), 24);
    cad_sim_free(load64(m + 160), mn + 8);
    cad_sim_free(m, 176);
    return 0;
}

fn cad_crash_add_node(m, x, y, z) {
    let n = load64(m);
    if n >= load64(m + 8) { return -1; }
    let p0 = load64(m + 48) + n * 24;
    let p = load64(m + 56) + n * 24;
    store64(p0, x); store64(p0 + 8, y); store64(p0 + 16, z);
    store64(p, x); store64(p + 8, y); store64(p + 16, z);
    store64(m, n + 1);
    return n;
}

// Compute local corotational 2D triangle coordinates from 3D positions p0, p1, p2.
// Writes unit basis e1, e2, normal en (9 f64 each in basis27) and local (x1, y2, x2, area).
fn cad_crash_tri_frame(p0, p1, p2, basis9, out4) {
    let ux = f64_sub(load64(p1), load64(p0));
    let uy = f64_sub(load64(p1 + 8), load64(p0 + 8));
    let uz = f64_sub(load64(p1 + 16), load64(p0 + 16));
    let vx = f64_sub(load64(p2), load64(p0));
    let vy = f64_sub(load64(p2 + 8), load64(p0 + 8));
    let vz = f64_sub(load64(p2 + 16), load64(p0 + 16));
    let L1 = f64_sqrt(f64_add(f64_add(f64_mul(ux, ux), f64_mul(uy, uy)), f64_mul(uz, uz)));
    if !f64_gt(L1, cad_f64_pow10(-9)) { return 0; }
    let e1x = f64_div(ux, L1); let e1y = f64_div(uy, L1); let e1z = f64_div(uz, L1);
    let nx = f64_sub(f64_mul(e1y, vz), f64_mul(e1z, vy));
    let ny = f64_sub(f64_mul(e1z, vx), f64_mul(e1x, vz));
    let nz = f64_sub(f64_mul(e1x, vy), f64_mul(e1y, vx));
    let nlen = f64_sqrt(f64_add(f64_add(f64_mul(nx, nx), f64_mul(ny, ny)), f64_mul(nz, nz)));
    if !f64_gt(nlen, cad_f64_pow10(-9)) { return 0; }
    let enx = f64_div(nx, nlen); let eny = f64_div(ny, nlen); let enz = f64_div(nz, nlen);
    let e2x = f64_sub(f64_mul(eny, e1z), f64_mul(enz, e1y));
    let e2y = f64_sub(f64_mul(enz, e1x), f64_mul(enx, e1z));
    let e2z = f64_sub(f64_mul(enx, e1y), f64_mul(eny, e1x));
    let x2 = f64_add(f64_add(f64_mul(vx, e1x), f64_mul(vy, e1y)), f64_mul(vz, e1z));
    let y2 = f64_add(f64_add(f64_mul(vx, e2x), f64_mul(vy, e2y)), f64_mul(vz, e2z));
    let area = f64_mul(cad_f64_half(), f64_mul(L1, y2));
    if !f64_gt(area, 0) { area = cad_f64_abs(area); }
    store64(basis9 + 0, e1x); store64(basis9 + 8, e1y); store64(basis9 + 16, e1z);
    store64(basis9 + 24, e2x); store64(basis9 + 32, e2y); store64(basis9 + 40, e2z);
    store64(basis9 + 48, enx); store64(basis9 + 56, eny); store64(basis9 + 64, enz);
    store64(out4 + 0, L1); store64(out4 + 8, x2); store64(out4 + 16, y2); store64(out4 + 24, area);
    return 1;
}

fn cad_crash_add_elem(m, n0, n1, n2, t_mm, mat_rec) {
    let ne = load64(m + 16);
    if ne >= load64(m + 24) { return -1; }
    let X0 = load64(m + 48);
    let basis = cad_sim_alloc(72);
    let out4 = cad_sim_alloc(32);
    let ok = cad_crash_tri_frame(X0 + n0 * 24, X0 + n1 * 24, X0 + n2 * 24, basis, out4);
    cad_sim_free(basis, 72);
    if !ok { cad_sim_free(out4, 32); return -1; }
    let L1 = load64(out4 + 0); let x2 = load64(out4 + 8);
    let y2 = load64(out4 + 16); let area = load64(out4 + 24);
    cad_sim_free(out4, 32);
    let scale_gpa = cad_f64_pow10(-3);
    let rho_kg_mm3 = f64_mul(load64(mat_rec + 0), cad_f64_pow10(-9));
    let E_gpa = f64_mul(load64(mat_rec + 8), scale_gpa);
    let nu = load64(mat_rec + 16);
    let sy_gpa = f64_mul(load64(mat_rec + 24), scale_gpa);
    let H_gpa = f64_mul(load64(mat_rec + 40), scale_gpa);
    let ef = load64(mat_rec + 48);
    let e = load64(m + 104) + ne * 192;
    store64(e + 0, n0); store64(e + 8, n1); store64(e + 16, n2);
    store64(e + 24, t_mm); store64(e + 32, E_gpa); store64(e + 40, nu);
    store64(e + 48, sy_gpa); store64(e + 56, H_gpa); store64(e + 64, ef);
    store64(e + 72, rho_kg_mm3);
    store64(e + 80, L1); store64(e + 88, 0);
    store64(e + 96, x2); store64(e + 104, y2); store64(e + 112, area);
    store64(e + 120, 0); store64(e + 128, 0); store64(e + 136, 0);
    store64(e + 144, 0); store64(e + 152, 0);
    store64(e + 160, 0); store64(e + 168, 0); store64(e + 176, 0); // prev strains
    // Lump 1/3 element mass to each vertex.
    let em = f64_mul(f64_mul(area, t_mm), f64_mul(rho_kg_mm3, cad_f64_frac(1, 3)));
    let M = load64(m + 88);
    store64(M + n0 * 8, f64_add(load64(M + n0 * 8), em));
    store64(M + n1 * 8, f64_add(load64(M + n1 * 8), em));
    store64(M + n2 * 8, f64_add(load64(M + n2 * 8), em));
    store64(m + 16, ne + 1);
    return ne;
}

// Compute signed dihedral angle between triangles (a,b,c) and (b,a,d) sharing edge a->b.
fn cad_crash_dihedral(pa, pb, pc, pd) {
    let b1 = cad_sim_alloc(72); let b2 = cad_sim_alloc(72);
    let o1 = cad_sim_alloc(32); let o2 = cad_sim_alloc(32);
    let ok1 = cad_crash_tri_frame(pa, pb, pc, b1, o1);
    let ok2 = cad_crash_tri_frame(pb, pa, pd, b2, o2);
    let ang = 0;
    if ok1 && ok2 {
        let e1x = load64(b1); let e1y = load64(b1 + 8); let e1z = load64(b1 + 16);
        let n1x = load64(b1 + 48); let n1y = load64(b1 + 56); let n1z = load64(b1 + 64);
        let n2x = load64(b2 + 48); let n2y = load64(b2 + 56); let n2z = load64(b2 + 64);
        let c = f64_add(f64_add(f64_mul(n1x, n2x), f64_mul(n1y, n2y)), f64_mul(n1z, n2z));
        let cx = f64_sub(f64_mul(n1y, n2z), f64_mul(n1z, n2y));
        let cy = f64_sub(f64_mul(n1z, n2x), f64_mul(n1x, n2z));
        let cz = f64_sub(f64_mul(n1x, n2y), f64_mul(n1y, n2x));
        let s = f64_add(f64_add(f64_mul(cx, e1x), f64_mul(cy, e1y)), f64_mul(cz, e1z));
        ang = f64_atan2(s, c);
    }
    cad_sim_free(b1, 72); cad_sim_free(b2, 72);
    cad_sim_free(o1, 32); cad_sim_free(o2, 32);
    return ang;
}

fn cad_crash_add_hinge(m, a, b, c, d, t_mm, E_gpa, nu, sy_gpa) {
    let nh = load64(m + 32);
    if nh >= load64(m + 40) { return -1; }
    let X0 = load64(m + 48);
    let pa = X0 + a * 24; let pb = X0 + b * 24;
    let dx = f64_sub(load64(pb), load64(pa));
    let dy = f64_sub(load64(pb + 8), load64(pa + 8));
    let dz = f64_sub(load64(pb + 16), load64(pa + 16));
    let elen = f64_sqrt(f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz)));
    if !f64_gt(elen, cad_f64_pow10(-6)) { return -1; }
    let rest = cad_crash_dihedral(pa, pb, X0 + c * 24, X0 + d * 24);
    let D_plate = f64_div(f64_mul(E_gpa, cad_f64_pow3(t_mm)), f64_mul(f64_from_i64(12), f64_sub(cad_f64_one(), f64_mul(nu, nu))));
    let k_bend = f64_mul(D_plate, cad_f64_half());
    let M_pl = f64_mul(f64_mul(cad_f64_frac(1, 4), f64_mul(sy_gpa, f64_mul(t_mm, t_mm))), elen);
    let h = load64(m + 112) + nh * 64;
    store64(h + 0, a); store64(h + 8, b); store64(h + 16, c); store64(h + 24, d);
    store64(h + 32, rest); store64(h + 40, k_bend); store64(h + 48, M_pl); store64(h + 56, elen);
    store64(m + 32, nh + 1);
    return nh;
}

// Automatically discover interior triangle hinges sharing an edge (O(ne^2) for small/medium shells).
fn cad_crash_build_hinges(m) {
    let ne = load64(m + 16);
    let elems = load64(m + 104);
    let i = 0;
    while i < ne {
        let ei = elems + i * 192;
        let t_mm = load64(ei + 24); let E = load64(ei + 32);
        let nu = load64(ei + 40); let sy = load64(ei + 48);
        let ea = 0;
        while ea < 3 {
            let a = load64(ei + ea * 8);
            let b = load64(ei + ((ea + 1) % 3) * 8);
            let c = load64(ei + ((ea + 2) % 3) * 8);
            let j = i + 1;
            let found = 0;
            while j < ne && !found {
                let ej = elems + j * 192;
                let eb = 0;
                while eb < 3 && !found {
                    let u = load64(ej + eb * 8);
                    let v = load64(ej + ((eb + 1) % 3) * 8);
                    let w = load64(ej + ((eb + 2) % 3) * 8);
                    if (u == b && v == a) || (u == a && v == b) {
                        cad_crash_add_hinge(m, a, b, c, w, t_mm, E, nu, sy);
                        found = 1;
                    }
                    eb = eb + 1;
                }
                j = j + 1;
            }
            ea = ea + 1;
        }
        i = i + 1;
    }
    return load64(m + 32);
}

// Plane-stress von Mises equivalent stress.
fn cad_crash_vm_2d(sx, sy, txy) {
    let v = f64_add(f64_sub(f64_mul(sx, sx), f64_mul(sx, sy)),
                    f64_add(f64_mul(sy, sy), f64_mul(f64_from_i64(3), f64_mul(txy, txy))));
    if !f64_gt(v, 0) { return 0; }
    return f64_sqrt(v);
}

// Exact J2 plane-stress return mapping with linear isotropic hardening.
// Writes returned stress to s_out3 and updated plastic strain to ep_out_ptr. Returns plastic work increment multiplier.
fn cad_crash_j2_plane_stress(s_trial3, E_gpa, nu, sy_gpa, H_gpa, ep_in, s_out3, ep_out_ptr) {
    let sx = load64(s_trial3); let sy = load64(s_trial3 + 8); let txy = load64(s_trial3 + 16);
    let vm = cad_crash_vm_2d(sx, sy, txy);
    let flow = f64_add(sy_gpa, f64_mul(H_gpa, ep_in));
    if f64_le(vm, flow) {
        store64(s_out3 + 0, sx); store64(s_out3 + 8, sy); store64(s_out3 + 16, txy);
        store64(ep_out_ptr, ep_in);
        return 0;
    }
    // Plane-stress eigendecomposition via sum/diff decomposition:
    // A(dg) * s = s_trial where diag_sum = 1 + E*dg/(3*(1-nu)), diag_diff = 1 + E*dg/(1+nu).
    let one = cad_f64_one();
    let two = cad_f64_two();
    let half = cad_f64_half();
    let sum_tr = f64_mul(f64_add(sx, sy), half);
    let dif_tr = f64_mul(f64_sub(sx, sy), half);
    let c_sum = f64_div(E_gpa, f64_mul(f64_from_i64(3), f64_sub(one, nu)));
    let c_dif = f64_div(E_gpa, f64_add(one, nu));
    // Note: in terms of (s_p = (sx+sy)/2, s_m = (sx-sy)/2, txy):
    // vm^2 = s_p^2 + 3*(s_m^2 + txy^2).
    // Bisection on dg in [0, (vm - flow) / (c_dif * 0.5)] is unconditionally convergent!
    let hi = f64_div(f64_sub(vm, flow), f64_mul(cad_f64_min(c_sum, c_dif), cad_f64_frac(1, 2)));
    hi = f64_mul(hi, f64_from_i64(4));
    let lo = 0;
    let dg = 0;
    let it = 0;
    while it < 36 {
        dg = f64_mul(half, f64_add(lo, hi));
        let sp = f64_div(sum_tr, f64_add(one, f64_mul(c_sum, dg)));
        let denom_d = f64_add(one, f64_mul(c_dif, dg));
        let sm = f64_div(dif_tr, denom_d);
        let tt = f64_div(txy, denom_d);
        let n_sx = f64_add(sp, sm);
        let n_sy = f64_sub(sp, sm);
        let vm_new = cad_crash_vm_2d(n_sx, n_sy, tt);
        // Equiv plastic strain increment dep = dg * (2/3) * vm_new.
        let dep = f64_mul(f64_mul(dg, cad_f64_frac(2, 3)), vm_new);
        let f_val = f64_sub(vm_new, f64_add(flow, f64_mul(H_gpa, dep)));
        if f64_gt(f_val, 0) { lo = dg; } else { hi = dg; }
        it = it + 1;
    }
    let sp = f64_div(sum_tr, f64_add(one, f64_mul(c_sum, dg)));
    let denom_d = f64_add(one, f64_mul(c_dif, dg));
    let sm = f64_div(dif_tr, denom_d);
    let tt = f64_div(txy, denom_d);
    let n_sx = f64_add(sp, sm);
    let n_sy = f64_sub(sp, sm);
    let vm_fin = cad_crash_vm_2d(n_sx, n_sy, tt);
    let dep = f64_mul(f64_mul(dg, cad_f64_frac(2, 3)), vm_fin);
    store64(s_out3 + 0, n_sx); store64(s_out3 + 8, n_sy); store64(s_out3 + 16, tt);
    store64(ep_out_ptr, f64_add(ep_in, dep));
    return dep;
}

// Compute automatic CFL timestep (ms).
fn cad_crash_auto_dt(m, cfl) {
    let ne = load64(m + 16);
    let elems = load64(m + 104);
    let dt_min = cad_f64_pow10(6);
    let i = 0;
    while i < ne {
        let e = elems + i * 192;
        let E = load64(e + 32); let nu = load64(e + 40); let rho = load64(e + 72);
        let c = f64_sqrt(f64_div(E, f64_mul(rho, f64_sub(cad_f64_one(), f64_mul(nu, nu)))));
        let L1 = load64(e + 80); let area = load64(e + 112);
        let le = cad_f64_min(L1, f64_div(f64_mul(cad_f64_two(), area), cad_f64_max(L1, cad_f64_pow10(-9))));
        let dt_e = f64_div(le, c);
        if f64_lt(dt_e, dt_min) { dt_min = dt_e; }
        i = i + 1;
    }
    return f64_mul(cfl, dt_min);
}

// Run explicit dynamic impact simulation.
// out_res (80 bytes):
//   +0   converged (i64)
//   +8   peak_force_kN
//   +16  mean_force_kN
//   +24  absorbed_energy_J
//   +32  peak_decel_g
//   +40  max_intrusion_mm
//   +48  max_plastic_strain
//   +56  fractured_count (i64)
//   +64  energy_ratio (E_end / E_init)
//   +72  steps (i64)
fn cad_crash_run(m, duration_ms, cfl, out_res) {
    let z = 0;
    while z < 80 { store64(out_res + z, 0); z = z + 8; }
    let nn = load64(m); let ne = load64(m + 16); let nh = load64(m + 32);
    if nn < 3 || ne < 1 || !f64_gt(duration_ms, 0) { return 0; }
    if !f64_gt(cfl, 0) { cfl = cad_f64_frac(45, 100); }
    let dt = cad_crash_auto_dt(m, cfl);
    if !f64_gt(dt, cad_f64_pow10(-8)) || !f64_is_finite(dt) { return 0; }
    let nsteps = f64_to_i64_round(f64_div(duration_ms, dt));
    if nsteps < 1 { nsteps = 1; }
    if nsteps > 25000 { nsteps = 25000; dt = f64_div(duration_ms, f64_from_i64(nsteps)); }
    let dt_half = f64_mul(dt, cad_f64_half());
    let dt2_half = f64_mul(f64_mul(dt, dt), cad_f64_half());

    let X = load64(m + 56); let V = load64(m + 64); let A = load64(m + 72);
    let F = load64(m + 80); let M = load64(m + 88); let fix = load64(m + 96);
    let elems = load64(m + 104); let hinges = load64(m + 112);
    let wn = load64(m + 120); let wd = load64(m + 128);
    let k_wall = load64(m + 136); let mu = load64(m + 144);
    let has_wall = load64(m + 168);
    let sflag = load64(m + 160);

    // Initial kinetic energy (J = kg * (mm/ms)^2).
    let E0 = 0;
    let i = 0;
    while i < nn {
        let vx = load64(V + i * 24); let vy = load64(V + i * 24 + 8); let vz = load64(V + i * 24 + 16);
        E0 = f64_add(E0, f64_mul(f64_mul(cad_f64_half(), load64(M + i * 8)),
                     f64_add(f64_add(f64_mul(vx, vx), f64_mul(vy, vy)), f64_mul(vz, vz))));
        i = i + 1;
    }

    let basis = cad_sim_alloc(72);
    let out4 = cad_sim_alloc(32);
    let b1 = cad_sim_alloc(72);
    let b2 = cad_sim_alloc(72);
    let o1 = cad_sim_alloc(32);
    let o2 = cad_sim_alloc(32);
    let s_tr = cad_sim_alloc(24);
    let s_out = cad_sim_alloc(24);
    let ep_ptr = cad_sim_alloc(8);
    // Light physical mass damping in 1/ms (0.005 / ms keeps ~96% kinetic energy over 8 ms).
    let alpha_d = cad_f64_frac(5, 1000);
    let peak_F = 0; let sum_F = 0; let active_F_steps = 0;
    let peak_acc = 0; let max_intr = 0; let max_ep = 0;
    let E_pl = 0; let E_int_el = 0;
    let ok = 1;
    let step = 0;
    while step < nsteps && ok {
        // 1. Update positions X += dt*V + 0.5*dt^2*A
        i = 0;
        while i < nn {
            let fm = load64(fix + i * 8);
            let k = 0;
            while k < 3 {
                if (fm & (1 << k)) == 0 {
                    let off = (i * 3 + k) * 8;
                    let nx = f64_add(load64(X + off), f64_add(f64_mul(dt, load64(V + off)), f64_mul(dt2_half, load64(A + off))));
                    if !f64_is_finite(nx) { ok = 0; }
                    store64(X + off, nx);
                }
                k = k + 1;
            }
            i = i + 1;
        }
        // 2. Zero forces.
        cad_la_zero(F, nn * 3);
        E_int_el = 0;

        // 3. Corotational CST shell internal forces + incremental J2 plane-stress plasticity.
        let ei = 0;
        while ei < ne {
            let e = elems + ei * 192;
            if !load64(e + 152) {
                let n0 = load64(e + 0); let n1 = load64(e + 8); let n2 = load64(e + 16);
                let p0 = X + n0 * 24; let p1 = X + n1 * 24; let p2 = X + n2 * 24;
                if cad_crash_tri_frame(p0, p1, p2, basis, out4) {
                    let x1_0 = load64(e + 80); let x2_0 = load64(e + 96); let y2_0 = load64(e + 104);
                    let area0 = load64(e + 112); let t_mm = load64(e + 24);
                    let E = load64(e + 32); let nu = load64(e + 40);
                    let sy = load64(e + 48); let H = load64(e + 56);
                    let L1 = load64(out4 + 0); let x2 = load64(out4 + 8); let y2 = load64(out4 + 16);
                    let u1x = f64_sub(L1, x1_0);
                    let u2x = f64_sub(x2, x2_0);
                    let u2y = f64_sub(y2, y2_0);
                    let exx = f64_div(u1x, x1_0);
                    let eyy = f64_div(u2y, y2_0);
                    let gxy = f64_div(f64_sub(u2x, f64_mul(exx, x2_0)), y2_0);
                    // Incremental strain from previous step.
                    let dexx = f64_sub(exx, load64(e + 160));
                    let deyy = f64_sub(eyy, load64(e + 168));
                    let dgxy = f64_sub(gxy, load64(e + 176));
                    store64(e + 160, exx);
                    store64(e + 168, eyy);
                    store64(e + 176, gxy);
                    let c_iso = f64_div(E, f64_sub(cad_f64_one(), f64_mul(nu, nu)));
                    let G_mod = f64_div(E, f64_mul(cad_f64_two(), f64_add(cad_f64_one(), nu)));
                    // Incremental elastic trial stress: s_trial = s_old + D * d_eps.
                    let sx_old = load64(e + 120);
                    let sy_old = load64(e + 128);
                    let tx_old = load64(e + 136);
                    store64(s_tr + 0, f64_add(sx_old, f64_mul(c_iso, f64_add(dexx, f64_mul(nu, deyy)))));
                    store64(s_tr + 8, f64_add(sy_old, f64_mul(c_iso, f64_add(deyy, f64_mul(nu, dexx)))));
                    store64(s_tr + 16, f64_add(tx_old, f64_mul(G_mod, dgxy)));
                    let ep_old = load64(e + 144);
                    let dep = cad_crash_j2_plane_stress(s_tr, E, nu, sy, H, ep_old, s_out, ep_ptr);
                    let sx = load64(s_out); let sy_s = load64(s_out + 8); let txy = load64(s_out + 16);
                    let ep_new = load64(ep_ptr);
                    store64(e + 120, sx); store64(e + 128, sy_s); store64(e + 136, txy);
                    store64(e + 144, ep_new);
                    if f64_gt(ep_new, max_ep) { max_ep = ep_new; }
                    if f64_ge(ep_new, load64(e + 64)) { store64(e + 152, 1); }
                    let vol = f64_mul(area0, t_mm);
                    let vm_s = cad_crash_vm_2d(sx, sy_s, txy);
                    if f64_gt(dep, 0) {
                        E_pl = f64_add(E_pl, f64_mul(vol, f64_mul(vm_s, dep)));
                    }
                    // Complementary elastic energy 0.5 * vol * s^T * D^-1 * s
                    let e_el_den = f64_div(vol, f64_mul(cad_f64_two(), E));
                    let u_el = f64_mul(e_el_den, f64_add(
                        f64_sub(f64_add(f64_mul(sx, sx), f64_mul(sy_s, sy_s)), f64_mul(cad_f64_two(), f64_mul(nu, f64_mul(sx, sy_s)))),
                        f64_mul(f64_mul(cad_f64_two(), f64_add(cad_f64_one(), nu)), f64_mul(txy, txy))
                    ));
                    E_int_el = f64_add(E_int_el, u_el);
                    // Internal local nodal forces f_int = A0 * t * B^T * sigma (current geometry).
                    let two_a = f64_mul(cad_f64_two(), load64(out4 + 24));
                    let b0x = cad_f64_neg(y2); let b0y = f64_sub(x2, L1);
                    let b1x = y2; let b1y = cad_f64_neg(x2);
                    let b2x = 0; let b2y = L1;
                    let scale_f = f64_div(vol, cad_f64_max(two_a, cad_f64_pow10(-9)));
                    let k = 0;
                    while k < 3 {
                        let bx = b0x; let by = b0y; let nid = n0;
                        if k == 1 { bx = b1x; by = b1y; nid = n1; }
                        else if k == 2 { bx = b2x; by = b2y; nid = n2; }
                        let flx = f64_mul(scale_f, f64_add(f64_mul(bx, sx), f64_mul(by, txy)));
                        let fly = f64_mul(scale_f, f64_add(f64_mul(by, sy_s), f64_mul(bx, txy)));
                        // Subtract internal force from global nodal force.
                        let fp = F + nid * 24;
                        store64(fp + 0, f64_sub(load64(fp + 0), f64_add(f64_mul(flx, load64(basis)), f64_mul(fly, load64(basis + 24)))));
                        store64(fp + 8, f64_sub(load64(fp + 8), f64_add(f64_mul(flx, load64(basis + 8)), f64_mul(fly, load64(basis + 32)))));
                        store64(fp + 16, f64_sub(load64(fp + 16), f64_add(f64_mul(flx, load64(basis + 16)), f64_mul(fly, load64(basis + 40)))));
                        k = k + 1;
                    }
                }
            }
            ei = ei + 1;
        }

        // 4. Discrete elastic-plastic bending hinges across adjacent shells (restoring sign).
        let hi = 0;
        while hi < nh {
            let h = hinges + hi * 64;
            let a = load64(h + 0); let b = load64(h + 8);
            let c = load64(h + 16); let d = load64(h + 24);
            let ang = cad_crash_dihedral(X + a * 24, X + b * 24, X + c * 24, X + d * 24);
            let da = f64_sub(ang, load64(h + 32));
            let M_p = load64(h + 48);
            let M_h = cad_f64_clamp(f64_mul(load64(h + 40), da), cad_f64_neg(M_p), M_p);
            let elen = load64(h + 56);
            if cad_crash_tri_frame(X + a * 24, X + b * 24, X + c * 24, b1, o1)
                && cad_crash_tri_frame(X + b * 24, X + a * 24, X + d * 24, b2, o2) {
                let hc = f64_div(f64_mul(cad_f64_two(), load64(o1 + 24)), elen);
                let hd = f64_div(f64_mul(cad_f64_two(), load64(o2 + 24)), elen);
                let fc = f64_div(M_h, cad_f64_max(hc, cad_f64_one()));
                let fd = f64_div(M_h, cad_f64_max(hd, cad_f64_one()));
                let pc = F + c * 24; let pd = F + d * 24;
                // Restoring sign: when da < 0 (c and d lifted toward +n), fc < 0 pulls c and d back down.
                store64(pc + 0, f64_add(load64(pc + 0), f64_mul(fc, load64(b1 + 48))));
                store64(pc + 8, f64_add(load64(pc + 8), f64_mul(fc, load64(b1 + 56))));
                store64(pc + 16, f64_add(load64(pc + 16), f64_mul(fc, load64(b1 + 64))));
                store64(pd + 0, f64_add(load64(pd + 0), f64_mul(fd, load64(b2 + 48))));
                store64(pd + 8, f64_add(load64(pd + 8), f64_mul(fd, load64(b2 + 56))));
                store64(pd + 16, f64_add(load64(pd + 16), f64_mul(fd, load64(b2 + 64))));
                let pa = F + a * 24; let pb = F + b * 24;
                let k = 0;
                while k < 3 {
                    let rx = f64_mul(cad_f64_half(), f64_add(f64_mul(fc, load64(b1 + 48 + k * 8)), f64_mul(fd, load64(b2 + 48 + k * 8))));
                    store64(pa + k * 8, f64_sub(load64(pa + k * 8), rx));
                    store64(pb + k * 8, f64_sub(load64(pb + k * 8), rx));
                    k = k + 1;
                }
            }
            hi = hi + 1;
        }

        // 5. Rigid impact wall penalty + Coulomb friction.
        let F_wall = 0;
        if has_wall {
            let wnx = load64(wn); let wny = load64(wn + 8); let wnz = load64(wn + 16);
            i = 0;
            while i < nn {
                let px = load64(X + i * 24); let py = load64(X + i * 24 + 8); let pz = load64(X + i * 24 + 16);
                let dist = f64_sub(f64_add(f64_add(f64_mul(px, wnx), f64_mul(py, wny)), f64_mul(pz, wnz)), wd);
                if f64_lt(dist, 0) {
                    let pen = cad_f64_neg(dist);
                    let fn_mag = f64_mul(k_wall, pen);
                    F_wall = f64_add(F_wall, fn_mag);
                    let fp = F + i * 24;
                    store64(fp + 0, f64_add(load64(fp + 0), f64_mul(fn_mag, wnx)));
                    store64(fp + 8, f64_add(load64(fp + 8), f64_mul(fn_mag, wny)));
                    store64(fp + 16, f64_add(load64(fp + 16), f64_mul(fn_mag, wnz)));
                    // Tangential Coulomb damping.
                    let vx = load64(V + i * 24); let vy = load64(V + i * 24 + 8); let vz = load64(V + i * 24 + 16);
                    let vn = f64_add(f64_add(f64_mul(vx, wnx), f64_mul(vy, wny)), f64_mul(vz, wnz));
                    let tx = f64_sub(vx, f64_mul(vn, wnx));
                    let ty = f64_sub(vy, f64_mul(vn, wny));
                    let tz = f64_sub(vz, f64_mul(vn, wnz));
                    let tm = f64_sqrt(f64_add(f64_add(f64_mul(tx, tx), f64_mul(ty, ty)), f64_mul(tz, tz)));
                    if f64_gt(tm, cad_f64_pow10(-6)) {
                        let ff = f64_mul(mu, fn_mag);
                        store64(fp + 0, f64_sub(load64(fp + 0), f64_mul(ff, f64_div(tx, tm))));
                        store64(fp + 8, f64_sub(load64(fp + 8), f64_mul(ff, f64_div(ty, tm))));
                        store64(fp + 16, f64_sub(load64(fp + 16), f64_mul(ff, f64_div(tz, tm))));
                    }
                }
                i = i + 1;
            }
            if f64_gt(F_wall, peak_F) { peak_F = F_wall; }
            if f64_gt(F_wall, 0) { sum_F = f64_add(sum_F, F_wall); active_F_steps = active_F_steps + 1; }
        }

        // 6. Compute A_new = (F - alpha*M*V)/M and complete Velocity-Verlet V += 0.5*dt*(A + A_new).
        let X0 = load64(m + 48);
        i = 0;
        while i < nn {
            let fm = load64(fix + i * 8);
            let mi = load64(M + i * 8);
            let inv_m = 0;
            if f64_gt(mi, 0) { inv_m = f64_div(cad_f64_one(), mi); }
            let k = 0;
            let am2 = 0;
            while k < 3 {
                let off = (i * 3 + k) * 8;
                if (fm & (1 << k)) == 0 && f64_gt(inv_m, 0) {
                    let a_old = load64(A + off);
                    let fk = f64_sub(load64(F + off), f64_mul(f64_mul(alpha_d, mi), load64(V + off)));
                    let a_new = f64_mul(fk, inv_m);
                    let v_new = f64_add(load64(V + off), f64_mul(dt_half, f64_add(a_old, a_new)));
                    store64(A + off, a_new);
                    store64(V + off, v_new);
                    am2 = f64_add(am2, f64_mul(a_new, a_new));
                } else {
                    store64(A + off, 0);
                    store64(V + off, 0);
                }
                k = k + 1;
            }
            if load8(sflag + i) {
                let amag = f64_sqrt(am2);
                if f64_gt(amag, peak_acc) { peak_acc = amag; }
                let dx = f64_sub(load64(X + i * 24), load64(X0 + i * 24));
                let intr = cad_f64_abs(dx);
                if f64_gt(intr, max_intr) { max_intr = intr; }
            }
            i = i + 1;
        }
        step = step + 1;
    }

    let E_end_kin = 0;
    let fractured = 0;
    i = 0;
    while i < nn {
        let vx = load64(V + i * 24); let vy = load64(V + i * 24 + 8); let vz = load64(V + i * 24 + 16);
        E_end_kin = f64_add(E_end_kin, f64_mul(f64_mul(cad_f64_half(), load64(M + i * 8)),
                     f64_add(f64_add(f64_mul(vx, vx), f64_mul(vy, vy)), f64_mul(vz, vz))));
        i = i + 1;
    }
    i = 0;
    while i < ne {
        if load64(elems + i * 192 + 152) { fractured = fractured + 1; }
        i = i + 1;
    }
    let absorbed = f64_sub(E0, E_end_kin);
    if f64_lt(absorbed, 0) { absorbed = 0; }
    let mean_F = 0;
    if active_F_steps > 0 { mean_F = f64_div(sum_F, f64_from_i64(active_F_steps)); }
    let peak_g = f64_div(peak_acc, cad_f64_frac(980665, 100000000)); // 1g = 0.00980665 mm/ms^2
    let e_ratio = 0;
    if f64_gt(E0, 0) { e_ratio = f64_div(f64_add(E_end_kin, f64_add(E_int_el, E_pl)), E0); }

    cad_sim_free(basis, 72); cad_sim_free(out4, 32);
    cad_sim_free(b1, 72); cad_sim_free(b2, 72);
    cad_sim_free(o1, 32); cad_sim_free(o2, 32);
    cad_sim_free(s_tr, 24); cad_sim_free(s_out, 24); cad_sim_free(ep_ptr, 8);

    store64(out_res + 0, ok);
    store64(out_res + 8, peak_F);
    store64(out_res + 16, mean_F);
    store64(out_res + 24, absorbed);
    store64(out_res + 32, peak_g);
    store64(out_res + 40, max_intr);
    store64(out_res + 48, max_ep);
    store64(out_res + 56, fractured);
    store64(out_res + 64, e_ratio);
    store64(out_res + 72, step);
    return ok;
}

// Parametric thin-wall rectangular crush-can generator (e.g. OpenCar 250x90x90x2.5mm Al 6061-T6).
// Rigid wall at x=0 with normal +X; tube extends from x=0 to x=len_mm moving at -v_impact_ms.
fn cad_crash_box_tube(len_mm, w_mm, h_mm, wall_mm, nx, nperim_side, trigger_mm, mat_rec, striker_kg, v_impact_ms) {
    let ring = nperim_side * 4;
    let n_nodes = (nx + 1) * ring;
    let n_elems = nx * ring * 2;
    let n_hinges = n_elems * 2;
    let m = cad_crash_model_new(n_nodes + 4, n_elems + 4, n_hinges + 4);
    if !m { return 0; }
    let hw = f64_mul(w_mm, cad_f64_half());
    let hh = f64_mul(h_mm, cad_f64_half());
    let pi = cad_f64_pi();
    let ix = 0;
    while ix <= nx {
        let fx = f64_div(f64_from_i64(ix), f64_from_i64(nx));
        let x = f64_mul(fx, len_mm);
        // Sinusoidal crush-initiator dimple near front end.
        let trig = f64_mul(trigger_mm, f64_sin(f64_mul(f64_mul(f64_from_i64(2), pi), fx)));
        let s = 0;
        while s < ring {
            let side = s / nperim_side;
            let k = s % nperim_side;
            let u = f64_div(f64_from_i64(k), f64_from_i64(nperim_side));
            let y = 0; let z = 0;
            if side == 0 {
                y = f64_add(cad_f64_neg(hw), f64_mul(u, w_mm));
                z = f64_add(cad_f64_neg(hh), trig);
            } else if side == 1 {
                y = f64_sub(hw, trig);
                z = f64_add(cad_f64_neg(hh), f64_mul(u, h_mm));
            } else if side == 2 {
                y = f64_sub(hw, f64_mul(u, w_mm));
                z = f64_sub(hh, trig);
            } else {
                y = f64_add(cad_f64_neg(hw), trig);
                z = f64_sub(hh, f64_mul(u, h_mm));
            }
            let nid = cad_crash_add_node(m, x, y, z);
            store64(load64(m + 64) + nid * 24, cad_f64_neg(v_impact_ms));
            if ix == nx {
                store8(load64(m + 160) + nid, 1);
                let mp = load64(m + 88) + nid * 8;
                store64(mp, f64_add(load64(mp), f64_div(striker_kg, f64_from_i64(ring))));
            }
            s = s + 1;
        }
        ix = ix + 1;
    }
    ix = 0;
    while ix < nx {
        let s = 0;
        while s < ring {
            let sn = (s + 1) % ring;
            let a = ix * ring + s;
            let b = ix * ring + sn;
            let c = (ix + 1) * ring + sn;
            let d = (ix + 1) * ring + s;
            cad_crash_add_elem(m, a, b, c, wall_mm, mat_rec);
            cad_crash_add_elem(m, a, c, d, wall_mm, mat_rec);
            s = s + 1;
        }
        ix = ix + 1;
    }
    cad_crash_build_hinges(m);
    // Rigid impact wall at x = 0 facing +X.
    let wn = load64(m + 120);
    store64(wn + 0, cad_f64_one()); store64(wn + 8, 0); store64(wn + 16, 0);
    store64(m + 128, 0);
    let E_gpa = f64_mul(load64(mat_rec + 8), cad_f64_pow10(-3));
    store64(m + 136, f64_mul(cad_f64_half(), f64_mul(E_gpa, wall_mm)));
    store64(m + 168, 1);
    return m;
}

// Load an arbitrary indexed triangle mesh (verts_f64 in mm) as an elastoplastic shell.
// impact_axis: 0=X, 1=Y, 2=Z. Rigid wall placed at min coord with normal +axis.
fn cad_crash_from_mesh(verts_f64, nverts, tris_i64, ntris, wall_mm, mat_rec, impact_axis, v_impact_ms, striker_kg) {
    if !verts_f64 || !tris_i64 || nverts < 3 || ntris < 1 { return 0; }
    if impact_axis < 0 || impact_axis > 2 { impact_axis = 0; }
    let m = cad_crash_model_new(nverts + 4, ntris + 4, ntris * 2 + 4);
    if !m { return 0; }
    let min_c = load64(verts_f64 + impact_axis * 8);
    let max_c = min_c;
    let i = 0;
    while i < nverts {
        let p = verts_f64 + i * 24;
        let c = load64(p + impact_axis * 8);
        if f64_lt(c, min_c) { min_c = c; }
        if f64_gt(c, max_c) { max_c = c; }
        let nid = cad_crash_add_node(m, load64(p), load64(p + 8), load64(p + 16));
        store64(load64(m + 64) + (nid * 3 + impact_axis) * 8, cad_f64_neg(v_impact_ms));
        i = i + 1;
    }
    let t = 0;
    while t < ntris {
        let ia = load64(tris_i64 + (t * 3 + 0) * 8);
        let ib = load64(tris_i64 + (t * 3 + 1) * 8);
        let ic = load64(tris_i64 + (t * 3 + 2) * 8);
        if ia >= 0 && ib >= 0 && ic >= 0 && ia < nverts && ib < nverts && ic < nverts {
            cad_crash_add_elem(m, ia, ib, ic, wall_mm, mat_rec);
        }
        t = t + 1;
    }
    // Tag rear striker nodes within 5% of max_c along impact_axis.
    let span = f64_sub(max_c, min_c);
    let rear_thresh = f64_sub(max_c, f64_mul(span, cad_f64_frac(5, 100)));
    let scount = 0;
    i = 0;
    while i < nverts {
        if f64_ge(load64(verts_f64 + i * 24 + impact_axis * 8), rear_thresh) {
            store8(load64(m + 160) + i, 1);
            scount = scount + 1;
        }
        i = i + 1;
    }
    if scount > 0 && f64_gt(striker_kg, 0) {
        let dm = f64_div(striker_kg, f64_from_i64(scount));
        i = 0;
        while i < nverts {
            if load8(load64(m + 160) + i) {
                let mp = load64(m + 88) + i * 8;
                store64(mp, f64_add(load64(mp), dm));
            }
            i = i + 1;
        }
    }
    cad_crash_build_hinges(m);
    let wn = load64(m + 120);
    store64(wn + 0, 0); store64(wn + 8, 0); store64(wn + 16, 0);
    store64(wn + impact_axis * 8, cad_f64_one());
    store64(m + 128, min_c);
    let E_gpa = f64_mul(load64(mat_rec + 8), cad_f64_pow10(-3));
    store64(m + 136, f64_mul(cad_f64_half(), f64_mul(E_gpa, wall_mm)));
    store64(m + 168, 1);
    return m;
}
