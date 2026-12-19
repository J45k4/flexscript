// Verify native RDNA4 (gfx1201) GPU D3Q19 TRT+Smagorinsky LBM CFD and
// conservative surface-fill hollow-shell voxelizer on real AMD GPU hardware.
import "../lbm-gpu.flex";

fn p_str(s) {
    let n = 0; while load8(s + n) { n = n + 1; }
    return syscall(1, 1, s, n, 0, 0, 0);
}
fn p_i64(v) {
    let b = alloc(32); let neg = 0;
    if v < 0 { neg = 1; v = -v; }
    let i = 31; store8(b + i, 10); i = i - 1;
    if v == 0 { store8(b + i, 48); i = i - 1; }
    while v > 0 { store8(b + i, 48 + (v % 10)); v = v / 10; i = i - 1; }
    if neg { store8(b + i, 45); i = i - 1; }
    syscall(1, 1, b + i + 1, 31 - i, 0, 0, 0);
    syscall(11, b, 32, 0, 0, 0, 0);
    return 0;
}
fn rdna_assert(ok, msg) {
    if !ok {
        p_str("FAIL: ");
        p_str(msg);
        p_str("\n");
        hsa_close();
        syscall(231, 1, 0, 0, 0, 0, 0);
    }
    return 0;
}
fn p_milli(label, val_f64) {
    p_str(label);
    let scaled = f64_to_i64_round(f64_mul(val_f64, f64_from_i64(1000)));
    p_i64(scaled);
    return 0;
}

fn fill_cfg(cfg, nx, ny, nz, steps, avg, wall_mode, hsaco_dir) {
    let i = 0; while i < 136 { store64(cfg + i, 0); i = i + 8; }
    store64(cfg + 0, nx);
    store64(cfg + 8, ny);
    store64(cfg + 16, nz);
    store64(cfg + 24, steps);
    store64(cfg + 32, avg);
    store64(cfg + 40, f64_from_i64(28));              // 28 m/s (~100 km/h)
    store64(cfg + 48, cad_f64_frac(1225, 1000));      // 1.225 kg/m^3
    store64(cfg + 56, cad_f64_frac(15, 1000000));     // 1.5e-5 m^2/s
    store64(cfg + 64, 1);
    store64(cfg + 72, wall_mode);
    store64(cfg + 80, 0);
    store64(cfg + 88, hsaco_dir);
    return 0;
}

