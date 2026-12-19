// Exact orthographic projected frontal area (bitmask scanline rasterizer)
// and steady-state EV aerodynamic energy consumption / range estimator.
import "linalg.flex";

// Build orthonormal basis (u, v) perpendicular to unit direction d.
fn cad_aero_basis(d3, u3, v3) {
    let dx = load64(d3); let dy = load64(d3 + 8); let dz = load64(d3 + 16);
    let dl = f64_sqrt(f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz)));
    if !f64_gt(dl, 0) { dx = cad_f64_one(); dy = 0; dz = 0; }
    else { dx = f64_div(dx, dl); dy = f64_div(dy, dl); dz = f64_div(dz, dl); }
    let rx = 0; let ry = 0; let rz = cad_f64_one();
    if f64_gt(cad_f64_abs(dz), cad_f64_frac(95, 100)) {
        rx = 0; ry = cad_f64_one(); rz = 0;
    }
    let ux = f64_sub(f64_mul(ry, dz), f64_mul(rz, dy));
    let uy = f64_sub(f64_mul(rz, dx), f64_mul(rx, dz));
    let uz = f64_sub(f64_mul(rx, dy), f64_mul(ry, dx));
    let ul = f64_sqrt(f64_add(f64_add(f64_mul(ux, ux), f64_mul(uy, uy)), f64_mul(uz, uz)));
    ux = f64_div(ux, ul); uy = f64_div(uy, ul); uz = f64_div(uz, ul);
    let vx = f64_sub(f64_mul(dy, uz), f64_mul(dz, uy));
    let vy = f64_sub(f64_mul(dz, ux), f64_mul(dx, uz));
    let vz = f64_sub(f64_mul(dx, uy), f64_mul(dy, ux));
    store64(u3 + 0, ux); store64(u3 + 8, uy); store64(u3 + 16, uz);
    store64(v3 + 0, vx); store64(v3 + 8, vy); store64(v3 + 16, vz);
    return 1;
}

