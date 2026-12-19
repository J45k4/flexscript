// Host driver for native AMD RDNA4 (gfx1201) 3D D3Q19 TRT+Smagorinsky LBM CFD.
// Uses lib/hsa.flex directly (zero HIP/LLVM) with precompiled .hsaco kernels.
import "../../lib/hsa.flex";
import "voxel.flex";
import "aero-metrics.flex";
import "lbm-cfd.flex";

// Config struct (136 bytes):
//   +0   nx, +8 ny, +16 nz, +24 steps, +32 avg_window
//   +40  speed_ms (f64), +48 rho_air (f64), +56 nu_air (f64)
//   +64  dir_x (i64: 1 or -1), +72 wall_mode (i64: 0=slip, 1=channel, 2=moving_ground)
//   +80  voxel_mode (i64: 0=surface_fill, 1=parity)
//   +88  hsaco_dir (str ptr)
//   +96  slice_out_path (str ptr or 0)
//   +104 frontal_area_m2 (f64, optional; if 0 uses voxelized af)
//   +112 nu_min_lb (f64, optional; default 0.004)
//   +120 cs_smag (f64, optional; default 0.18)
//   +128 ground_clearance_mm (f64, optional; default 0 -> min 2*h clearance)
//
// Result struct (128 bytes):
//   +0   cd (f64), +8 cl (f64), +16 drag_N (f64), +24 lift_N (f64)
//   +32  wake_deficit (f64), +40 voxel_size_mm (f64), +48 elapsed_ms (f64), +56 mlups (f64)
//   +64  reynolds_eff (f64), +72 af_vox (f64), +80 solid_voxels (i64), +88 converged (i64)
//   +96  nx (i64), +104 ny (i64), +112 nz (i64), +120 vox_af_m2 (f64)

global cad_lbm_gpu_mod_init = 0;
global cad_lbm_gpu_mod_step = 0;
global cad_lbm_gpu_mod_reduce = 0;
global cad_lbm_gpu_mod_slice = 0;
global cad_lbm_gpu_loaded_dir = 0;

fn cad_lbm_gpu_clock_ms() {
    let ts = alloc(16);
    syscall(228, 1, ts, 0, 0, 0, 0); // CLOCK_MONOTONIC
    let sec = load64(ts);
    let nsec = load64(ts + 8);
    syscall(11, ts, 16, 0, 0, 0, 0);
    return f64_add(f64_mul(f64_from_i64(sec), f64_from_i64(1000)), f64_div(f64_from_i64(nsec), f64_from_i64(1000000)));
}

fn cad_lbm_gpu_join(dir, name) {
    let dl = 0; while load8(dir + dl) { dl = dl + 1; }
    let nl = 0; while load8(name + nl) { nl = nl + 1; }
    let add_slash = 0;
    if dl > 0 && load8(dir + dl - 1) != 47 { add_slash = 1; }
    let p = cad_sim_alloc(dl + add_slash + nl + 1);
    let i = 0; while i < dl { store8(p + i, load8(dir + i)); i = i + 1; }
    if add_slash { store8(p + dl, 47); }
    i = 0; while i < nl { store8(p + dl + add_slash + i, load8(name + i)); i = i + 1; }
    store8(p + dl + add_slash + nl, 0);
    return p;
}

fn cad_lbm_gpu_str_eq(a, b) {
    if !a || !b { return 0; }
    let i = 0;
    while load8(a + i) && load8(b + i) {
        if load8(a + i) != load8(b + i) { return 0; }
        i = i + 1;
    }
    return load8(a + i) == load8(b + i);
}

fn cad_lbm_gpu_unload() {
    if cad_lbm_gpu_mod_init { hsa_unload_module(cad_lbm_gpu_mod_init); cad_lbm_gpu_mod_init = 0; }
    if cad_lbm_gpu_mod_step { hsa_unload_module(cad_lbm_gpu_mod_step); cad_lbm_gpu_mod_step = 0; }
    if cad_lbm_gpu_mod_reduce { hsa_unload_module(cad_lbm_gpu_mod_reduce); cad_lbm_gpu_mod_reduce = 0; }
    if cad_lbm_gpu_mod_slice { hsa_unload_module(cad_lbm_gpu_mod_slice); cad_lbm_gpu_mod_slice = 0; }
    cad_lbm_gpu_loaded_dir = 0;
    return 0;
}