fn make_box_tris(x0, y0, z0, x1, y1, z1, out_v, out_t) {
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
    let hsaco_dir = "/tmp/lbm_kernels";
    // 1. Hollow thin-shell surface-fill voxelizer test (closed box seals interior, exterior stays open).
    let nx = 24; let ny = 24; let nz = 24;
    let occ = cad_sim_alloc(nx * ny * nz + 8);
    let bv = cad_sim_alloc(8 * 24);
    let bt = cad_sim_alloc(12 * 24);
    make_box_tris(f64_from_i64(6), f64_from_i64(6), f64_from_i64(6), f64_from_i64(18), f64_from_i64(18), f64_from_i64(18), bv, bt);
    cad_vox_surface_fill_u8(nx, ny, nz, 0, 0, 0, cad_f64_one(), occ, bv, 8, bt, 12);
    // Center (12,12,12) must be sealed solid, corner (2,2,2) must be open air.
    rdna_assert(load8(occ + (12 * ny + 12) * nx + 12) == 1, "surface fill seals interior");
    rdna_assert(load8(occ + (2 * ny + 2) * nx + 2) == 0, "surface fill leaves exterior open");
    cad_sim_free(occ, nx * ny * nz + 8);
    cad_sim_free(bv, 8 * 24); cad_sim_free(bt, 12 * 24);
    p_str("1. surface_fill OK\n");

    rdna_assert(cad_lbm_gpu_available(hsaco_dir), "RDNA4 GPU HSA available");
    let cfg = cad_sim_alloc(136);
    let res = cad_sim_alloc(128);

    // 2. Empty tunnel freestream test (64x32x32, 200 steps).
    let n2 = 64 * 32 * 32;
    let empty = cad_sim_alloc(n2 + 8);
    fill_cfg(cfg, 64, 32, 32, 200, 20, 0, hsaco_dir);
    rdna_assert(cad_lbm_gpu_run_solid(64, 32, 32, f64_from_i64(50), empty, cfg, res), "empty tunnel converged");
    p_milli("empty Cd*1000=", load64(res + 0));
    p_milli("empty wake*1000=", load64(res + 32));
    p_milli("empty MLUPS*1000=", load64(res + 56));
    rdna_assert(f64_lt(cad_f64_abs(load64(res + 0)), cad_f64_pow10(-4)), "empty tunnel zero Cd");
    rdna_assert(f64_lt(cad_f64_abs(load64(res + 32)), cad_f64_frac(5, 100)), "empty tunnel zero wake deficit");
    cad_sim_free(empty, n2 + 8);
    p_str("2. freestream OK\n");

    // 3. Bluff cube (48x24x24, 140 steps, 8x8x8 centered cube).
    let n3 = 48 * 24 * 24;
    let cube = cad_sim_alloc(n3 + 8);
    let iz = 8; while iz < 16 {
        let iy = 8; while iy < 16 {
            let ix = 14; while ix < 22 {
                store8(cube + (iz * 24 + iy) * 48 + ix, 1);
                ix = ix + 1;
            } iy = iy + 1;
        } iz = iz + 1;
    }
    fill_cfg(cfg, 48, 24, 24, 300, 100, 0, hsaco_dir);
    rdna_assert(cad_lbm_gpu_run_solid(48, 24, 24, f64_from_i64(50), cube, cfg, res), "cube converged");
    let cd_cube = load64(res + 0); let cl_cube = load64(res + 8); let wake_cube = load64(res + 32);
    p_milli("cube Cd*1000=", cd_cube);
    p_milli("cube Cl*1000=", cl_cube);
    p_milli("cube wake*1000=", wake_cube);
    rdna_assert(f64_gt(cd_cube, cad_f64_frac(1, 10)), "cube positive Cd");
    rdna_assert(f64_lt(cad_f64_abs(cl_cube), cad_f64_frac(1, 10)), "cube symmetric ~0 Cl");
    rdna_assert(f64_gt(wake_cube, cad_f64_frac(1, 5)), "cube wake deficit > 0.2");
    cad_sim_free(cube, n3 + 8);
    p_str("3. cube drag OK\n");

    // 4. Shape ranking on RX 9070 XT: 128x64x64, 1200 steps -> 0 < Cd(teardrop) < Cd(sphere) < Cd(plate)
    let sx = 128; let sy = 64; let sz = 64;
    let sn = sx * sy * sz;
    let solid = cad_sim_alloc(sn + 8);
    let cy = 32; let cz = 32;
    let rad = 11; let rad2 = rad * rad;

    // 4a. Flat plate perpendicular to flow (thickness 3 cells).
    let i = 0; while i < sn { store8(solid + i, 0); i = i + 1; }
    let iy = 0;
    iz = cz - rad; while iz <= cz + rad {
        iy = cy - rad; while iy <= cy + rad {
            if (iy - cy) * (iy - cy) + (iz - cz) * (iz - cz) <= rad2 {
                let ix = 38; while ix < 41 {
                    store8(solid + (iz * sy + iy) * sx + ix, 1);
                    ix = ix + 1;
                }
            } iy = iy + 1;
        } iz = iz + 1;
    }
    fill_cfg(cfg, sx, sy, sz, 1200, 300, 0, hsaco_dir);
    rdna_assert(cad_lbm_gpu_run_solid(sx, sy, sz, f64_from_i64(25), solid, cfg, res), "plate ok");
    let cd_plate = load64(res + 0);
    p_milli("plate Cd*1000=", cd_plate);
    p_milli("plate MLUPS*1000=", load64(res + 56));

    // 4b. Sphere of radius 11.
    i = 0; while i < sn { store8(solid + i, 0); i = i + 1; }
    iz = cz - rad; while iz <= cz + rad {
        iy = cy - rad; while iy <= cy + rad {
            let ix = 32; while ix <= 54 {
                let dx = ix - 43; let dy = iy - cy; let dz = iz - cz;
                if dx * dx + dy * dy + dz * dz <= rad2 {
                    store8(solid + (iz * sy + iy) * sx + ix, 1);
                }
                ix = ix + 1;
            } iy = iy + 1;
        } iz = iz + 1;
    }
    rdna_assert(cad_lbm_gpu_run_solid(sx, sy, sz, f64_from_i64(25), solid, cfg, res), "sphere ok");
    let cd_sphere = load64(res + 0);
    p_milli("sphere Cd*1000=", cd_sphere);
    p_milli("sphere MLUPS*1000=", load64(res + 56));

    // 4c. Streamlined teardrop (hemispherical nose + long tapering tail of length 44).
    i = 0; while i < sn { store8(solid + i, 0); i = i + 1; }
    let x_mid = 36; let x_end = 80;
    iz = cz - rad; while iz <= cz + rad {
        iy = cy - rad; while iy <= cy + rad {
            let r2_yz = (iy - cy) * (iy - cy) + (iz - cz) * (iz - cz);
            if r2_yz <= rad2 {
                let ix = x_mid - rad;
                while ix <= x_end {
                    let ok_in = 0;
                    if ix <= x_mid {
                        let dx = ix - x_mid;
                        if dx * dx + r2_yz <= rad2 { ok_in = 1; }
                    } else {
                        let t = f64_div(f64_from_i64(ix - x_mid), f64_from_i64(x_end - x_mid));
                        let r_loc = f64_mul(f64_from_i64(rad), f64_sub(cad_f64_one(), f64_mul(t, t)));
                        if f64_le(f64_from_i64(r2_yz), f64_mul(r_loc, r_loc)) { ok_in = 1; }
                    }
                    if ok_in { store8(solid + (iz * sy + iy) * sx + ix, 1); }
                    ix = ix + 1;
                }
            } iy = iy + 1;
        } iz = iz + 1;
    }
    rdna_assert(cad_lbm_gpu_run_solid(sx, sy, sz, f64_from_i64(25), solid, cfg, res), "teardrop ok");
    let cd_drop = load64(res + 0);
    p_milli("teardrop Cd*1000=", cd_drop);
    p_milli("teardrop MLUPS*1000=", load64(res + 56));
    cad_sim_free(solid, sn + 8);
    cad_sim_free(cfg, 136);
    cad_sim_free(res, 128);

    rdna_assert(f64_gt(cd_drop, 0), "Cd(teardrop) > 0");
    rdna_assert(f64_lt(cd_sphere, cd_plate), "Cd(sphere) < Cd(plate)");
    rdna_assert(f64_lt(cd_drop, cd_sphere), "Cd(teardrop) < Cd(sphere)");
    hsa_close();
    p_str("ALL RDNA4 GPU LBM TESTS PASSED!\n");
    return 0;
}
