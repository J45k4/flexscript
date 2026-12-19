// 2D cross-section properties: Green's theorem polygon/multi-loop evaluator
// and exact analytical evaluators for structural profiles.
// Output struct cad_sec_props (160 bytes = 20 f64 words):
//   +0   area_mm2, +8 cx, +16 cy
//   +24  Ixx, +32 Iyy, +40 Ixy
//   +48  I1, +56 I2, +64 theta_rad
//   +72  Zx, +80 Zy, +88 J_mm4
//   +96  perim_outer, +104 perim_inner
//   +112 min_x, +120 max_x, +128 min_y, +136 max_y
//   +144 r_gx, +152 r_gy
import "linalg.flex";

fn cad_sec_finalize(out, area, cx, cy, ixx, iyy, ixy, J, po, pi_len, minx, maxx, miny, maxy) {
    let half = cad_f64_half();
    let avg = f64_mul(f64_add(ixx, iyy), half);
    let diff = f64_mul(f64_sub(ixx, iyy), half);
    let rad = f64_sqrt(f64_add(f64_mul(diff, diff), f64_mul(ixy, ixy)));
    let i1 = f64_add(avg, rad);
    let i2 = f64_sub(avg, rad);
    let theta = f64_mul(half, f64_atan2(f64_mul(cad_f64_neg(cad_f64_two()), ixy), f64_sub(ixx, iyy)));
    let cy_max = cad_f64_max(cad_f64_abs(f64_sub(maxy, cy)), cad_f64_abs(f64_sub(cy, miny)));
    let cx_max = cad_f64_max(cad_f64_abs(f64_sub(maxx, cx)), cad_f64_abs(f64_sub(cx, minx)));
    let zx = 0; let zy = 0;
    if f64_gt(cy_max, 0) { zx = f64_div(ixx, cy_max); }
    if f64_gt(cx_max, 0) { zy = f64_div(iyy, cx_max); }
    let rgx = 0; let rgy = 0;
    if f64_gt(area, 0) {
        if f64_gt(ixx, 0) { rgx = f64_sqrt(f64_div(ixx, area)); }
        if f64_gt(iyy, 0) { rgy = f64_sqrt(f64_div(iyy, area)); }
    }
    store64(out + 0, area);
    store64(out + 8, cx);
    store64(out + 16, cy);
    store64(out + 24, ixx);
    store64(out + 32, iyy);
    store64(out + 40, ixy);
    store64(out + 48, i1);
    store64(out + 56, i2);
    store64(out + 64, theta);
    store64(out + 72, zx);
    store64(out + 80, zy);
    store64(out + 88, J);
    store64(out + 96, po);
    store64(out + 104, pi_len);
    store64(out + 112, minx);
    store64(out + 120, maxx);
    store64(out + 128, miny);
    store64(out + 136, maxy);
    store64(out + 144, rgx);
    store64(out + 152, rgy);
    return 1;
}

