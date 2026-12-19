// Engineering material database, exact closed-mesh surface area, volume, centroid,
// 3x3 inertia tensor (Tonon tetrahedron covariance), and parallel-axis combiner.
import "linalg.flex";

fn cad_mat_set(out, rho, E, nu, sy, su, Et, ef) {
    store64(out + 0, f64_from_i64(rho));
    store64(out + 8, f64_from_i64(E));
    store64(out + 16, nu);
    store64(out + 24, f64_from_i64(sy));
    store64(out + 32, f64_from_i64(su));
    store64(out + 40, f64_from_i64(Et));
    store64(out + 48, ef);
    store64(out + 56, 1);
    return 1;
}

// 64-byte record: [density_kg_m3, E_mpa, nu, yield_mpa, ult_mpa, Et_mpa, fracture_strain, valid]
fn cad_mat_lookup(name, out_rec) {
    let i = 0;
    while i < 64 { store64(out_rec + i, 0); i = i + 8; }
    if !name { return 0; }
    let n = m_len(name);
    if !n { return 0; }
    let key = m_slice(name, n);
    i = 0;
    while i < n {
        let c = load8(key + i);
        if c >= 65 && c <= 90 { store8(key + i, c + 32); }
        i = i + 1;
    }
    if m_eq(key, "aluminum") || m_eq(key, "aluminium")
        || m_eq(key, "aluminum 6061") || m_eq(key, "aluminum 6061-t6") || m_eq(key, "6061") {
        return cad_mat_set(out_rec, 2700, 68900, cad_f64_frac(33, 100), 276, 310, 689, cad_f64_frac(12, 100));
    }
    if m_eq(key, "aluminum 7075") || m_eq(key, "aluminum 7075-t6") {
        return cad_mat_set(out_rec, 2810, 71700, cad_f64_frac(33, 100), 503, 572, 717, cad_f64_frac(9, 100));
    }
    if m_eq(key, "aluminum 5052") {
        return cad_mat_set(out_rec, 2680, 70300, cad_f64_frac(33, 100), 193, 228, 500, cad_f64_frac(18, 100));
    }
    if m_eq(key, "steel") || m_eq(key, "mild steel") || m_eq(key, "a36") || m_eq(key, "spring steel") {
        return cad_mat_set(out_rec, 7850, 200000, cad_f64_frac(29, 100), 250, 400, 1200, cad_f64_frac(20, 100));
    }
    if m_eq(key, "chromoly") || m_eq(key, "4130") || m_eq(key, "4130 steel") {
        return cad_mat_set(out_rec, 7850, 205000, cad_f64_frac(29, 100), 460, 560, 1400, cad_f64_frac(18, 100));
    }
    if m_eq(key, "stainless steel") || m_eq(key, "stainless steel 304") || m_eq(key, "304 stainless") {
        return cad_mat_set(out_rec, 8000, 193000, cad_f64_frac(29, 100), 215, 505, 1500, cad_f64_frac(40, 100));
    }
    if m_eq(key, "stainless steel 316") || m_eq(key, "316 stainless") {
        return cad_mat_set(out_rec, 8000, 193000, cad_f64_frac(29, 100), 205, 515, 1500, cad_f64_frac(40, 100));
    }
    if m_eq(key, "titanium") || m_eq(key, "ti-6al-4v") {
        return cad_mat_set(out_rec, 4500, 114000, cad_f64_frac(34, 100), 880, 950, 1200, cad_f64_frac(10, 100));
    }
    if m_eq(key, "carbon fiber") || m_eq(key, "cfrp") {
        return cad_mat_set(out_rec, 1600, 70000, cad_f64_frac(10, 100), 550, 600, 500, cad_f64_frac(15, 1000));
    }
    if m_eq(key, "magnesium") || m_eq(key, "az31") {
        return cad_mat_set(out_rec, 1770, 45000, cad_f64_frac(35, 100), 200, 260, 400, cad_f64_frac(10, 100));
    }
    if m_eq(key, "cast iron") {
        return cad_mat_set(out_rec, 7200, 120000, cad_f64_frac(26, 100), 200, 250, 400, cad_f64_frac(1, 100));
    }
    if m_eq(key, "brass") {
        return cad_mat_set(out_rec, 8500, 100000, cad_f64_frac(34, 100), 200, 340, 800, cad_f64_frac(20, 100));
    }
    if m_eq(key, "copper") {
        return cad_mat_set(out_rec, 8960, 117000, cad_f64_frac(34, 100), 70, 220, 600, cad_f64_frac(30, 100));
    }
    if m_eq(key, "abs") || m_eq(key, "abs plastic") {
        return cad_mat_set(out_rec, 1040, 2300, cad_f64_frac(35, 100), 42, 46, 100, cad_f64_frac(8, 100));
    }
    if m_eq(key, "pla") || m_eq(key, "pla matte") {
        return cad_mat_set(out_rec, 1240, 3500, cad_f64_frac(36, 100), 55, 60, 100, cad_f64_frac(4, 100));
    }
    if m_eq(key, "petg") {
        return cad_mat_set(out_rec, 1270, 2100, cad_f64_frac(38, 100), 48, 52, 80, cad_f64_frac(12, 100));
    }
    if m_eq(key, "nylon") {
        return cad_mat_set(out_rec, 1150, 2800, cad_f64_frac(39, 100), 65, 75, 150, cad_f64_frac(20, 100));
    }
    if m_eq(key, "delrin") || m_eq(key, "pom") || m_eq(key, "acetal") {
        return cad_mat_set(out_rec, 1410, 3100, cad_f64_frac(35, 100), 68, 72, 120, cad_f64_frac(15, 100));
    }
    if m_eq(key, "fr4") || m_eq(key, "fr-4") {
        return cad_mat_set(out_rec, 1850, 22000, cad_f64_frac(14, 100), 280, 310, 200, cad_f64_frac(2, 100));
    }
    if m_eq(key, "polycarbonate") || m_eq(key, "pc") {
        return cad_mat_set(out_rec, 1200, 2400, cad_f64_frac(37, 100), 62, 68, 100, cad_f64_frac(15, 100));
    }
    if m_eq(key, "acrylic") || m_eq(key, "pmma") {
        return cad_mat_set(out_rec, 1180, 3100, cad_f64_frac(37, 100), 65, 70, 80, cad_f64_frac(3, 100));
    }
    if m_eq(key, "wood") {
        return cad_mat_set(out_rec, 600, 11000, cad_f64_frac(30, 100), 40, 50, 100, cad_f64_frac(2, 100));
    }
    if m_eq(key, "glass") {
        return cad_mat_set(out_rec, 2500, 70000, cad_f64_frac(22, 100), 50, 50, 0, cad_f64_frac(1, 1000));
    }
    return 0;
}

