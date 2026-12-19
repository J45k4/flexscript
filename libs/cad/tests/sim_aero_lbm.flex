// Verify exact orthographic frontal area, EV range model, analytical Poiseuille channel flow,
// and 3D bluff-body cube drag in D3Q19 Smagorinsky LES LBM.
import "../aero-metrics.flex";
import "../lbm-cfd.flex";

fn make_box_aero(x0, y0, z0, x1, y1, z1, out_v, out_t) {
    let xs = cad_sim_alloc(16); let ys = cad_sim_alloc(16); let zs = cad_sim_alloc(16);
    store64(xs, x0); store64(xs + 8, x1);
    store64(ys, y0); store64(ys + 8, y1);
    store64(zs, z0); store64(zs + 8, z1);
    let idx = 0; let iz = 0;
    while iz < 2 {
        let iy = 0;
        while iy < 2 {
            let ix = 0;
            while ix < 2 {
                store64(out_v + idx * 24 + 0, load64(xs + ix * 8));
                store64(out_v + idx * 24 + 8, load64(ys + iy * 8));
                store64(out_v + idx * 24 + 16, load64(zs + iz * 8));
                idx = idx + 1; ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    cad_sim_free(xs, 16); cad_sim_free(ys, 16); cad_sim_free(zs, 16);
    let f = m_take(36 * 8); let k = 0;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 2); k = k + 1; store64(f + k * 8, 3); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 3); k = k + 1; store64(f + k * 8, 1); k = k + 1;
    store64(f + k * 8, 4); k = k + 1; store64(f + k * 8, 5); k = k + 1; store64(f + k * 8, 7); k = k + 1;
    store64(f + k * 8, 4); k = k + 1; store64(f + k * 8, 7); k = k + 1; store64(f + k * 8, 6); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 1); k = k + 1; store64(f + k * 8, 5); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 5); k = k + 1; store64(f + k * 8, 4); k = k + 1;
    store64(f + k * 8, 2); k = k + 1; store64(f + k * 8, 6); k = k + 1; store64(f + k * 8, 7); k = k + 1;
    store64(f + k * 8, 2); k = k + 1; store64(f + k * 8, 7); k = k + 1; store64(f + k * 8, 3); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 4); k = k + 1; store64(f + k * 8, 6); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 6); k = k + 1; store64(f + k * 8, 2); k = k + 1;
    store64(f + k * 8, 1); k = k + 1; store64(f + k * 8, 3); k = k + 1; store64(f + k * 8, 7); k = k + 1;
    store64(f + k * 8, 1); k = k + 1; store64(f + k * 8, 7); k = k + 1; store64(f + k * 8, 5); k = k + 1;
    let i = 0; while i < 36 { store64(out_t + i * 8, load64(f + i * 8)); i = i + 1; }
    return 1;
}

