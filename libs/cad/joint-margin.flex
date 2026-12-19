// Bolted, welded, and adhesive joint margin checks from reaction forces / moments.
import "linalg.flex";

// out_res (48 bytes): [u_tension, u_shear, u_bearing, u_combined, safety_factor, passed(i64)]
fn cad_joint_check_bolt(F_axial_N, F_shear_N, bolt_dia_mm, proof_mpa, n_bolts, n_shear_planes, plate_thick_mm, plate_yield_mpa, out_res) {
    let z = 0;
    while z < 48 { store64(out_res + z, 0); z = z + 8; }
    if n_bolts < 1 || n_shear_planes < 1 || !f64_gt(bolt_dia_mm, 0) || !f64_gt(proof_mpa, 0) {
        return 0;
    }
    let nb = f64_from_i64(n_bolts);
    let ns = f64_from_i64(n_shear_planes);
    let d_eff = f64_mul(cad_f64_frac(85, 100), bolt_dia_mm);
    let qtr_pi = f64_div(cad_f64_pi(), f64_from_i64(4));
    let At = f64_mul(qtr_pi, f64_mul(d_eff, d_eff));
    let As = f64_mul(qtr_pi, f64_mul(bolt_dia_mm, bolt_dia_mm));
    let tau_allow = f64_mul(cad_f64_frac(577, 1000), proof_mpa);
    let sig_t = f64_div(cad_f64_abs(F_axial_N), f64_mul(nb, At));
    let tau_s = f64_div(cad_f64_abs(F_shear_N), f64_mul(f64_mul(nb, ns), As));
    let u_t = f64_div(sig_t, proof_mpa);
    let u_s = f64_div(tau_s, tau_allow);
    let u_b = 0;
    if f64_gt(plate_thick_mm, 0) && f64_gt(plate_yield_mpa, 0) {
        let brg_allow = f64_mul(cad_f64_frac(15, 10), plate_yield_mpa);
        let sig_b = f64_div(cad_f64_abs(F_shear_N), f64_mul(nb, f64_mul(bolt_dia_mm, plate_thick_mm)));
        u_b = f64_div(sig_b, brg_allow);
    }
    let u_comb = f64_sqrt(f64_add(f64_mul(u_t, u_t), f64_mul(u_s, u_s)));
    let u_gov = cad_f64_max(u_comb, u_b);
    let sf = f64_from_i64(999);
    if f64_gt(u_gov, cad_f64_pow10(-9)) {
        sf = cad_f64_min(f64_div(cad_f64_one(), u_gov), f64_from_i64(999));
    }
    let passed = f64_ge(sf, cad_f64_frac(15, 10));
    store64(out_res + 0, u_t);
    store64(out_res + 8, u_s);
    store64(out_res + 16, u_b);
    store64(out_res + 24, u_comb);
    store64(out_res + 32, sf);
    store64(out_res + 40, passed);
    return 1;
}

// out_res (40 bytes): [throat_area_mm2, tau_direct_mpa, tau_bend_mpa, safety_factor, passed(i64)]
fn cad_joint_check_weld(F_axial_N, F_shear_N, M_Nmm, throat_mm, weld_len_mm, weld_allow_mpa, out_res) {
    let z = 0;
    while z < 40 { store64(out_res + z, 0); z = z + 8; }
    if !f64_gt(throat_mm, 0) || !f64_gt(weld_len_mm, 0) || !f64_gt(weld_allow_mpa, 0) {
        return 0;
    }
    let teff = f64_mul(cad_f64_frac(7071, 10000), throat_mm);
    let Aw = f64_mul(teff, weld_len_mm);
    let Zw = f64_div(f64_mul(Aw, weld_len_mm), f64_from_i64(6));
    let f_res = f64_sqrt(f64_add(f64_mul(F_axial_N, F_axial_N), f64_mul(F_shear_N, F_shear_N)));
    let tau_dir = f64_div(f_res, Aw);
    let tau_b = f64_div(cad_f64_abs(M_Nmm), Zw);
    let tau_tot = f64_sqrt(f64_add(f64_mul(tau_dir, tau_dir), f64_mul(tau_b, tau_b)));
    let sf = f64_from_i64(999);
    if f64_gt(tau_tot, cad_f64_pow10(-9)) {
        sf = cad_f64_min(f64_div(weld_allow_mpa, tau_tot), f64_from_i64(999));
    }
    store64(out_res + 0, Aw);
    store64(out_res + 8, tau_dir);
    store64(out_res + 16, tau_b);
    store64(out_res + 24, sf);
    store64(out_res + 32, f64_ge(sf, cad_f64_frac(15, 10)));
    return 1;
}

// out_res (32 bytes): [u_shear, u_peel, safety_factor, passed(i64)]
fn cad_joint_check_adhesive(F_shear_N, F_peel_N, bond_area_mm2, tau_allow_mpa, peel_allow_mpa, out_res) {
    let z = 0;
    while z < 32 { store64(out_res + z, 0); z = z + 8; }
    if !f64_gt(bond_area_mm2, 0) || !f64_gt(tau_allow_mpa, 0) || !f64_gt(peel_allow_mpa, 0) {
        return 0;
    }
    let u_s = f64_div(f64_div(cad_f64_abs(F_shear_N), bond_area_mm2), tau_allow_mpa);
    let u_p = f64_div(f64_div(cad_f64_abs(F_peel_N), bond_area_mm2), peel_allow_mpa);
    let u_gov = f64_sqrt(f64_add(f64_mul(u_s, u_s), f64_mul(u_p, u_p)));
    let sf = f64_from_i64(999);
    if f64_gt(u_gov, cad_f64_pow10(-9)) {
        sf = cad_f64_min(f64_div(cad_f64_one(), u_gov), f64_from_i64(999));
    }
    store64(out_res + 0, u_s);
    store64(out_res + 8, u_p);
    store64(out_res + 16, sf);
    store64(out_res + 24, f64_ge(sf, f64_from_i64(2)));
    return 1;
}