// out_res (32 bytes): [frontal_area_mm2, frontal_area_m2, proj_width_mm, proj_height_mm]
fn cad_aero_frontal_area(verts_f64, nverts, tris_i64, ntris, dir3, grid_res, out_res) {
    let z = 0;
    while z < 32 { store64(out_res + z, 0); z = z + 8; }
    if !verts_f64 || !tris_i64 || nverts < 3 || ntris < 1 { return 0; }
    if grid_res < 32 { grid_res = 256; }
    if grid_res > 1024 { grid_res = 1024; }
    let u3 = cad_sim_alloc(24);
    let v3 = cad_sim_alloc(24);
    cad_aero_basis(dir3, u3, v3);
    let ux = load64(u3); let uy = load64(u3 + 8); let uz = load64(u3 + 16);
    let vx = load64(v3); let vy = load64(v3 + 8); let vz = load64(v3 + 16);
    let proj = cad_sim_alloc(nverts * 16);
    if !proj { cad_sim_free(u3, 24); cad_sim_free(v3, 24); return 0; }
    let umin = 0; let umax = 0; let vmin = 0; let vmax = 0;
    let i = 0;
    while i < nverts {
        let p = verts_f64 + i * 24;
        let px = load64(p); let py = load64(p + 8); let pz = load64(p + 16);
        let pu = f64_add(f64_add(f64_mul(px, ux), f64_mul(py, uy)), f64_mul(pz, uz));
        let pv = f64_add(f64_add(f64_mul(px, vx), f64_mul(py, vy)), f64_mul(pz, vz));
        store64(proj + i * 16 + 0, pu);
        store64(proj + i * 16 + 8, pv);
        if i == 0 { umin = pu; umax = pu; vmin = pv; vmax = pv; }
        else {
            if f64_lt(pu, umin) { umin = pu; } if f64_gt(pu, umax) { umax = pu; }
            if f64_lt(pv, vmin) { vmin = pv; } if f64_gt(pv, vmax) { vmax = pv; }
        }
        i = i + 1;
    }
    let du = f64_sub(umax, umin);
    let dv = f64_sub(vmax, vmin);
    if !f64_gt(du, 0) || !f64_gt(dv, 0) {
        cad_sim_free(proj, nverts * 16); cad_sim_free(u3, 24); cad_sim_free(v3, 24);
        return 0;
    }
    let res_f = f64_from_i64(grid_res);
    let cell_u = f64_div(du, res_f);
    let cell_v = f64_div(dv, res_f);
    let mask_bytes = grid_res * grid_res;
    let mask = cad_sim_alloc(mask_bytes);
    if !mask {
        cad_sim_free(proj, nverts * 16); cad_sim_free(u3, 24); cad_sim_free(v3, 24);
        return 0;
    }
    let half = cad_f64_half();
    let inv_cu = f64_div(cad_f64_one(), cell_u);
    let inv_cv = f64_div(cad_f64_one(), cell_v);
    let filled = 0;
    let t = 0;
    while t < ntris {
        let ia = load64(tris_i64 + (t * 3 + 0) * 8);
        let ib = load64(tris_i64 + (t * 3 + 1) * 8);
        let ic = load64(tris_i64 + (t * 3 + 2) * 8);
        let au = load64(proj + ia * 16); let av = load64(proj + ia * 16 + 8);
        let bu = load64(proj + ib * 16); let bv = load64(proj + ib * 16 + 8);
        let cu = load64(proj + ic * 16); let cv = load64(proj + ic * 16 + 8);
        let area = f64_sub(f64_mul(f64_sub(bu, au), f64_sub(cv, av)), f64_mul(f64_sub(bv, av), f64_sub(cu, au)));
        if f64_gt(cad_f64_abs(area), 0) {
            if f64_lt(area, 0) {
                let tu = bu; let tv = bv; bu = cu; bv = cv; cu = tu; cv = tv;
            }
            let tu0 = cad_f64_min(au, cad_f64_min(bu, cu));
            let tu1 = cad_f64_max(au, cad_f64_max(bu, cu));
            let tv0 = cad_f64_min(av, cad_f64_min(bv, cv));
            let tv1 = cad_f64_max(av, cad_f64_max(bv, cv));
            let ix0 = f64_to_i64_trunc(f64_mul(f64_sub(tu0, umin), inv_cu));
            let ix1 = f64_to_i64_trunc(f64_mul(f64_sub(tu1, umin), inv_cu));
            let iy0 = f64_to_i64_trunc(f64_mul(f64_sub(tv0, vmin), inv_cv));
            let iy1 = f64_to_i64_trunc(f64_mul(f64_sub(tv1, vmin), inv_cv));
            if ix0 < 0 { ix0 = 0; } if ix1 >= grid_res { ix1 = grid_res - 1; }
            if iy0 < 0 { iy0 = 0; } if iy1 >= grid_res { iy1 = grid_res - 1; }
            let iy = iy0;
            while iy <= iy1 {
                let py = f64_add(vmin, f64_mul(f64_add(f64_from_i64(iy), half), cell_v));
                let row_off = iy * grid_res;
                let ix = ix0;
                while ix <= ix1 {
                    if !load8(mask + row_off + ix) {
                        let px = f64_add(umin, f64_mul(f64_add(f64_from_i64(ix), half), cell_u));
                        let e0 = f64_sub(f64_mul(f64_sub(bu, au), f64_sub(py, av)), f64_mul(f64_sub(bv, av), f64_sub(px, au)));
                        let e1 = f64_sub(f64_mul(f64_sub(cu, bu), f64_sub(py, bv)), f64_mul(f64_sub(cv, bv), f64_sub(px, bu)));
                        let e2 = f64_sub(f64_mul(f64_sub(au, cu), f64_sub(py, cv)), f64_mul(f64_sub(av, cv), f64_sub(px, cu)));
                        if !f64_lt(e0, 0) && !f64_lt(e1, 0) && !f64_lt(e2, 0) {
                            store8(mask + row_off + ix, 1);
                            filled = filled + 1;
                        }
                    }
                    ix = ix + 1;
                }
                iy = iy + 1;
            }
        }
        t = t + 1;
    }
    let area_mm2 = f64_mul(f64_from_i64(filled), f64_mul(cell_u, cell_v));
    let area_m2 = f64_mul(area_mm2, cad_f64_pow10(-6));
    store64(out_res + 0, area_mm2);
    store64(out_res + 8, area_m2);
    store64(out_res + 16, du);
    store64(out_res + 24, dv);
    cad_sim_free(mask, mask_bytes);
    cad_sim_free(proj, nverts * 16);
    cad_sim_free(u3, 24); cad_sim_free(v3, 24);
    return 1;
}

// Steady-state EV energy consumption and range model.
// out_ev (64 bytes): [f_aero_N, f_roll_N, p_wheel_W, p_bat_W, wh_per_km, range_km, aero_share_pct, cda_m2]
fn cad_aero_ev_range(cd, af_m2, mass_kg, crr, rho_air, eff_dt, battery_kwh, speed_kmh, out_ev) {
    let z = 0;
    while z < 64 { store64(out_ev + z, 0); z = z + 8; }
    if !f64_gt(speed_kmh, 0) || !f64_gt(eff_dt, 0) { return 0; }
    let v = f64_div(speed_kmh, cad_f64_frac(36, 10));
    let cda = f64_mul(cd, af_m2);
    let f_aero = f64_mul(cad_f64_half(), f64_mul(rho_air, f64_mul(cda, f64_mul(v, v))));
    let g = cad_f64_frac(980665, 100000);
    let f_roll = f64_mul(crr, f64_mul(mass_kg, g));
    let f_tot = f64_add(f_aero, f_roll);
    let p_wheel = f64_mul(f_tot, v);
    let p_bat = f64_div(p_wheel, eff_dt);
    let wh_km = f64_div(p_bat, speed_kmh);
    let range_km = 0;
    if f64_gt(wh_km, 0) { range_km = f64_div(f64_mul(battery_kwh, f64_from_i64(1000)), wh_km); }
    let share = 0;
    if f64_gt(f_tot, 0) { share = f64_mul(f64_div(f_aero, f_tot), f64_from_i64(100)); }
    store64(out_ev + 0, f_aero);
    store64(out_ev + 8, f_roll);
    store64(out_ev + 16, p_wheel);
    store64(out_ev + 24, p_bat);
    store64(out_ev + 32, wh_km);
    store64(out_ev + 40, range_km);
    store64(out_ev + 48, share);
    store64(out_ev + 56, cda);
    return 1;
}