// Each loop entry in `loops` is 16 bytes: [npts, pts_xy_f64_ptr].
// CCW outer loops have positive area, CW inner holes have negative area.
fn cad_sec_from_loops(loops, nloops, out_props) {
    let z = 0;
    while z < 160 { store64(out_props + z, 0); z = z + 8; }
    if !loops || nloops <= 0 { return 0; }
    let total_a = 0;
    let total_mx = 0; let total_my = 0;
    let total_ixx0 = 0; let total_iyy0 = 0; let total_ixy0 = 0;
    let perim_out = 0; let perim_in = 0;
    let area_out = 0; let area_in = 0;
    let n_out = 0; let n_in = 0;
    let minx = 0; let maxx = 0; let miny = 0; let maxy = 0;
    let have_bb = 0;
    let two = cad_f64_two();
    let d6 = f64_from_i64(6);
    let d12 = f64_from_i64(12);
    let d24 = f64_from_i64(24);
    let l = 0;
    while l < nloops {
        let npts = load64(loops + l * 16);
        let pts = load64(loops + l * 16 + 8);
        if npts >= 3 && pts {
            let la2 = 0; let lmx = 0; let lmy = 0;
            let lixx = 0; let liyy = 0; let lixy = 0;
            let lp = 0;
            let i = 0;
            while i < npts {
                let j = i + 1;
                if j == npts { j = 0; }
                let x0 = load64(pts + i * 16); let y0 = load64(pts + i * 16 + 8);
                let x1 = load64(pts + j * 16); let y1 = load64(pts + j * 16 + 8);
                if !have_bb { minx = x0; maxx = x0; miny = y0; maxy = y0; have_bb = 1; }
                else {
                    if f64_lt(x0, minx) { minx = x0; } if f64_gt(x0, maxx) { maxx = x0; }
                    if f64_lt(y0, miny) { miny = y0; } if f64_gt(y0, maxy) { maxy = y0; }
                }
                let cross = f64_sub(f64_mul(x0, y1), f64_mul(x1, y0));
                la2 = f64_add(la2, cross);
                lmx = f64_add(lmx, f64_mul(f64_add(x0, x1), cross));
                lmy = f64_add(lmy, f64_mul(f64_add(y0, y1), cross));
                lixx = f64_add(lixx, f64_mul(f64_add(f64_add(f64_mul(y0, y0), f64_mul(y0, y1)), f64_mul(y1, y1)), cross));
                liyy = f64_add(liyy, f64_mul(f64_add(f64_add(f64_mul(x0, x0), f64_mul(x0, x1)), f64_mul(x1, x1)), cross));
                lixy = f64_add(lixy, f64_mul(f64_add(
                    f64_add(f64_mul(x0, y1), f64_mul(x1, y0)),
                    f64_mul(two, f64_add(f64_mul(x0, y0), f64_mul(x1, y1)))
                ), cross));
                let dx = f64_sub(x1, x0); let dy = f64_sub(y1, y0);
                lp = f64_add(lp, f64_sqrt(f64_add(f64_mul(dx, dx), f64_mul(dy, dy))));
                i = i + 1;
            }
            let la = f64_mul(la2, cad_f64_half());
            if f64_gt(la, 0) {
                n_out = n_out + 1; area_out = f64_add(area_out, la); perim_out = f64_add(perim_out, lp);
            } else {
                n_in = n_in + 1; area_in = f64_add(area_in, cad_f64_abs(la)); perim_in = f64_add(perim_in, lp);
            }
            total_a = f64_add(total_a, la);
            total_mx = f64_add(total_mx, f64_div(lmx, d6));
            total_my = f64_add(total_my, f64_div(lmy, d6));
            total_ixx0 = f64_add(total_ixx0, f64_div(lixx, d12));
            total_iyy0 = f64_add(total_iyy0, f64_div(liyy, d12));
            total_ixy0 = f64_add(total_ixy0, f64_div(lixy, d24));
        }
        l = l + 1;
    }
    if !f64_gt(total_a, 0) { return 0; }
    let cx = f64_div(total_mx, total_a);
    let cy = f64_div(total_my, total_a);
    let ixx = f64_sub(total_ixx0, f64_mul(total_a, f64_mul(cy, cy)));
    let iyy = f64_sub(total_iyy0, f64_mul(total_a, f64_mul(cx, cx)));
    let ixy = f64_sub(total_ixy0, f64_mul(total_a, f64_mul(cx, cy)));
    let J = 0;
    if n_out == 1 && n_in == 1 && f64_gt(perim_out, 0) && f64_gt(perim_in, 0) {
        // Bredt thin-wall closed section formula using mean enclosed area and perimeter.
        let am = f64_mul(f64_add(area_out, area_in), cad_f64_half());
        let pm = f64_mul(f64_add(perim_out, perim_in), cad_f64_half());
        let teff = f64_div(total_a, pm);
        J = f64_div(f64_mul(f64_from_i64(4), f64_mul(f64_mul(am, am), teff)), pm);
    } else {
        // Saint-Venant compact solid approximation: A^4 / (40 * (Ixx + Iyy)).
        let ip = f64_add(ixx, iyy);
        if f64_gt(ip, 0) {
            let a2 = f64_mul(total_a, total_a);
            J = f64_div(f64_mul(a2, a2), f64_mul(f64_from_i64(40), ip));
        }
    }
    return cad_sec_finalize(out_props, total_a, cx, cy, ixx, iyy, ixy, J, perim_out, perim_in, minx, maxx, miny, maxy);
}