fn cad_lbm_gpu_ensure_loaded(hsaco_dir) {
    if !hsaco_dir || !load8(hsaco_dir) { return 0; }
    if !hsa_open() { return 0; }
    if cad_lbm_gpu_mod_init && cad_lbm_gpu_mod_step && cad_lbm_gpu_mod_reduce && cad_lbm_gpu_mod_slice {
        if cad_lbm_gpu_loaded_dir && cad_lbm_gpu_str_eq(cad_lbm_gpu_loaded_dir, hsaco_dir) { return 1; }
        cad_lbm_gpu_unload();
    }
    let p_init = cad_lbm_gpu_join(hsaco_dir, "lbm_init.hsaco");
    let p_step = cad_lbm_gpu_join(hsaco_dir, "lbm_step.hsaco");
    let p_red = cad_lbm_gpu_join(hsaco_dir, "lbm_reduce.hsaco");
    let p_sl = cad_lbm_gpu_join(hsaco_dir, "lbm_slice.hsaco");
    cad_lbm_gpu_mod_init = hsa_load_hsaco_file(p_init);
    cad_lbm_gpu_mod_step = hsa_load_hsaco_file(p_step);
    cad_lbm_gpu_mod_reduce = hsa_load_hsaco_file(p_red);
    cad_lbm_gpu_mod_slice = hsa_load_hsaco_file(p_sl);
    if !cad_lbm_gpu_mod_init || !cad_lbm_gpu_mod_step || !cad_lbm_gpu_mod_reduce || !cad_lbm_gpu_mod_slice {
        cad_lbm_gpu_unload();
        return 0;
    }
    let dl = 0; while load8(hsaco_dir + dl) { dl = dl + 1; }
    let copy = cad_sim_alloc(dl + 1);
    let i = 0; while i < dl { store8(copy + i, load8(hsaco_dir + i)); i = i + 1; }
    store8(copy + dl, 0);
    cad_lbm_gpu_loaded_dir = copy;
    return 1;
}

fn cad_lbm_gpu_available(hsaco_dir) {
    return cad_lbm_gpu_ensure_loaded(hsaco_dir);
}

fn cad_lbm_gpu_f32_bits(x_f64) { return gpu_f32_pack(x_f64) & 4294967295; }
fn cad_lbm_gpu_f32_to_f64(bits) { return gpu_f32_unpack(bits & 4294967295); }

fn cad_lbm_gpu_write_all(fd, buf, bytes) {
    let off = 0;
    while off < bytes {
        let w = syscall(1, fd, buf + off, bytes - off, 0, 0, 0);
        if w <= 0 { return 0; }
        off = off + w;
    }
    return 1;
}

// Compute projected frontal area (YZ plane) and X/Z obstacle bounds from solid_u8.
// out_stats (48 bytes): [af_vox(i64), obs_x0, obs_x1, obs_z0, obs_z1, solid_cnt]
fn cad_lbm_gpu_solid_stats(nx, ny, nz, solid, out_stats) {
    let af = 0; let xmin = nx; let xmax = -1; let zmin = nz; let zmax = -1; let sc = 0;
    let xy = nx * ny;
    let iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let hit = 0;
            let row = iz * xy + iy * nx;
            let ix = 0;
            while ix < nx {
                if load8(solid + row + ix) {
                    sc = sc + 1;
                    hit = 1;
                    if ix < xmin { xmin = ix; }
                    if ix > xmax { xmax = ix; }
                    if iz < zmin { zmin = iz; }
                    if iz > zmax { zmax = iz; }
                }
                ix = ix + 1;
            }
            if hit { af = af + 1; }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    if xmin > xmax { xmin = nx / 3; xmax = nx / 2; }
    if zmin > zmax { zmin = 1; zmax = nz / 2; }
    store64(out_stats + 0, af);
    store64(out_stats + 8, xmin);
    store64(out_stats + 16, xmax);
    store64(out_stats + 24, zmin);
    store64(out_stats + 32, zmax);
    store64(out_stats + 40, sc);
    return af;
}