// Compute exact solid volume, surface area, centroid, AABB, and centroidal unit-density
// inertia tensor (mm^5) from a closed indexed triangle mesh (verts_f64 in mm).
// out_rec (200 bytes):
//   +0   volume_mm3
//   +8   area_mm2
//   +16  cx, +24 cy, +32 cz (mm)
//   +40  minx, +48 miny, +56 minz, +64 maxx, +72 maxy, +80 maxz (mm)
//   +88  Ixx, +96 Iyy, +104 Izz, +112 Ixy, +120 Ixz, +128 Iyz (unit density, mm^5)
//   +136 I1, +144 I2, +152 I3 (principal unit-density moments, mm^5)
//   +160 valid (1 or 0)
fn cad_mass_tri_solid(verts_f64, nverts, tris_i64, ntris, out_rec) {
    let z = 0;
    while z < 200 { store64(out_rec + z, 0); z = z + 8; }
    if !verts_f64 || !tris_i64 || nverts < 3 || ntris < 4 { return 0; }
    let i0 = load64(tris_i64);
    if i0 < 0 || i0 >= nverts { return 0; }
    let o = verts_f64 + i0 * 24;
    let ox = load64(o); let oy = load64(o + 8); let oz = load64(o + 16);
    let minx = ox; let miny = oy; let minz = oz;
    let maxx = ox; let maxy = oy; let maxz = oz;
    let vol6 = 0; let area2 = 0;
    let mx = 0; let my = 0; let mz = 0;
    let cxx = 0; let cyy = 0; let czz = 0;
    let cxy = 0; let cxz = 0; let cyz = 0;
    let two = cad_f64_two();
    let t = 0;
    while t < ntris {
        let ia = load64(tris_i64 + (t * 3 + 0) * 8);
        let ib = load64(tris_i64 + (t * 3 + 1) * 8);
        let ic = load64(tris_i64 + (t * 3 + 2) * 8);
        if ia < 0 || ib < 0 || ic < 0 || ia >= nverts || ib >= nverts || ic >= nverts {
            return 0;
        }
        let pa = verts_f64 + ia * 24;
        let pb = verts_f64 + ib * 24;
        let pc = verts_f64 + ic * 24;
        let k = 0;
        while k < 3 {
            let p = pa;
            if k == 1 { p = pb; } else if k == 2 { p = pc; }
            let px = load64(p); let py = load64(p + 8); let pz = load64(p + 16);
            if f64_lt(px, minx) { minx = px; } if f64_gt(px, maxx) { maxx = px; }
            if f64_lt(py, miny) { miny = py; } if f64_gt(py, maxy) { maxy = py; }
            if f64_lt(pz, minz) { minz = pz; } if f64_gt(pz, maxz) { maxz = pz; }
            k = k + 1;
        }
        let ax = f64_sub(load64(pa), ox); let ay = f64_sub(load64(pa + 8), oy); let az = f64_sub(load64(pa + 16), oz);
        let bx = f64_sub(load64(pb), ox); let by = f64_sub(load64(pb + 8), oy); let bz = f64_sub(load64(pb + 16), oz);
        let cx = f64_sub(load64(pc), ox); let cy = f64_sub(load64(pc + 8), oy); let cz = f64_sub(load64(pc + 16), oz);
        // Surface area contribution: ||(b - a) x (c - a)||
        let ux = f64_sub(bx, ax); let uy = f64_sub(by, ay); let uz = f64_sub(bz, az);
        let vx = f64_sub(cx, ax); let vy = f64_sub(cy, ay); let vz = f64_sub(cz, az);
        let nx = f64_sub(f64_mul(uy, vz), f64_mul(uz, vy));
        let ny = f64_sub(f64_mul(uz, vx), f64_mul(ux, vz));
        let nz = f64_sub(f64_mul(ux, vy), f64_mul(uy, vx));
        area2 = f64_add(area2, f64_sqrt(f64_add(f64_add(f64_mul(nx, nx), f64_mul(ny, ny)), f64_mul(nz, nz))));
        // Signed tet determinant: a . (b x c)
        let dx = f64_sub(f64_mul(by, cz), f64_mul(bz, cy));
        let dy = f64_sub(f64_mul(bz, cx), f64_mul(bx, cz));
        let dz = f64_sub(f64_mul(bx, cy), f64_mul(by, cx));
        let det = f64_add(f64_add(f64_mul(ax, dx), f64_mul(ay, dy)), f64_mul(az, dz));
        vol6 = f64_add(vol6, det);
        mx = f64_add(mx, f64_mul(det, f64_add(f64_add(ax, bx), cx)));
        my = f64_add(my, f64_mul(det, f64_add(f64_add(ay, by), cy)));
        mz = f64_add(mz, f64_mul(det, f64_add(f64_add(az, bz), cz)));
        // Exact canonical covariance integrals (weighted by det; divided by 120 / 120 below).
        let ax2 = f64_mul(ax, ax); let bx2 = f64_mul(bx, bx); let cx2 = f64_mul(cx, cx);
        let ay2 = f64_mul(ay, ay); let by2 = f64_mul(by, by); let cy2 = f64_mul(cy, cy);
        let az2 = f64_mul(az, az); let bz2 = f64_mul(bz, bz); let cz2 = f64_mul(cz, cz);
        cxx = f64_add(cxx, f64_mul(det, f64_add(f64_add(ax2, f64_add(bx2, cx2)),
            f64_add(f64_mul(ax, bx), f64_add(f64_mul(bx, cx), f64_mul(cx, ax))))));
        cyy = f64_add(cyy, f64_mul(det, f64_add(f64_add(ay2, f64_add(by2, cy2)),
            f64_add(f64_mul(ay, by), f64_add(f64_mul(by, cy), f64_mul(cy, ay))))));
        czz = f64_add(czz, f64_mul(det, f64_add(f64_add(az2, f64_add(bz2, cz2)),
            f64_add(f64_mul(az, bz), f64_add(f64_mul(bz, cz), f64_mul(cz, az))))));
        cxy = f64_add(cxy, f64_mul(det, f64_add(
            f64_mul(two, f64_add(f64_mul(ax, ay), f64_add(f64_mul(bx, by), f64_mul(cx, cy)))),
            f64_add(f64_add(f64_mul(ax, by), f64_mul(bx, ay)),
            f64_add(f64_add(f64_mul(bx, cy), f64_mul(cx, by)),
                    f64_add(f64_mul(cx, ay), f64_mul(ax, cy)))))));
        cxz = f64_add(cxz, f64_mul(det, f64_add(
            f64_mul(two, f64_add(f64_mul(ax, az), f64_add(f64_mul(bx, bz), f64_mul(cx, cz)))),
            f64_add(f64_add(f64_mul(ax, bz), f64_mul(bx, az)),
            f64_add(f64_add(f64_mul(bx, cz), f64_mul(cx, bz)),
                    f64_add(f64_mul(cx, az), f64_mul(ax, cz)))))));
        cyz = f64_add(cyz, f64_mul(det, f64_add(
            f64_mul(two, f64_add(f64_mul(ay, az), f64_add(f64_mul(by, bz), f64_mul(cy, cz)))),
            f64_add(f64_add(f64_mul(ay, bz), f64_mul(by, az)),
            f64_add(f64_add(f64_mul(by, cz), f64_mul(cy, bz)),
                    f64_add(f64_mul(cy, az), f64_mul(ay, cz)))))));
        t = t + 1;
    }
    if !f64_gt(vol6, 0) { return 0; }
    let vol = f64_div(vol6, f64_from_i64(6));
    let div4 = f64_mul(vol6, f64_from_i64(4));
    let lcx = f64_div(mx, div4);
    let lcy = f64_div(my, div4);
    let lcz = f64_div(mz, div4);
    // Note: diag covariance integral of canonical tet is det/60 for 2*(sum x_i^2 + sum x_i x_j)/120 = det/60?
    // Verify: for unit cube [0,1]^3, int x^2 dV = 1/3. Sum over 6 tets gives cxx_raw/60 = 1/3 -> factor is 1/60!
    // Wait: let's check a single tet (0, (1,0,0), (0,1,0), (0,0,1)), det=1, V=1/6.
    // Exact int_tet x^2 dV = 2! * 1! / (2+3)! = 2/120 = 1/60.
    // Our bracket for x: (1 + 0 + 0 + 0 + 0 + 0) = 1. So diag factor IS 1/60!
    // Off-diag exact int_tet xy dV = 1! * 1! / (2+3)! = 1/120.
    // Our bracket for xy: (2*0 + 1*1 + 0...) = 1. So off-diag factor IS 1/120!
    let d60 = f64_from_i64(60);
    let d120 = f64_from_i64(120);
    let c_xx = f64_sub(f64_div(cxx, d60), f64_mul(vol, f64_mul(lcx, lcx)));
    let c_yy = f64_sub(f64_div(cyy, d60), f64_mul(vol, f64_mul(lcy, lcy)));
    let c_zz = f64_sub(f64_div(czz, d60), f64_mul(vol, f64_mul(lcz, lcz)));
    let c_xy = f64_sub(f64_div(cxy, d120), f64_mul(vol, f64_mul(lcx, lcy)));
    let c_xz = f64_sub(f64_div(cxz, d120), f64_mul(vol, f64_mul(lcx, lcz)));
    let c_yz = f64_sub(f64_div(cyz, d120), f64_mul(vol, f64_mul(lcy, lcz)));
    let ixx = f64_add(c_yy, c_zz);
    let iyy = f64_add(c_xx, c_zz);
    let izz = f64_add(c_xx, c_yy);
    let ixy = cad_f64_neg(c_xy);
    let ixz = cad_f64_neg(c_xz);
    let iyz = cad_f64_neg(c_yz);
    store64(out_rec + 0, vol);
    store64(out_rec + 8, f64_mul(area2, cad_f64_half()));
    store64(out_rec + 16, f64_add(ox, lcx));
    store64(out_rec + 24, f64_add(oy, lcy));
    store64(out_rec + 32, f64_add(oz, lcz));
    store64(out_rec + 40, minx);
    store64(out_rec + 48, miny);
    store64(out_rec + 56, minz);
    store64(out_rec + 64, maxx);
    store64(out_rec + 72, maxy);
    store64(out_rec + 80, maxz);
    store64(out_rec + 88, ixx);
    store64(out_rec + 96, iyy);
    store64(out_rec + 104, izz);
    store64(out_rec + 112, ixy);
    store64(out_rec + 120, ixz);
    store64(out_rec + 128, iyz);
    let evecs = cad_sim_alloc(72);
    if evecs {
        cad_la_sym3_eigen(out_rec + 88, out_rec + 136, evecs);
        cad_sim_free(evecs, 72);
    }
    store64(out_rec + 160, 1);
    return 1;
}

