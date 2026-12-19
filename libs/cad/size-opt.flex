// Parametric sizing optimizer for 3D beam spaceframes.
// Minimizes total mass subject to stress SF, Euler buckling, max displacement,
// torsional stiffness, and manufacturing minWallMm bounds using FSD + OC updates.
import "beam-fea.flex";
import "section-props.flex";

// Group struct (72 bytes per group):
//   +0   profile_kind (i64: 0=hollow_rect, 1=round_tube)
//   +8   w_mm (or od_mm for round_tube)
//   +16  h_mm
//   +24  t_init_mm
//   +32  t_min_mm
//   +40  t_max_mm
//   +48  t_opt_mm (written on output)
//   +56  energy_scratch (internal)
//   +64  mass_scratch (internal)
//
// Spec struct (72 bytes):
//   +0   target_sf (f64, e.g. 2.0)
//   +8   target_buckling (f64, e.g. 2.5)
//   +16  min_kt_nm_deg (f64, 0 = disabled)
//   +24  max_disp_mm (f64, 0 = disabled)
//   +32  max_iter (i64, default 25)
//   +40  kt_front_L (i64)
//   +48  kt_front_R (i64)
//   +56  kt_rear_L (i64)
//   +64  kt_rear_R (i64)
//
// out_res (64 bytes):
//   +0   feasible (i64)
//   +8   baseline_mass_kg (f64)
//   +16  optimized_mass_kg (f64)
//   +24  mass_saved_pct (f64)
//   +32  final_kt (f64)
//   +40  final_min_sf (f64)
//   +48  final_min_buckling (f64)
//   +56  iterations (i64)

fn cad_sopt_apply_groups(m, groups, ngroups, t_vec) {
    let ne = load64(m + 16);
    let elems = load64(m + 56);
    let sec = cad_sim_alloc(160);
    let i = 0;
    while i < ne {
        let e = elems + i * 128;
        let gid = load64(e + 120);
        if gid >= 0 && gid < ngroups {
            let g = groups + gid * 72;
            let pk = load64(g + 0);
            let w = load64(g + 8);
            let h = load64(g + 16);
            let t = load64(t_vec + gid * 8);
            let ok = 0;
            if pk == 1 { ok = cad_sec_round_tube(w, t, sec); }
            else { ok = cad_sec_hollow_rect(w, h, t, sec); }
            if ok { cad_beam_update_elem_section(m, i, sec); }
        }
        i = i + 1;
    }
    cad_sim_free(sec, 160);
    return 1;
}