fn cad_sec_hollow_rect(w, h, t, out_props) {
    let two = cad_f64_two();
    let wi = f64_sub(w, f64_mul(two, t));
    let hi = f64_sub(h, f64_mul(two, t));
    if !f64_gt(w, 0) || !f64_gt(h, 0) || !f64_gt(t, 0) || !f64_gt(wi, 0) || !f64_gt(hi, 0) {
        return 0;
    }
    let d12 = f64_from_i64(12);
    let area = f64_sub(f64_mul(w, h), f64_mul(wi, hi));
    let ixx = f64_div(f64_sub(f64_mul(w, cad_f64_pow3(h)), f64_mul(wi, cad_f64_pow3(hi))), d12);
    let iyy = f64_div(f64_sub(f64_mul(h, cad_f64_pow3(w)), f64_mul(hi, cad_f64_pow3(wi))), d12);
    // Exact Bredt formula for rectangular hollow section.
    let bm = f64_sub(w, t);
    let hm = f64_sub(h, t);
    let J = f64_div(f64_mul(f64_mul(two, t), f64_mul(f64_mul(bm, bm), f64_mul(hm, hm))), f64_add(bm, hm));
    let po = f64_mul(two, f64_add(w, h));
    let pi_len = f64_mul(two, f64_add(wi, hi));
    let hw = f64_mul(w, cad_f64_half());
    let hh = f64_mul(h, cad_f64_half());
    return cad_sec_finalize(out_props, area, 0, 0, ixx, iyy, 0, J, po, pi_len,
        cad_f64_neg(hw), hw, cad_f64_neg(hh), hh);
}

fn cad_sec_round_tube(od, t, out_props) {
    let two = cad_f64_two();
    let id = f64_sub(od, f64_mul(two, t));
    if !f64_gt(od, 0) || !f64_gt(t, 0) || f64_lt(id, 0) { return 0; }
    let pi = cad_f64_pi();
    let od2 = f64_mul(od, od);
    let id2 = f64_mul(id, id);
    let area = f64_mul(f64_div(pi, f64_from_i64(4)), f64_sub(od2, id2));
    let ixx = f64_mul(f64_div(pi, f64_from_i64(64)), f64_sub(f64_mul(od2, od2), f64_mul(id2, id2)));
    let J = f64_mul(two, ixx);
    let r = f64_mul(od, cad_f64_half());
    return cad_sec_finalize(out_props, area, 0, 0, ixx, ixx, 0, J, f64_mul(pi, od), f64_mul(pi, id),
        cad_f64_neg(r), r, cad_f64_neg(r), r);
}

fn cad_sec_i_beam(w, h, tf, tw, out_props) {
    let two = cad_f64_two();
    let hw = f64_sub(h, f64_mul(two, tf));
    if !f64_gt(w, 0) || !f64_gt(h, 0) || !f64_gt(tf, 0) || !f64_gt(tw, 0) || !f64_gt(hw, 0) {
        return 0;
    }
    let d12 = f64_from_i64(12);
    let area = f64_add(f64_mul(two, f64_mul(w, tf)), f64_mul(hw, tw));
    let ixx = f64_div(f64_sub(f64_mul(w, cad_f64_pow3(h)), f64_mul(f64_sub(w, tw), cad_f64_pow3(hw))), d12);
    let iyy = f64_div(f64_add(f64_mul(two, f64_mul(tf, cad_f64_pow3(w))), f64_mul(hw, cad_f64_pow3(tw))), d12);
    let J = f64_div(f64_add(f64_mul(two, f64_mul(w, cad_f64_pow3(tf))), f64_mul(hw, cad_f64_pow3(tw))), f64_from_i64(3));
    let po = f64_add(f64_mul(f64_from_i64(4), w), f64_mul(two, f64_sub(h, tw)));
    let half_w = f64_mul(w, cad_f64_half());
    let half_h = f64_mul(h, cad_f64_half());
    return cad_sec_finalize(out_props, area, 0, 0, ixx, iyy, 0, J, po, 0,
        cad_f64_neg(half_w), half_w, cad_f64_neg(half_h), half_h);
}