fn main() {
    // 1. Frontal area of 2000 x 1500 x 1200 mm box along X = 1.80 m^2.
    let v = cad_sim_alloc(8 * 24);
    let t = cad_sim_alloc(12 * 24);
    let dir = cad_sim_alloc(24);
    let ares = cad_sim_alloc(32);
    make_box_aero(0, 0, 0, f64_from_i64(2000), f64_from_i64(1500), f64_from_i64(1200), v, t);
    store64(dir + 0, cad_f64_one()); store64(dir + 8, 0); store64(dir + 16, 0);
    m_assert(cad_aero_frontal_area(v, 8, t, 12, dir, 256, ares), "frontal area x");
    let af_err = f64_div(cad_f64_abs(f64_sub(load64(ares + 8), cad_f64_frac(18, 10))), cad_f64_frac(18, 10));
    m_assert(f64_lt(af_err, cad_f64_frac(1, 100)), "frontal area 1.80 m^2");

    // 45-deg view of 1000 x 1000 x 1000 mm cube = sqrt(2) m^2.
    make_box_aero(0, 0, 0, f64_from_i64(1000), f64_from_i64(1000), f64_from_i64(1000), v, t);
    store64(dir + 0, cad_f64_one()); store64(dir + 8, cad_f64_one()); store64(dir + 16, 0);
    m_assert(cad_aero_frontal_area(v, 8, t, 12, dir, 256, ares), "frontal area 45");
    let rt2 = f64_sqrt(cad_f64_two());
    let af45_err = f64_div(cad_f64_abs(f64_sub(load64(ares + 8), rt2)), rt2);
    m_assert(f64_lt(af45_err, cad_f64_frac(2, 100)), "frontal area sqrt(2) m^2");
    cad_sim_free(v, 8 * 24); cad_sim_free(t, 12 * 24); cad_sim_free(dir, 24); cad_sim_free(ares, 32);

    // 2. EV energy & range estimator.
    let ev = cad_sim_alloc(64);
    m_assert(cad_aero_ev_range(cad_f64_frac(25, 100), cad_f64_two(), f64_from_i64(600),
                               cad_f64_frac(1, 100), cad_f64_frac(1225, 1000),
                               cad_f64_frac(88, 100), f64_from_i64(30), f64_from_i64(100), ev), "ev range");
    let vms = f64_div(f64_from_i64(100), cad_f64_frac(36, 10));
    let fa_exp = f64_mul(cad_f64_half(), f64_mul(cad_f64_frac(1225, 1000), f64_mul(cad_f64_half(), f64_mul(vms, vms))));
    let fr_exp = f64_mul(cad_f64_frac(1, 100), f64_mul(f64_from_i64(600), cad_f64_frac(980665, 100000)));
    let wh_exp = f64_div(f64_div(f64_mul(f64_add(fa_exp, fr_exp), vms), cad_f64_frac(88, 100)), f64_from_i64(100));
    m_assert(f64_lt(cad_f64_abs(f64_sub(load64(ev + 32), wh_exp)), cad_f64_pow10(-4)), "ev Wh/km exact");
    m_assert(f64_gt(load64(ev + 40), f64_from_i64(250)), "ev range > 250 km");
    cad_sim_free(ev, 64);

    // 3. Poiseuille channel flow test (periodic X, no-slip Y/Z walls, body force).
    let ch = cad_lbm_new(8, 10, 10, 0, cad_f64_frac(1, 6), 1);
    store64(ch + 72, 0); // pure laminar BGK for exact profile check
    store64(ch + 88, cad_f64_pow10(-4)); // gentle fx body force
    let m0 = cad_lbm_total_mass(ch);
    let f3 = cad_sim_alloc(24);
    let s = 0;
    while s < 140 { cad_lbm_step(ch, f3); s = s + 1; }
    let m1 = cad_lbm_total_mass(ch);
    let u_c = cad_sim_alloc(24); let u_w = cad_sim_alloc(24); let u_s = cad_sim_alloc(24);
    cad_lbm_sample(ch, 4, 5, 5, u_c);
    cad_lbm_sample(ch, 4, 0, 5, u_w);
    cad_lbm_sample(ch, 4, 9, 5, u_s);
    // Center faster than near-wall, symmetric, mass conserved.
    m_assert(f64_gt(load64(u_c), f64_mul(load64(u_w), cad_f64_frac(15, 10))), "Poiseuille center > wall");
    let sym = f64_div(cad_f64_abs(f64_sub(load64(u_w), load64(u_s))), cad_f64_max(load64(u_c), cad_f64_pow10(-9)));
    m_assert(f64_lt(sym, cad_f64_frac(5, 100)), "Poiseuille symmetric");
    let merr = f64_div(cad_f64_abs(f64_sub(m1, m0)), m0);
    m_assert(f64_lt(merr, cad_f64_pow10(-3)), "Poiseuille mass conserved");
    cad_sim_free(u_c, 24); cad_sim_free(u_w, 24); cad_sim_free(u_s, 24); cad_sim_free(f3, 24);
    cad_lbm_free(ch);

    // 4. 3D bluff-body cube drag in virtual wind tunnel (36 x 18 x 18, centered 6 x 6 x 6 cube).
    let wt = cad_lbm_new(36, 18, 18, cad_f64_frac(6, 100), cad_f64_frac(2, 1000), 0);
    let solid = load64(wt + 32);
    let iz = 6;
    while iz < 12 {
        let iy = 6;
        while iy < 12 {
            let ix = 10;
            while ix < 16 {
                store8(solid + (iz * 18 + iy) * 36 + ix, 1);
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    cad_lbm_recompute_af(wt);
    let lres = cad_sim_alloc(64);
    m_assert(cad_lbm_run(wt, 90, 20, cad_f64_one(), f64_from_i64(25), cad_f64_frac(1225, 1000), lres), "lbm run ok");
    m_assert(load64(lres + 56) == 1, "lbm converged");
    let cd = load64(lres + 0);
    let cl = load64(lres + 8);
    // Cube drag must be strongly positive in bluff-body range and lift symmetric near zero.
    m_assert(f64_gt(cd, cad_f64_frac(7, 10)) && f64_lt(cd, cad_f64_frac(25, 10)), "cube Cd physically bounded");
    m_assert(f64_lt(cad_f64_abs(cl), cad_f64_frac(15, 100)), "cube Cl symmetric near 0");
    m_assert(f64_gt(load64(lres + 40), 0), "positive wake velocity deficit");
    cad_sim_free(lres, 64);
    cad_lbm_free(wt);

    m_print(1, "PASS sim_aero_lbm\n");
    return 0;
}