fn cad_sopt_run(m, groups, ngroups, spec, out_res) {
    let z = 0;
    while z < 64 { store64(out_res + z, 0); z = z + 8; }
    if !m || !groups || ngroups <= 0 || !spec { return 0; }
    let ne = load64(m + 16);
    let elems = load64(m + 56);
    let target_sf = load64(spec + 0);
    let target_buck = load64(spec + 8);
    let min_kt = load64(spec + 16);
    let max_disp = load64(spec + 24);
    let max_iter = load64(spec + 32);
    if max_iter < 1 { max_iter = 25; }
    if !f64_gt(target_sf, 0) { target_sf = cad_f64_two(); }
    if !f64_gt(target_buck, 0) { target_buck = cad_f64_two(); }
    let use_kt = f64_gt(min_kt, 0);

    let t_cur = cad_sim_alloc(ngroups * 8);
    let t_best = cad_sim_alloc(ngroups * 8);
    let t_req = cad_sim_alloc(ngroups * 8);
    let g_energy = cad_sim_alloc(ngroups * 8);
    let g_mass = cad_sim_alloc(ngroups * 8);
    let R9 = cad_sim_alloc(72);
    let fea = cad_sim_alloc(88);
    let kt_res = cad_sim_alloc(88);

    let i = 0;
    while i < ngroups {
        let g = groups + i * 72;
        store64(t_cur + i * 8, load64(g + 24));
        store64(t_best + i * 8, load64(g + 24));
        i = i + 1;
    }

    let base_mass = 0;
    let best_mass = cad_f64_pow10(18);
    let best_feasible = 0;
    let best_kt = 0; let best_sf = 0; let best_buck = 0;
    let scale_kg = cad_f64_pow10(-9);
    let iter = 0;
    let done = 0;
    while iter < max_iter && !done {
        cad_sopt_apply_groups(m, groups, ngroups, t_cur);
        if !cad_beam_solve(m, fea) {
            done = 1;
        } else {
            let cur_mass = load64(fea + 8);
            if iter == 0 { base_mass = cur_mass; }
            let cur_disp = load64(fea + 16);
            let cur_sf = load64(fea + 32);
            let cur_buck = load64(fea + 40);
            let cur_kt = 0;
            if use_kt {
                cur_kt = cad_beam_torsional_stiffness(m,
                    load64(spec + 40), load64(spec + 48),
                    load64(spec + 56), load64(spec + 64),
                    f64_from_i64(1000), kt_res);
                cad_beam_free_result_n(kt_res, ne);
            }
            let ok_sf = f64_ge(cur_sf, target_sf);
            let ok_buck = f64_ge(cur_buck, target_buck);
            let ok_disp = !f64_gt(max_disp, 0) || f64_le(cur_disp, max_disp);
            let ok_kt = !use_kt || f64_ge(cur_kt, min_kt);
            let feas = ok_sf && ok_buck && ok_disp && ok_kt;
            if feas && f64_lt(cur_mass, best_mass) {
                best_feasible = 1;
                best_mass = cur_mass;
                best_kt = cur_kt;
                best_sf = cur_sf;
                best_buck = cur_buck;
                cad_la_copy(t_best, t_cur, ngroups);
            } else if !best_feasible && iter == 0 {
                best_mass = cur_mass; best_kt = cur_kt; best_sf = cur_sf; best_buck = cur_buck;
                cad_la_copy(t_best, t_cur, ngroups);
            }
            // Accumulate per-group FSD required thickness, strain energy, and mass.
            cad_la_zero(g_energy, ngroups);
            cad_la_zero(g_mass, ngroups);
            i = 0;
            while i < ngroups {
                store64(t_req + i * 8, load64(groups + i * 72 + 32));
                i = i + 1;
            }
            let er_base = load64(fea + 64);
            let ei = 0;
            while ei < ne {
                let e = elems + ei * 128;
                let gid = load64(e + 120);
                if gid >= 0 && gid < ngroups {
                    let er = er_base + ei * 80;
                    let t_g = load64(t_cur + gid * 8);
                    let vm = load64(er + 48);
                    let lam = load64(er + 64);
                    let r_sig = f64_div(f64_mul(vm, target_sf), load64(e + 80));
                    let r_buck = f64_sqrt(f64_div(target_buck, cad_f64_max(lam, cad_f64_pow10(-6))));
                    let ratio = cad_f64_max(r_sig, r_buck);
                    let req = f64_mul(t_g, ratio);
                    if f64_gt(req, load64(t_req + gid * 8)) {
                        store64(t_req + gid * 8, req);
                    }
                    let ue = load64(er + 72);
                    store64(g_energy + gid * 8, f64_add(load64(g_energy + gid * 8), cad_f64_max(ue, 0)));
                    let L = cad_beam_frame(m, e, R9);
                    let emass = f64_mul(f64_mul(load64(e + 32), L), f64_mul(load64(e + 88), scale_kg));
                    store64(g_mass + gid * 8, f64_add(load64(g_mass + gid * 8), emass));
                }
                ei = ei + 1;
            }
            cad_beam_free_result_n(fea, ne);

            // Compute OC update: scale up if stiffness/disp violated, shed mass otherwise.
            let max_alpha = 0;
            i = 0;
            while i < ngroups {
                let gm = load64(g_mass + i * 8);
                let alpha = 0;
                if f64_gt(gm, 0) { alpha = f64_sqrt(f64_div(load64(g_energy + i * 8), gm)); }
                if f64_gt(alpha, max_alpha) { max_alpha = alpha; }
                i = i + 1;
            }
            let max_rel_change = 0;
            let need_stiff = (!ok_kt) || (!ok_disp);
            let stiff_ratio = cad_f64_one();
            if !ok_kt && f64_gt(cur_kt, 0) {
                stiff_ratio = cad_f64_max(stiff_ratio, f64_div(min_kt, cur_kt));
            }
            if !ok_disp && f64_gt(max_disp, 0) {
                stiff_ratio = cad_f64_max(stiff_ratio, f64_div(cur_disp, max_disp));
            }
            i = 0;
            while i < ngroups {
                let g = groups + i * 72;
                let t_min = load64(g + 32);
                let t_max = load64(g + 40);
                let t_old = load64(t_cur + i * 8);
                let t_target = cad_f64_clamp(load64(t_req + i * 8), t_min, t_max);
                let t_next = t_old;
                if need_stiff {
                    let eff = cad_f64_one();
                    if f64_gt(max_alpha, 0) && f64_gt(load64(g_mass + i * 8), 0) {
                        eff = f64_div(f64_sqrt(f64_div(load64(g_energy + i * 8), load64(g_mass + i * 8))), max_alpha);
                    }
                    let grow = f64_mul(f64_sub(stiff_ratio, cad_f64_one()), f64_add(cad_f64_half(), eff));
                    let cand = f64_mul(t_old, f64_add(cad_f64_one(), cad_f64_min(grow, cad_f64_frac(25, 100))));
                    t_next = cad_f64_max(t_target, cand);
                } else {
                    // Smooth step toward minimum feasible thickness.
                    t_next = f64_add(f64_mul(cad_f64_frac(35, 100), t_old), f64_mul(cad_f64_frac(65, 100), t_target));
                }
                let lo_mv = f64_mul(t_old, cad_f64_frac(75, 100));
                let hi_mv = f64_mul(t_old, cad_f64_frac(125, 100));
                t_next = cad_f64_clamp(t_next, cad_f64_max(t_min, lo_mv), cad_f64_min(t_max, hi_mv));
                let rel = f64_div(cad_f64_abs(f64_sub(t_next, t_old)), cad_f64_max(t_old, cad_f64_pow10(-6)));
                if f64_gt(rel, max_rel_change) { max_rel_change = rel; }
                store64(t_cur + i * 8, t_next);
                i = i + 1;
            }
            if iter >= 4 && feas && f64_lt(max_rel_change, cad_f64_frac(5, 1000)) {
                done = 1;
            }
        }
        iter = iter + 1;
    }

    // Write best solution back to groups and model.
    i = 0;
    while i < ngroups {
        store64(groups + i * 72 + 48, load64(t_best + i * 8));
        i = i + 1;
    }
    cad_sopt_apply_groups(m, groups, ngroups, t_best);
    let saved_pct = 0;
    if f64_gt(base_mass, 0) {
        saved_pct = f64_mul(f64_div(f64_sub(base_mass, best_mass), base_mass), f64_from_i64(100));
    }
    store64(out_res + 0, best_feasible);
    store64(out_res + 8, base_mass);
    store64(out_res + 16, best_mass);
    store64(out_res + 24, saved_pct);
    store64(out_res + 32, best_kt);
    store64(out_res + 40, best_sf);
    store64(out_res + 48, best_buck);
    store64(out_res + 56, iter);

    cad_sim_free(t_cur, ngroups * 8);
    cad_sim_free(t_best, ngroups * 8);
    cad_sim_free(t_req, ngroups * 8);
    cad_sim_free(g_energy, ngroups * 8);
    cad_sim_free(g_mass, ngroups * 8);
    cad_sim_free(R9, 72);
    cad_sim_free(fea, 88);
    cad_sim_free(kt_res, 88);
    return 1;
}