// Accumulate a part's centroidal inertia tensor (kg*mm^2; may be 0 for point mass)
// shifted to asm_cg3 using the parallel-axis theorem.
fn cad_mass_inertia_combine(acc_I6, part_mass_kg, part_I6_kg_mm2, part_cg3, asm_cg3) {
    let rx = f64_sub(load64(part_cg3 + 0), load64(asm_cg3 + 0));
    let ry = f64_sub(load64(part_cg3 + 8), load64(asm_cg3 + 8));
    let rz = f64_sub(load64(part_cg3 + 16), load64(asm_cg3 + 16));
    let rx2 = f64_mul(rx, rx); let ry2 = f64_mul(ry, ry); let rz2 = f64_mul(rz, rz);
    let p_ixx = 0; let p_iyy = 0; let p_izz = 0;
    let p_ixy = 0; let p_ixz = 0; let p_iyz = 0;
    if part_I6_kg_mm2 {
        p_ixx = load64(part_I6_kg_mm2 + 0);
        p_iyy = load64(part_I6_kg_mm2 + 8);
        p_izz = load64(part_I6_kg_mm2 + 16);
        p_ixy = load64(part_I6_kg_mm2 + 24);
        p_ixz = load64(part_I6_kg_mm2 + 32);
        p_iyz = load64(part_I6_kg_mm2 + 40);
    }
    store64(acc_I6 + 0, f64_add(load64(acc_I6 + 0), f64_add(p_ixx, f64_mul(part_mass_kg, f64_add(ry2, rz2)))));
    store64(acc_I6 + 8, f64_add(load64(acc_I6 + 8), f64_add(p_iyy, f64_mul(part_mass_kg, f64_add(rx2, rz2)))));
    store64(acc_I6 + 16, f64_add(load64(acc_I6 + 16), f64_add(p_izz, f64_mul(part_mass_kg, f64_add(rx2, ry2)))));
    store64(acc_I6 + 24, f64_add(load64(acc_I6 + 24), f64_sub(p_ixy, f64_mul(part_mass_kg, f64_mul(rx, ry)))));
    store64(acc_I6 + 32, f64_add(load64(acc_I6 + 32), f64_sub(p_ixz, f64_mul(part_mass_kg, f64_mul(rx, rz)))));
    store64(acc_I6 + 40, f64_add(load64(acc_I6 + 40), f64_sub(p_iyz, f64_mul(part_mass_kg, f64_mul(ry, rz)))));
    return acc_I6;
}

// Compute principal moments (kg*mm^2), principal axes (3x3 row-major columns),
// and radii of gyration sqrt(I_k / m) (mm).
fn cad_mass_principal(I6_kg_mm2, mass_kg, out_I3, out_axes9, out_rgyr3) {
    if !cad_la_sym3_eigen(I6_kg_mm2, out_I3, out_axes9) { return 0; }
    if out_rgyr3 && f64_gt(mass_kg, 0) {
        let i = 0;
        while i < 3 {
            let val = f64_div(load64(out_I3 + i * 8), mass_kg);
            if f64_gt(val, 0) { store64(out_rgyr3 + i * 8, f64_sqrt(val)); }
            else { store64(out_rgyr3 + i * 8, 0); }
            i = i + 1;
        }
    }
    return 1;
}