// Execute GPU D3Q19 TRT+Smagorinsky LBM directly on an already-voxelized occ_u8 grid.
// Extra metadata: h_mm, frontal_area_m2, speed_ms, rho_air, nu_air, wall_mode, dir_x_flag, slice_out_path.
fn cad_lbm_gpu_run_solid(nx, ny, nz, h_mm, solid, cfg, out_res) {
    let z = 0; while z < 128 { store64(out_res + z, 0); z = z + 8; }
    if !cad_lbm_gpu_ensure_loaded(load64(cfg + 88)) { return 0; }
    let steps = load64(cfg + 24); if steps < 1 { return 0; }
    let avg_window = load64(cfg + 32);
    if avg_window < 1 || avg_window > steps { avg_window = steps / 3; if avg_window < 1 { avg_window = 1; } }
    let speed_ms = load64(cfg + 40);
    let rho_air = load64(cfg + 48);
    let nu_air = load64(cfg + 56);
    let dir_x = load64(cfg + 64);
    let wall_mode = load64(cfg + 72);
    let slice_path = load64(cfg + 96);
    let af_m2_in = load64(cfg + 104);
    let nu_min = load64(cfg + 112); if !f64_gt(nu_min, 0) { nu_min = cad_f64_frac(15, 10000); } // 0.0015 (tau0=0.5045)
    let cs_smag = load64(cfg + 120); if !f64_gt(cs_smag, 0) { cs_smag = cad_f64_frac(18, 100); } // 0.18

    // Guarantee iz=0 is strictly open moving-ground fluid so top/bottom atmospheric pressure balances.
    if wall_mode == 2 {
        let xy = nx * ny;
        let p = 0;
        while p < xy { store8(solid + p, 0); p = p + 1; }
    }

    let n_cells = nx * ny * nz;
    let gx = (nx + 31) / 32;
    let gy = (ny + 1) / 2;
    let gz = nz;
    let n_blocks = gx * gy * gz;
    let f_bytes = n_cells * 19 * 4;
    let bf_bytes = n_blocks * 12;
    let sf_bytes = avg_window * 12;
    let total_vram_need = f_bytes * 2 + n_cells + bf_bytes + sf_bytes + nx * nz * 16;
    let vram_lim = (hsa_vram_total() * 8) / 10;
    if total_vram_need > vram_lim { return 0; }

    let stats = cad_sim_alloc(48);
    cad_lbm_gpu_solid_stats(nx, ny, nz, solid, stats);
    let af_vox_i = load64(stats + 0);
    let obs_x0 = load64(stats + 8);
    let obs_x1 = load64(stats + 16);
    let obs_z0 = load64(stats + 24);
    let obs_z1 = load64(stats + 32);
    let solid_cnt = load64(stats + 40);
    cad_sim_free(stats, 48);
    let af_vox = f64_from_i64(af_vox_i);
    let h_m = f64_mul(h_mm, cad_f64_pow10(-3));
    let vox_af_m2 = f64_mul(af_vox, f64_mul(h_m, h_m));
    let af_m2 = af_m2_in;
    if !f64_gt(af_m2, 0) { af_m2 = vox_af_m2; }

    // Lattice velocity (Ma = 0.06 * sqrt(3) = 0.104) and effective Reynolds number.
    let u_in = cad_f64_frac(6, 100);
    let L_vox = f64_from_i64(obs_x1 - obs_x0 + 1);
    if f64_lt(L_vox, f64_from_i64(4)) { L_vox = f64_from_i64(nx / 3); }
    let L_m = f64_mul(L_vox, h_m);
    let Re_phys = f64_div(f64_mul(speed_ms, L_m), cad_f64_max(nu_air, cad_f64_pow10(-9)));
    let nu_lb = cad_f64_clamp(f64_div(f64_mul(u_in, L_vox), cad_f64_max(Re_phys, cad_f64_one())), nu_min, cad_f64_frac(15, 100));
    let tau0 = f64_add(f64_mul(f64_from_i64(3), nu_lb), cad_f64_half());
    let Re_eff = f64_div(f64_mul(u_in, L_vox), nu_lb);
    let smag_coef = f64_mul(f64_mul(f64_from_i64(18), f64_sqrt(cad_f64_two())), f64_mul(cs_smag, cs_smag));
    let lambda_trt = cad_f64_frac(3, 16); // 0.1875 exact bounce-back wall placement

    let d_fa = hsa_alloc_gpu(f_bytes);
    let d_fb = hsa_alloc_gpu(f_bytes);
    let d_solid = hsa_alloc_gpu(n_cells);
    let d_bf = hsa_alloc_gpu(bf_bytes);
    let d_sf = hsa_alloc_gpu(sf_bytes);
    let d_slice_xz = hsa_alloc_gpu(nx * nz * 16);
    if !d_fa || !d_fb || !d_solid || !d_bf || !d_sf || !d_slice_xz {
        hsa_free(d_fa); hsa_free(d_fb); hsa_free(d_solid); hsa_free(d_bf); hsa_free(d_sf); hsa_free(d_slice_xz);
        return 0;
    }
    hsa_upload(d_solid, solid, n_cells);
    hsa_zero_gpu(d_bf, bf_bytes);
    hsa_zero_gpu(d_sf, sf_bytes);

    let words = cad_sim_alloc(64);
    let t0 = cad_lbm_gpu_clock_ms();

    // Initialize uniformly at u_in (zero startup compression shock; anechoic sponge absorbs transients).
    let u_start = u_in;
    let ramp_steps = 0;
    store64(words + 0, cad_lbm_gpu_f32_bits(u_start) | (cad_lbm_gpu_f32_bits(cad_f64_one()) << 32));
    hsa_dispatch_3d(cad_lbm_gpu_mod_init, (n_cells + 255) / 256, 1, 1, 256, 1, 1, 0, d_fa, d_fb, n_cells, words, 1);

    let dims = nx | (ny << 20) | (nz << 40);
    let tau0_b = cad_lbm_gpu_f32_bits(tau0);
    let w4 = cad_lbm_gpu_f32_bits(smag_coef) | (cad_lbm_gpu_f32_bits(lambda_trt) << 32);
    let step_count = gx * gy * gz * 64;
    let start_avg = steps - avg_window;

    let s = 0;
    let pending = 0;
    while s < steps {
        let u_cur = u_in;
        if s < ramp_steps {
            let alpha = f64_div(f64_from_i64(s + 1), f64_from_i64(ramp_steps));
            u_cur = f64_add(u_start, f64_mul(f64_sub(u_in, u_start), alpha));
        }
        let u_cur_b = cad_lbm_gpu_f32_bits(u_cur);
        let rec = 0;
        if s >= start_avg { rec = 1; }
        let u_road_b = 0;
        if wall_mode == 2 { u_road_b = u_cur_b; }

        store64(words + 0, d_solid);
        store64(words + 8, d_bf);
        store64(words + 16, dims);
        store64(words + 24, u_cur_b | (tau0_b << 32));
        store64(words + 32, w4);
        store64(words + 40, wall_mode | (rec << 8) | (u_road_b << 32));
        store64(words + 48, n_cells);
        store64(words + 56, 0);

        let sync = 0;
        pending = pending + 1;
        if rec {
            // Dispatch step, then immediately reduce into d_sf[s - start_avg].
            hsa_dispatch_3d(cad_lbm_gpu_mod_step, gx, gy, gz, 32, 2, 1, 64, d_fa, d_fb, step_count, words, 0);
            store64(words + 0, n_blocks);
            store64(words + 8, s - start_avg);
            pending = pending + 1;
            if pending >= 16 || s + 1 == steps { sync = 1; pending = 0; }
            hsa_dispatch_3d(cad_lbm_gpu_mod_reduce, 1, 1, 1, 512, 1, 1, 512, d_bf, d_sf, 512, words, sync);
        } else {
            if pending >= 16 || s + 1 == steps { sync = 1; pending = 0; }
            hsa_dispatch_3d(cad_lbm_gpu_mod_step, gx, gy, gz, 32, 2, 1, 64, d_fa, d_fb, step_count, words, sync);
        }
        let tmp = d_fa; d_fa = d_fb; d_fb = tmp;
        s = s + 1;
    }

    let elapsed_ms = f64_sub(cad_lbm_gpu_clock_ms(), t0);
    if !f64_gt(elapsed_ms, cad_f64_frac(1, 1000)) { elapsed_ms = cad_f64_frac(1, 1000); }
    let mlups = f64_div(f64_mul(f64_from_i64(n_cells), f64_from_i64(steps)), f64_mul(elapsed_ms, f64_from_i64(1000)));

    let h_sf = cad_sim_alloc(sf_bytes);
    hsa_download(h_sf, d_sf, sf_bytes);
    let fx_sum = 0; let fz_sum = 0; let finite_ok = 1; let i = 0;
    while i < avg_window {
        let fx = cad_lbm_gpu_f32_to_f64(gpu_load_u32(h_sf + i * 12 + 0));
        let fz = cad_lbm_gpu_f32_to_f64(gpu_load_u32(h_sf + i * 12 + 8));
        if !f64_is_finite(fx) || !f64_is_finite(fz) { finite_ok = 0; }
        else { fx_sum = f64_add(fx_sum, fx); fz_sum = f64_add(fz_sum, fz); }
        i = i + 1;
    }
    let fx_avg = f64_div(fx_sum, f64_from_i64(avg_window));
    let fz_avg = f64_div(fz_sum, f64_from_i64(avg_window));
    let q_lb = f64_mul(cad_f64_half(), f64_mul(u_in, f64_mul(u_in, af_vox)));
    let cd = 0; let cl = 0;
    if finite_ok && f64_gt(q_lb, 0) {
        cd = f64_div(fx_avg, q_lb);
        cl = f64_div(fz_avg, q_lb);
    }
    let q_phys = f64_mul(cad_f64_half(), f64_mul(rho_air, f64_mul(speed_ms, f64_mul(speed_ms, af_m2))));
    let drag_N = f64_mul(cd, q_phys);
    let lift_N = f64_mul(cl, q_phys);

    // Extract XZ centerline slice for wake deficit (and optional file export).
    let iy_slice = ny / 2;
    store64(words + 0, dims);
    store64(words + 8, 0 | (iy_slice << 8));
    store64(words + 16, d_solid);
    store64(words + 24, n_cells);
    let xz_count = nx * nz;
    let xz_bytes = xz_count * 16;
    hsa_dispatch_3d(cad_lbm_gpu_mod_slice, (xz_count + 255) / 256, 1, 1, 256, 1, 1, 0, d_fa, d_slice_xz, xz_count, words, 1);
    let h_xz = cad_sim_alloc(xz_bytes);
    hsa_download(h_xz, d_slice_xz, xz_bytes);

    let wx = obs_x1 + (obs_x1 - obs_x0) / 8;
    if wx < obs_x1 + 2 { wx = obs_x1 + 2; }
    if wx >= nx - 2 { wx = nx - 2; }
    let wz = (obs_z0 + obs_z1) / 2;
    if wz < 1 { wz = nz / 2; }
    if wz >= nz - 1 { wz = nz - 2; }
    let ux_wake = cad_lbm_gpu_f32_to_f64(gpu_load_u32(h_xz + (wz * nx + wx) * 16 + 0));
    let wake_def = f64_div(f64_sub(u_in, ux_wake), cad_f64_max(u_in, cad_f64_pow10(-9)));

    // Optional compact binary slice export for plotting / diagnostics.
    if slice_path && load8(slice_path) {
        let iz_under = obs_z0 + (obs_z1 - obs_z0) / 5;
        if iz_under < 1 { iz_under = 1; } if iz_under >= nz - 1 { iz_under = nz - 2; }
        let iz_mid = (obs_z0 + obs_z1) / 2;
        if iz_mid < 1 { iz_mid = 1; } if iz_mid >= nz - 1 { iz_mid = nz - 2; }
        let xy_count = nx * ny;
        let xy_bytes = xy_count * 16;
        let d_slice_xy = hsa_alloc_gpu(xy_bytes);
        let h_xy1 = cad_sim_alloc(xy_bytes);
        let h_xy2 = cad_sim_alloc(xy_bytes);
        if d_slice_xy && h_xy1 && h_xy2 {
            store64(words + 8, 1 | (iz_under << 8));
            hsa_dispatch_3d(cad_lbm_gpu_mod_slice, (xy_count + 255) / 256, 1, 1, 256, 1, 1, 0, d_fa, d_slice_xy, xy_count, words, 1);
            hsa_download(h_xy1, d_slice_xy, xy_bytes);
            store64(words + 8, 1 | (iz_mid << 8));
            hsa_dispatch_3d(cad_lbm_gpu_mod_slice, (xy_count + 255) / 256, 1, 1, 256, 1, 1, 0, d_fa, d_slice_xy, xy_count, words, 1);
            hsa_download(h_xy2, d_slice_xy, xy_bytes);
            let fd = syscall(2, slice_path, 577, 420, 0, 0, 0); // O_WRONLY|O_CREAT|O_TRUNC, 0644
            if fd >= 0 {
                let hdr = cad_sim_alloc(64);
                store64(hdr + 0, 0x314d424c44414350); // "PCADLBM1"
                gpu_store_u32(hdr + 8, nx);
                gpu_store_u32(hdr + 12, ny);
                gpu_store_u32(hdr + 16, nz);
                gpu_store_u32(hdr + 20, iy_slice);
                gpu_store_u32(hdr + 24, iz_under);
                gpu_store_u32(hdr + 28, avg_window);
                gpu_store_u32(hdr + 32, cad_lbm_gpu_f32_bits(u_in));
                gpu_store_u32(hdr + 36, cad_lbm_gpu_f32_bits(h_mm));
                gpu_store_u32(hdr + 40, cad_lbm_gpu_f32_bits(af_vox));
                gpu_store_u32(hdr + 44, obs_x0);
                gpu_store_u32(hdr + 48, obs_x1);
                let df = 0; if dir_x < 0 { df = 1; }
                gpu_store_u32(hdr + 52, df);
                gpu_store_u32(hdr + 56, wall_mode);
                gpu_store_u32(hdr + 60, iz_mid);
                cad_lbm_gpu_write_all(fd, hdr, 64);
                cad_lbm_gpu_write_all(fd, h_xz, xz_bytes);
                cad_lbm_gpu_write_all(fd, h_xy1, xy_bytes);
                cad_lbm_gpu_write_all(fd, h_xy2, xy_bytes);
                cad_lbm_gpu_write_all(fd, h_sf, sf_bytes);
                syscall(3, fd, 0, 0, 0, 0, 0);
                cad_sim_free(hdr, 64);
            }
        }
        hsa_free(d_slice_xy);
        cad_sim_free(h_xy1, xy_bytes);
        cad_sim_free(h_xy2, xy_bytes);
    }

    cad_sim_free(h_xz, xz_bytes);
    cad_sim_free(h_sf, sf_bytes);
    cad_sim_free(words, 64);
    hsa_free(d_fa); hsa_free(d_fb); hsa_free(d_solid); hsa_free(d_bf); hsa_free(d_sf); hsa_free(d_slice_xz);

    store64(out_res + 0, cd);
    store64(out_res + 8, cl);
    store64(out_res + 16, drag_N);
    store64(out_res + 24, lift_N);
    store64(out_res + 32, wake_def);
    store64(out_res + 40, h_mm);
    store64(out_res + 48, elapsed_ms);
    store64(out_res + 56, mlups);
    store64(out_res + 64, Re_eff);
    store64(out_res + 72, af_vox);
    store64(out_res + 80, solid_cnt);
    store64(out_res + 88, finite_ok);
    store64(out_res + 96, nx);
    store64(out_res + 104, ny);
    store64(out_res + 112, nz);
    store64(out_res + 120, vox_af_m2);
    return finite_ok;
}