fn cad_sec_c_channel(w, h, t, out_props) {
    let two = cad_f64_two();
    let hw = f64_sub(h, f64_mul(two, t));
    if !f64_gt(w, t) || !f64_gt(h, 0) || !f64_gt(t, 0) || !f64_gt(hw, 0) {
        return 0;
    }
    let d12 = f64_from_i64(12);
    let a_web = f64_mul(hw, t);
    let a_fl = f64_mul(w, t);
    let area = f64_add(a_web, f64_mul(two, a_fl));
    // Web outer face at x=0; flanges extend to x=w.
    let cx = f64_div(f64_add(f64_mul(a_web, f64_mul(t, cad_f64_half())), f64_mul(two, f64_mul(a_fl, f64_mul(w, cad_f64_half())))), area);
    let ixx = f64_div(f64_sub(f64_mul(w, cad_f64_pow3(h)), f64_mul(f64_sub(w, t), cad_f64_pow3(hw))), d12);
    let dw = f64_sub(f64_mul(t, cad_f64_half()), cx);
    let df = f64_sub(f64_mul(w, cad_f64_half()), cx);
    let iyy_web = f64_add(f64_div(f64_mul(hw, cad_f64_pow3(t)), d12), f64_mul(a_web, f64_mul(dw, dw)));
    let iyy_fl = f64_mul(two, f64_add(f64_div(f64_mul(t, cad_f64_pow3(w)), d12), f64_mul(a_fl, f64_mul(df, df))));
    let iyy = f64_add(iyy_web, iyy_fl);
    let J = f64_div(f64_mul(f64_add(hw, f64_mul(two, w)), cad_f64_pow3(t)), f64_from_i64(3));
    let po = f64_mul(two, f64_add(h, f64_mul(two, f64_sub(w, t))));
    let hh = f64_mul(h, cad_f64_half());
    return cad_sec_finalize(out_props, area, cx, 0, ixx, iyy, 0, J, po, 0,
        0, w, cad_f64_neg(hh), hh);
}

fn cad_sec_solid_rect(w, h, out_props) {
    if !f64_gt(w, 0) || !f64_gt(h, 0) { return 0; }
    let d12 = f64_from_i64(12);
    let area = f64_mul(w, h);
    let ixx = f64_div(f64_mul(w, cad_f64_pow3(h)), d12);
    let iyy = f64_div(f64_mul(h, cad_f64_pow3(w)), d12);
    let a = cad_f64_max(w, h);
    let b = cad_f64_min(w, h);
    let r = f64_div(b, a);
    let r2 = f64_mul(r, r);
    let r4 = f64_mul(r2, r2);
    let coef = f64_sub(cad_f64_frac(1, 3), f64_mul(f64_mul(cad_f64_frac(21, 100), r),
        f64_sub(cad_f64_one(), f64_div(r4, d12))));
    let J = f64_mul(f64_mul(a, cad_f64_pow3(b)), coef);
    let po = f64_mul(cad_f64_two(), f64_add(w, h));
    let hw = f64_mul(w, cad_f64_half());
    let hh = f64_mul(h, cad_f64_half());
    return cad_sec_finalize(out_props, area, 0, 0, ixx, iyy, 0, J, po, 0,
        cad_f64_neg(hw), hw, cad_f64_neg(hh), hh);
}

fn cad_sec_solid_circle(d, out_props) {
    return cad_sec_round_tube(d, f64_mul(d, cad_f64_half()), out_props);
}
