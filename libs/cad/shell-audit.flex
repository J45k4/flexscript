// Solid-slab / wall-thickness audit for identifying un-hollowed CAD parts
// and estimating realistic thin-wall shell / pocketing mass savings.
import "mass.flex";

// out_audit (64 bytes):
//   +0   current_mass_kg (f64)
//   +8   effective_thickness_mm (f64) = 2*V / S
//   +16  fill_ratio (f64) = V / (dx*dy*dz)
//   +24  estimated_hollow_mass_kg (f64)
//   +32  estimated_savings_kg (f64)
//   +40  savings_pct (f64)
//   +48  solid_slab_candidate (i64: 1 or 0)
//   +56  recommendation (cstr: "keep", "hollow_extrusion", "pocket_and_rib", "shell_cavity")
fn cad_audit_part(solid_rec, rho_kg_m3, target_wall_mm, out_audit) {
    let i = 0;
    while i < 64 { store64(out_audit + i, 0); i = i + 8; }
    store64(out_audit + 56, "keep");
    if !solid_rec || !load64(solid_rec + 160) { return 0; }
    let vol = load64(solid_rec + 0);
    let area = load64(solid_rec + 8);
    if !f64_gt(vol, 0) || !f64_gt(area, 0) || !f64_gt(rho_kg_m3, 0) || !f64_gt(target_wall_mm, 0) {
        return 0;
    }
    let dx = f64_sub(load64(solid_rec + 64), load64(solid_rec + 40));
    let dy = f64_sub(load64(solid_rec + 72), load64(solid_rec + 48));
    let dz = f64_sub(load64(solid_rec + 80), load64(solid_rec + 56));
    // Sort extents descending: d1 >= d2 >= d3.
    let d1 = dx; let d2 = dy; let d3 = dz;
    if f64_lt(d1, d2) { let t = d1; d1 = d2; d2 = t; }
    if f64_lt(d2, d3) { let t = d2; d2 = d3; d3 = t; }
    if f64_lt(d1, d2) { let t = d1; d1 = d2; d2 = t; }
    let vbox = f64_mul(f64_mul(d1, d2), d3);
    let fill = 0;
    if f64_gt(vbox, 0) { fill = f64_div(vol, vbox); }
    let t_eff = f64_div(f64_mul(cad_f64_two(), vol), area);
    let scale = cad_f64_pow10(-9);
    let cur_kg = f64_mul(f64_mul(vol, rho_kg_m3), scale);
    let t_limit = f64_mul(cad_f64_frac(22, 10), target_wall_mm);
    let candidate = 0;
    let rec = "keep";
    let hollow_vol = vol;
    if f64_gt(t_eff, t_limit) && f64_gt(d3, t_limit) && f64_gt(fill, cad_f64_frac(35, 100)) {
        candidate = 1;
        // One-sided shell volume approximation bounded below current solid volume.
        hollow_vol = cad_f64_min(vol, f64_mul(area, target_wall_mm));
        if f64_gt(d2, 0) && f64_ge(f64_div(d1, d2), f64_from_i64(3)) {
            rec = "hollow_extrusion";
        } else if f64_gt(d3, 0) && f64_ge(f64_div(d2, d3), f64_from_i64(4)) {
            rec = "pocket_and_rib";
        } else {
            rec = "shell_cavity";
        }
    }
    let hol_kg = f64_mul(f64_mul(hollow_vol, rho_kg_m3), scale);
    let save_kg = f64_sub(cur_kg, hol_kg);
    if f64_lt(save_kg, 0) { save_kg = 0; }
    let save_pct = 0;
    if f64_gt(cur_kg, 0) { save_pct = f64_mul(f64_div(save_kg, cur_kg), f64_from_i64(100)); }
    store64(out_audit + 0, cur_kg);
    store64(out_audit + 8, t_eff);
    store64(out_audit + 16, fill);
    store64(out_audit + 24, hol_kg);
    store64(out_audit + 32, save_kg);
    store64(out_audit + 40, save_pct);
    store64(out_audit + 48, candidate);
    store64(out_audit + 56, rec);
    return 1;
}