// High-level entry: mirror X if dir_x<0, voxelize into virtual wind tunnel, run RDNA4 GPU LBM.
fn cad_lbm_gpu_run_mesh(verts_f64, nverts, tris_i64, ntris, cfg, out_res) {
    if !verts_f64 || !tris_i64 || nverts < 3 || ntris < 1 { return 0; }
    let nx = load64(cfg + 0); if nx < 16 { nx = 128; }
    let ny = load64(cfg + 8); if ny < 8 { ny = 64; }
    let nz = load64(cfg + 16); if nz < 8 { nz = 48; }
    let dir_x = load64(cfg + 64);
    let voxel_mode = load64(cfg + 80);

    let use_verts = verts_f64;
    let mirrored = 0;
    if dir_x < 0 {
        mirrored = cad_sim_alloc(nverts * 24);
        if !mirrored { return 0; }
        let i = 0;
        while i < nverts {
            let src = verts_f64 + i * 24;
            let dst = mirrored + i * 24;
            store64(dst + 0, cad_f64_neg(load64(src + 0)));
            store64(dst + 8, load64(src + 8));
            store64(dst + 16, load64(src + 16));
            i = i + 1;
        }
        use_verts = mirrored;
    }

    let bb = cad_sim_alloc(48);
    if !cad_vox_mesh_bounds(use_verts, nverts, bb) {
        cad_sim_free(bb, 48); cad_sim_free(mirrored, nverts * 24); return 0;
    }
    let dx = f64_sub(load64(bb + 24), load64(bb + 0));
    let dy = f64_sub(load64(bb + 32), load64(bb + 8));
    let dz = f64_sub(load64(bb + 40), load64(bb + 16));
    let cx = f64_mul(f64_add(load64(bb + 0), load64(bb + 24)), cad_f64_half());
    let cy = f64_mul(f64_add(load64(bb + 8), load64(bb + 32)), cad_f64_half());
    // Reserve upstream ~0.25*nx, body ~0.30*nx, downstream ~0.45*nx; wide low-blockage tunnel.
    let hx = f64_div(dx, f64_mul(f64_from_i64(nx), cad_f64_frac(30, 100)));
    let hy = f64_div(dy, f64_mul(f64_from_i64(ny), cad_f64_frac(45, 100)));
    let hz = f64_div(dz, f64_mul(f64_from_i64(nz), cad_f64_frac(50, 100)));
    let h = cad_f64_max(hx, cad_f64_max(hy, hz));
    if !f64_gt(h, 0) {
        cad_sim_free(bb, 48); cad_sim_free(mirrored, nverts * 24); return 0;
    }
    let ox = f64_sub(cx, f64_mul(f64_from_i64(nx), f64_mul(h, cad_f64_frac(40, 100))));
    let oy = f64_sub(cy, f64_mul(f64_from_i64(ny), f64_mul(h, cad_f64_half())));
    // Keep at least 2 fluid cells (or explicit groundClearanceMm + h) beneath obstacle bottom.
    let gc_mm = load64(cfg + 128);
    let min_gap = f64_mul(h, cad_f64_two());
    let gap = f64_add(gc_mm, h);
    if f64_lt(gap, min_gap) { gap = min_gap; }
    let oz = f64_sub(load64(bb + 16), gap);
    cad_sim_free(bb, 48);

    let n_cells = nx * ny * nz;
    let solid = cad_sim_alloc(n_cells + 8);
    if !solid { cad_sim_free(mirrored, nverts * 24); return 0; }
    if voxel_mode == 1 {
        cad_vox_fill_u8_parity(nx, ny, nz, ox, oy, oz, h, solid, use_verts, nverts, tris_i64, ntris);
    } else {
        cad_vox_surface_fill_u8(nx, ny, nz, ox, oy, oz, h, solid, use_verts, nverts, tris_i64, ntris);
    }
    cad_sim_free(mirrored, nverts * 24);

    let ok = cad_lbm_gpu_run_solid(nx, ny, nz, h, solid, cfg, out_res);
    cad_sim_free(solid, n_cells + 8);
    return ok;
}
