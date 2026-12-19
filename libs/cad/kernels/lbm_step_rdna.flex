// D3Q19 TRT + Smagorinsky LES LBM fused pull-stream + BC + collide kernel (rdna-gfx1201).
// Launch: bx=32, by=2, bz=1; gx=(nx+31)/32, gy=(ny+1)/2, gz=nz; group_bytes=64.
// input = f_in (SoA FP32), output = f_out (SoA FP32), count = gx*gy*gz*64.
// Launch words:
//   w0 = solid_u8_ptr
//   w1 = block_forces_ptr (gx*gy*gz*12 bytes when record_forces!=0)
//   w2 = nx | (ny << 20) | (nz << 40)
//   w3 = u_in_f32 | (tau0_f32 << 32)
//   w4 = smag_coef_f32 | (lambda_trt_f32 << 32)
//   w5 = wall_mode | (record_forces << 8) | (u_road_f32 << 32)
//   w6 = n_cells
import "../../../lib/gpu.flex";

fn lbm_rcp_nr(x) {
    let r = gpu_f32_rcp_approx(x);
    return gpu_f32_mul(r, gpu_f32_sub(0x40000000, gpu_f32_mul(x, r)));
}

fn lbm_rsqrt_nr(x) {
    let r = gpu_f32_rsqrt_approx(x);
    let hx = gpu_f32_mul(0xbf000000, x);
    let r2 = gpu_f32_mul(r, r);
    return gpu_f32_mul(r, gpu_f32_fma(hx, r2, 0x3fc00000));
}

fn lbm_clamp(v, lo, hi) {
    let a = gpu_f32_max(v, lo);
    let na = a ^ 0x80000000;
    let nhi = hi ^ 0x80000000;
    return gpu_f32_max(na, nhi) ^ 0x80000000;
}

fn lbm_feq(wi, rho, eu, u2) {
    let t = gpu_f32_fma(0x40400000, eu, 0x3f800000);
    t = gpu_f32_fma(gpu_f32_mul(0x40900000, eu), eu, t);
    t = gpu_f32_fma(0xbfc00000, u2, t);
    return gpu_f32_mul(gpu_f32_mul(wi, rho), t);
}

// Lookup reflected direction for specular free-slip on Y/Z outer tunnel walls.
fn lbm_refl_dir(rx, ry, rz) {
    if rz == 0 {
        if ry == 0 {
            if rx == 1 { return 1; }
            return 2;
        }
        if rx == 0 {
            if ry == 1 { return 3; }
            return 4;
        }
        if rx == 1 && ry == 1 { return 7; }
        if rx == -1 && ry == -1 { return 8; }
        if rx == 1 && ry == -1 { return 9; }
        return 10;
    }
    if rx == 0 {
        if ry == 0 {
            if rz == 1 { return 5; }
            return 6;
        }
        if ry == 1 && rz == 1 { return 15; }
        if ry == -1 && rz == -1 { return 16; }
        if ry == 1 && rz == -1 { return 17; }
        return 18;
    }
    if rx == 1 && rz == 1 { return 11; }
    if rx == -1 && rz == -1 { return 12; }
    if rx == 1 && rz == -1 { return 13; }
    return 14;
}

// Pull one incoming population q=(ex,ey,ez) with opposite oq (<= 10 args for RDNA4).
// dims = nx | (ny << 20) | (nz << 40)
// pos  = ix | (iy << 20) | (iz << 40)
// wm_road = wall_mode | (u_road_f32 << 32)
// q_info = q | (oq << 5) | ((ex+1) << 10) | ((ey+1) << 12) | ((ez+1) << 14)
// Returns low32=f_q_bits, bit32=1 if bounced off an interior solid obstacle.
fn lbm_pull(f_in, solid, stride, dims, cell, pos, wm_road, q_info) {
    let nx = dims & 1048575;
    let ny = (dims >> 20) & 1048575;
    let nz = (dims >> 40) & 1048575;
    let ix = pos & 1048575;
    let iy = (pos >> 20) & 1048575;
    let iz = (pos >> 40) & 1048575;
    let wall_mode = wm_road & 255;
    let u_road = (wm_road >> 32) & 4294967295;
    let q = q_info & 31;
    let oq = (q_info >> 5) & 31;
    let ex = ((q_info >> 10) & 3) - 1;
    let ey = ((q_info >> 12) & 3) - 1;
    let ez = ((q_info >> 14) & 3) - 1;
    let sx = ix - ex;
    let sy = iy - ey;
    let sz = iz - ez;
    let cell_off = cell << 2;
    if wall_mode == 1 {
        if sx < 0 { sx = nx - 1; } else if sx >= nx { sx = 0; }
    }
    if sx >= 0 && sx < nx && sy >= 0 && sy < ny && sz >= 0 && sz < nz {
        let src = (sz * ny + sy) * nx + sx;
        if load8(solid + src) {
            return gpu_load_u32(f_in + oq * stride + cell_off) | 4294967296;
        }
        return gpu_load_u32(f_in + q * stride + (src << 2));
    }
    if wall_mode == 1 {
        return gpu_load_u32(f_in + oq * stride + cell_off);
    }
    if sz < 0 && wall_mode == 2 {
        let fq = gpu_load_u32(f_in + oq * stride + cell_off);
        if ex == 1 { return gpu_f32_add(fq, gpu_f32_mul(0x3e2aaaab, u_road)); }
        if ex == -1 { return gpu_f32_add(fq, gpu_f32_mul(0xbe2aaaab, u_road)); }
        return fq;
    }
    let rx = ex; let ry = ey; let rz = ez;
    let tx = sx; let ty = sy; let tz = sz;
    if sy < 0 || sy >= ny { ty = iy; ry = -ey; }
    if sz < 0 || sz >= nz { tz = iz; rz = -ez; }
    let tid = (tz * ny + ty) * nx + tx;
    if load8(solid + tid) {
        return gpu_load_u32(f_in + oq * stride + cell_off);
    }
    let rq = lbm_refl_dir(rx, ry, rz);
    return gpu_load_u32(f_in + rq * stride + (tid << 2));
}

fn lbm_pair_collide(f_out, stride, cell_off, q_oq, f_pair, w_rho, eu, u2, omegas) {
    let q = q_oq & 31;
    let oq = (q_oq >> 5) & 31;
    let fq = f_pair & 4294967295;
    let foq = (f_pair >> 32) & 4294967295;
    let omega_p = omegas & 4294967295;
    let omega_m = (omegas >> 32) & 4294967295;
    let e2 = gpu_f32_mul(eu, eu);
    let sym = gpu_f32_fma(0x40900000, e2, gpu_f32_fma(0xbfc00000, u2, 0x3f800000));
    let feq_p = gpu_f32_mul(w_rho, sym);
    let feq_m = gpu_f32_mul(w_rho, gpu_f32_mul(0x40400000, eu));
    let fp = gpu_f32_mul(0x3f000000, gpu_f32_add(fq, foq));
    let fm = gpu_f32_mul(0x3f000000, gpu_f32_sub(fq, foq));
    let dfp = gpu_f32_mul(omega_p, gpu_f32_sub(fp, feq_p));
    let dfm = gpu_f32_mul(omega_m, gpu_f32_sub(fm, feq_m));
    let fq_post = gpu_f32_sub(gpu_f32_sub(fq, dfp), dfm);
    let foq_post = gpu_f32_add(gpu_f32_sub(foq, dfp), dfm);
    gpu_store_u32(f_out + q * stride + cell_off, fq_post);
    gpu_store_u32(f_out + oq * stride + cell_off, foq_post);
    return (fq_post & 4294967295) | ((foq_post & 4294967295) << 32);
}

fn lbm_pair_neq(fq, foq, w_rho, eu, u2) {
    let e2 = gpu_f32_mul(eu, eu);
    let sym = gpu_f32_fma(0x40900000, e2, gpu_f32_fma(0xbfc00000, u2, 0x3f800000));
    let feq_p = gpu_f32_mul(w_rho, sym);
    return gpu_f32_sub(gpu_f32_add(fq, foq), gpu_f32_mul(0x40000000, feq_p));
}

fn lbm_write_inlet(f_in, f_out, stride, cell_off, u_in) {
    // Fixed-velocity equilibrium inlet (rho=1.0). Combined with the inlet/outlet
    // acoustic sponge zones, eliminates boundary feedback checkerboarding.
    let rho_in = 0x3f800000;
    let nu = u_in ^ 0x80000000;
    let u2 = gpu_f32_mul(u_in, u_in);
    let f0 = lbm_feq(0x3eaaaaab, rho_in, 0, u2);
    let fp = lbm_feq(0x3d638e39, rho_in, u_in, u2);
    let fm = lbm_feq(0x3d638e39, rho_in, nu, u2);
    let fz = lbm_feq(0x3d638e39, rho_in, 0, u2);
    let dp = lbm_feq(0x3ce38e39, rho_in, u_in, u2);
    let dm = lbm_feq(0x3ce38e39, rho_in, nu, u2);
    let dz = lbm_feq(0x3ce38e39, rho_in, 0, u2);
    gpu_store_u32(f_out + stride * 0 + cell_off, f0);
    gpu_store_u32(f_out + stride * 1 + cell_off, fp);
    gpu_store_u32(f_out + stride * 2 + cell_off, fm);
    gpu_store_u32(f_out + stride * 3 + cell_off, fz);
    gpu_store_u32(f_out + stride * 4 + cell_off, fz);
    gpu_store_u32(f_out + stride * 5 + cell_off, fz);
    gpu_store_u32(f_out + stride * 6 + cell_off, fz);
    gpu_store_u32(f_out + stride * 7 + cell_off, dp);
    gpu_store_u32(f_out + stride * 8 + cell_off, dm);
    gpu_store_u32(f_out + stride * 9 + cell_off, dp);
    gpu_store_u32(f_out + stride * 10 + cell_off, dm);
    gpu_store_u32(f_out + stride * 11 + cell_off, dp);
    gpu_store_u32(f_out + stride * 12 + cell_off, dm);
    gpu_store_u32(f_out + stride * 13 + cell_off, dp);
    gpu_store_u32(f_out + stride * 14 + cell_off, dm);
    gpu_store_u32(f_out + stride * 15 + cell_off, dz);
    gpu_store_u32(f_out + stride * 16 + cell_off, dz);
    gpu_store_u32(f_out + stride * 17 + cell_off, dz);
    gpu_store_u32(f_out + stride * 18 + cell_off, dz);
    return 0;
}

fn lbm_write_outlet(f_in, f_out, stride, cell_off) {
    // Fixed-pressure (rho=1.0) equilibrium outflow using velocity from ix-1.
    let coff = cell_off - 4;
    let f0 = gpu_load_u32(f_in + stride * 0 + coff);
    let f1 = gpu_load_u32(f_in + stride * 1 + coff);
    let f2 = gpu_load_u32(f_in + stride * 2 + coff);
    let f3 = gpu_load_u32(f_in + stride * 3 + coff);
    let f4 = gpu_load_u32(f_in + stride * 4 + coff);
    let f5 = gpu_load_u32(f_in + stride * 5 + coff);
    let f6 = gpu_load_u32(f_in + stride * 6 + coff);
    let f7 = gpu_load_u32(f_in + stride * 7 + coff);
    let f8 = gpu_load_u32(f_in + stride * 8 + coff);
    let f9 = gpu_load_u32(f_in + stride * 9 + coff);
    let f10 = gpu_load_u32(f_in + stride * 10 + coff);
    let f11 = gpu_load_u32(f_in + stride * 11 + coff);
    let f12 = gpu_load_u32(f_in + stride * 12 + coff);
    let f13 = gpu_load_u32(f_in + stride * 13 + coff);
    let f14 = gpu_load_u32(f_in + stride * 14 + coff);
    let f15 = gpu_load_u32(f_in + stride * 15 + coff);
    let f16 = gpu_load_u32(f_in + stride * 16 + coff);
    let f17 = gpu_load_u32(f_in + stride * 17 + coff);
    let f18 = gpu_load_u32(f_in + stride * 18 + coff);
    let rho = gpu_f32_add(gpu_f32_add(gpu_f32_add(f0, gpu_f32_add(f1, f2)), gpu_f32_add(gpu_f32_add(f3, f4), gpu_f32_add(f5, f6))),
        gpu_f32_add(gpu_f32_add(gpu_f32_add(f7, f8), gpu_f32_add(f9, f10)),
        gpu_f32_add(gpu_f32_add(gpu_f32_add(f11, f12), gpu_f32_add(f13, f14)),
        gpu_f32_add(gpu_f32_add(f15, f16), gpu_f32_add(f17, f18)))));
    rho = lbm_clamp(rho, 0x3f000000, 0x3fc00000);
    let inv = lbm_rcp_nr(rho);
    let ux = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f1, f2), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f7, f9), gpu_f32_add(f8, f10)), gpu_f32_sub(gpu_f32_add(f11, f13), gpu_f32_add(f12, f14)))), inv);
    let uy = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f3, f4), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f7, f10), gpu_f32_add(f8, f9)), gpu_f32_sub(gpu_f32_add(f15, f17), gpu_f32_add(f16, f18)))), inv);
    let uz = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f5, f6), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f11, f14), gpu_f32_add(f12, f13)), gpu_f32_sub(gpu_f32_add(f15, f18), gpu_f32_add(f16, f17)))), inv);
    let u2 = gpu_f32_fma(ux, ux, gpu_f32_fma(uy, uy, gpu_f32_mul(uz, uz)));
    if gpu_f32_max(u2, 0x3d800000) == u2 {
        let sc = gpu_f32_mul(0x3e800000, lbm_rsqrt_nr(u2));
        ux = gpu_f32_mul(ux, sc); uy = gpu_f32_mul(uy, sc); uz = gpu_f32_mul(uz, sc); u2 = 0x3d800000;
    }
    let one = 0x3f800000;
    gpu_store_u32(f_out + stride * 0 + cell_off, lbm_feq(0x3eaaaaab, one, 0, u2));
    gpu_store_u32(f_out + stride * 1 + cell_off, lbm_feq(0x3d638e39, one, ux, u2));
    gpu_store_u32(f_out + stride * 2 + cell_off, lbm_feq(0x3d638e39, one, ux ^ 0x80000000, u2));
    gpu_store_u32(f_out + stride * 3 + cell_off, lbm_feq(0x3d638e39, one, uy, u2));
    gpu_store_u32(f_out + stride * 4 + cell_off, lbm_feq(0x3d638e39, one, uy ^ 0x80000000, u2));
    gpu_store_u32(f_out + stride * 5 + cell_off, lbm_feq(0x3d638e39, one, uz, u2));
    gpu_store_u32(f_out + stride * 6 + cell_off, lbm_feq(0x3d638e39, one, uz ^ 0x80000000, u2));
    let uxy = gpu_f32_add(ux, uy); let uxmy = gpu_f32_sub(ux, uy);
    let uxz = gpu_f32_add(ux, uz); let uxmz = gpu_f32_sub(ux, uz);
    let uyz = gpu_f32_add(uy, uz); let uymz = gpu_f32_sub(uy, uz);
    gpu_store_u32(f_out + stride * 7 + cell_off, lbm_feq(0x3ce38e39, one, uxy, u2));
    gpu_store_u32(f_out + stride * 8 + cell_off, lbm_feq(0x3ce38e39, one, uxy ^ 0x80000000, u2));
    gpu_store_u32(f_out + stride * 9 + cell_off, lbm_feq(0x3ce38e39, one, uxmy, u2));
    gpu_store_u32(f_out + stride * 10 + cell_off, lbm_feq(0x3ce38e39, one, uxmy ^ 0x80000000, u2));
    gpu_store_u32(f_out + stride * 11 + cell_off, lbm_feq(0x3ce38e39, one, uxz, u2));
    gpu_store_u32(f_out + stride * 12 + cell_off, lbm_feq(0x3ce38e39, one, uxz ^ 0x80000000, u2));
    gpu_store_u32(f_out + stride * 13 + cell_off, lbm_feq(0x3ce38e39, one, uxmz, u2));
    gpu_store_u32(f_out + stride * 14 + cell_off, lbm_feq(0x3ce38e39, one, uxmz ^ 0x80000000, u2));
    gpu_store_u32(f_out + stride * 15 + cell_off, lbm_feq(0x3ce38e39, one, uyz, u2));
    gpu_store_u32(f_out + stride * 16 + cell_off, lbm_feq(0x3ce38e39, one, uyz ^ 0x80000000, u2));
    gpu_store_u32(f_out + stride * 17 + cell_off, lbm_feq(0x3ce38e39, one, uymz, u2));
    gpu_store_u32(f_out + stride * 18 + cell_off, lbm_feq(0x3ce38e39, one, uymz ^ 0x80000000, u2));
    return 0;
}

fn kernel(index, input, output, count) {
    let solid = gpu_launch_word(0);
    let bforces = gpu_launch_word(1);
    let dims = gpu_launch_word(2);
    let nx = dims & 1048575;
    let ny = (dims >> 20) & 1048575;
    let nz = (dims >> 40) & 1048575;
    let w3 = gpu_launch_word(3);
    let u_in = w3 & 4294967295;
    let tau0 = (w3 >> 32) & 4294967295;
    let w4 = gpu_launch_word(4);
    let smag_coef = w4 & 4294967295;
    let lambda_trt = (w4 >> 32) & 4294967295;
    let w5 = gpu_launch_word(5);
    let wall_mode = w5 & 255;
    let rec_forces = (w5 >> 8) & 255;
    let u_road = (w5 >> 32) & 4294967295;
    let n_cells = gpu_launch_word(6);
    let stride = n_cells << 2;

    let tx = gpu_thread_x();
    let ty = gpu_thread_y();
    let bx = gpu_block_x();
    let by = gpu_block_y();
    let bz = gpu_block_z();
    let ix = bx * 32 + tx;
    let iy = by * 2 + ty;
    let iz = bz;

    let fx = 0; let fy = 0; let fz = 0;
    if ix < nx && iy < ny && iz < nz {
        let cell = (iz * ny + iy) * nx + ix;
        let cell_off = cell << 2;
        if !load8(solid + cell) {
            if wall_mode != 1 && ix == 0 {
                lbm_write_inlet(input, output, stride, cell_off, u_in);
            } else if wall_mode != 1 && ix == nx - 1 {
                lbm_write_outlet(input, output, stride, cell_off);
            } else {
                // Pack q|(oq<<5)|((ex+1)<<10)|((ey+1)<<12)|((ez+1)<<14)
                // Record 19-bit solid_mask for exact Mei/Ladd momentum exchange (f_pull[q] + f_post[oq]) * e_oq.
                let pos = ix | (iy << 20) | (iz << 40);
                let wm_road = wall_mode | (u_road << 32);
                let solid_mask = 0;
                let f0 = gpu_load_u32(input + cell_off);
                let r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 1 | (2 << 5) | (2 << 10) | (1 << 12) | (1 << 14));
                let f1 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 1); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 2 | (1 << 5) | (0 << 10) | (1 << 12) | (1 << 14));
                let f2 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 2); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 3 | (4 << 5) | (1 << 10) | (2 << 12) | (1 << 14));
                let f3 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 3); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 4 | (3 << 5) | (1 << 10) | (0 << 12) | (1 << 14));
                let f4 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 4); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 5 | (6 << 5) | (1 << 10) | (1 << 12) | (2 << 14));
                let f5 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 5); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 6 | (5 << 5) | (1 << 10) | (1 << 12) | (0 << 14));
                let f6 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 6); }

                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 7 | (8 << 5) | (2 << 10) | (2 << 12) | (1 << 14));
                let f7 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 7); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 8 | (7 << 5) | (0 << 10) | (0 << 12) | (1 << 14));
                let f8 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 8); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 9 | (10 << 5) | (2 << 10) | (0 << 12) | (1 << 14));
                let f9 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 9); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 10 | (9 << 5) | (0 << 10) | (2 << 12) | (1 << 14));
                let f10 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 10); }

                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 11 | (12 << 5) | (2 << 10) | (1 << 12) | (2 << 14));
                let f11 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 11); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 12 | (11 << 5) | (0 << 10) | (1 << 12) | (0 << 14));
                let f12 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 12); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 13 | (14 << 5) | (2 << 10) | (1 << 12) | (0 << 14));
                let f13 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 13); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 14 | (13 << 5) | (0 << 10) | (1 << 12) | (2 << 14));
                let f14 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 14); }

                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 15 | (16 << 5) | (1 << 10) | (2 << 12) | (2 << 14));
                let f15 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 15); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 16 | (15 << 5) | (1 << 10) | (0 << 12) | (0 << 14));
                let f16 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 16); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 17 | (18 << 5) | (1 << 10) | (2 << 12) | (0 << 14));
                let f17 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 17); }
                r = lbm_pull(input, solid, stride, dims, cell, pos, wm_road, 18 | (17 << 5) | (1 << 10) | (0 << 12) | (2 << 14));
                let f18 = r & 4294967295; if r >> 32 { solid_mask = solid_mask | (1 << 18); }

                let rho = gpu_f32_add(gpu_f32_add(gpu_f32_add(f0, gpu_f32_add(f1, f2)), gpu_f32_add(gpu_f32_add(f3, f4), gpu_f32_add(f5, f6))),
                    gpu_f32_add(gpu_f32_add(gpu_f32_add(f7, f8), gpu_f32_add(f9, f10)),
                    gpu_f32_add(gpu_f32_add(gpu_f32_add(f11, f12), gpu_f32_add(f13, f14)),
                    gpu_f32_add(gpu_f32_add(f15, f16), gpu_f32_add(f17, f18)))));
                rho = lbm_clamp(rho, 0x3f000000, 0x3fc00000);
                let inv_rho = lbm_rcp_nr(rho);
                let ux = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f1, f2), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f7, f9), gpu_f32_add(f8, f10)), gpu_f32_sub(gpu_f32_add(f11, f13), gpu_f32_add(f12, f14)))), inv_rho);
                let uy = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f3, f4), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f7, f10), gpu_f32_add(f8, f9)), gpu_f32_sub(gpu_f32_add(f15, f17), gpu_f32_add(f16, f18)))), inv_rho);
                let uz = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f5, f6), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f11, f14), gpu_f32_add(f12, f13)), gpu_f32_sub(gpu_f32_add(f15, f18), gpu_f32_add(f16, f17)))), inv_rho);

                let u2 = gpu_f32_fma(ux, ux, gpu_f32_fma(uy, uy, gpu_f32_mul(uz, uz)));
                if gpu_f32_max(u2, 0x3d800000) == u2 { // u^2 > 0.0625 (|u| > 0.25)
                    let sc = gpu_f32_mul(0x3e800000, lbm_rsqrt_nr(u2));
                    ux = gpu_f32_mul(ux, sc);
                    uy = gpu_f32_mul(uy, sc);
                    uz = gpu_f32_mul(uz, sc);
                    u2 = 0x3d800000;
                }

                let ws_rho = gpu_f32_mul(0x3d638e39, rho);
                let wd_rho = gpu_f32_mul(0x3ce38e39, rho);

                // Symmetric non-equilibrium stress tensor Q_ij
                let np = lbm_pair_neq(f1, f2, ws_rho, ux, u2);
                let qxx = np;
                np = lbm_pair_neq(f3, f4, ws_rho, uy, u2);
                let qyy = np;
                np = lbm_pair_neq(f5, f6, ws_rho, uz, u2);
                let qzz = np;
                np = lbm_pair_neq(f7, f8, wd_rho, gpu_f32_add(ux, uy), u2);
                qxx = gpu_f32_add(qxx, np); qyy = gpu_f32_add(qyy, np); let qxy = np;
                np = lbm_pair_neq(f9, f10, wd_rho, gpu_f32_sub(ux, uy), u2);
                qxx = gpu_f32_add(qxx, np); qyy = gpu_f32_add(qyy, np); qxy = gpu_f32_sub(qxy, np);
                np = lbm_pair_neq(f11, f12, wd_rho, gpu_f32_add(ux, uz), u2);
                qxx = gpu_f32_add(qxx, np); qzz = gpu_f32_add(qzz, np); let qxz = np;
                np = lbm_pair_neq(f13, f14, wd_rho, gpu_f32_sub(ux, uz), u2);
                qxx = gpu_f32_add(qxx, np); qzz = gpu_f32_add(qzz, np); qxz = gpu_f32_sub(qxz, np);
                np = lbm_pair_neq(f15, f16, wd_rho, gpu_f32_add(uy, uz), u2);
                qyy = gpu_f32_add(qyy, np); qzz = gpu_f32_add(qzz, np); let qyz = np;
                np = lbm_pair_neq(f17, f18, wd_rho, gpu_f32_sub(uy, uz), u2);
                qyy = gpu_f32_add(qyy, np); qzz = gpu_f32_add(qzz, np); qyz = gpu_f32_sub(qyz, np);

                let q2 = gpu_f32_fma(qxx, qxx, gpu_f32_fma(qyy, qyy, gpu_f32_mul(qzz, qzz)));
                let qoff = gpu_f32_fma(qxy, qxy, gpu_f32_fma(qxz, qxz, gpu_f32_mul(qyz, qyz)));
                q2 = gpu_f32_fma(0x40000000, qoff, q2);
                let tau_eff = tau0;
                if gpu_f32_max(smag_coef, 0) != 0 && gpu_f32_max(q2, 0x2b8cbccc) == q2 {
                    let qmag = gpu_f32_mul(q2, lbm_rsqrt_nr(q2));
                    let disc = gpu_f32_fma(gpu_f32_mul(smag_coef, qmag), inv_rho, gpu_f32_mul(tau0, tau0));
                    let sdisc = gpu_f32_mul(disc, lbm_rsqrt_nr(disc));
                    tau_eff = gpu_f32_mul(0x3f000000, gpu_f32_add(tau0, sdisc));
                }
                tau_eff = lbm_clamp(tau_eff, 0x3f00624e, 0x41200000); // [0.5015, 10.0]
                // 5-face anechoic absorbing sponge (inlet, outlet, sides, ceiling; never floor iz=0).
                // Relaxes rho->1.0 on all 5 faces, and u->(u_in,0,0) only inside the inlet X sponge.
                if wall_mode != 1 {
                    let in_dist = ix;
                    let out_dist = nx - 1 - ix;
                    let sx_dist = in_dist;
                    if out_dist < sx_dist { sx_dist = out_dist; }
                    let sw_x = 4;
                    if nx >= 128 { sw_x = 16; } else if nx >= 64 { sw_x = 8; }
                    let bump = 0;
                    let sigma = 0;
                    if sx_dist < sw_x {
                        if nx >= 128 {
                            let b = sx_dist >> 1;
                            if b == 0 { bump = 0x3e800000; sigma = 0x3e3851ec; }      // 0.25, 0.18
                            else if b == 1 { bump = 0x3e428f5c; sigma = 0x3e19999a; } // 0.19, 0.15
                            else if b == 2 { bump = 0x3e0f5c29; sigma = 0x3de147ae; } // 0.14, 0.11
                            else if b == 3 { bump = 0x3dc28f5c; sigma = 0x3d99999a; } // 0.095, 0.075
                            else if b == 4 { bump = 0x3d75c28f; sigma = 0x3d3851ec; } // 0.06, 0.045
                            else if b == 5 { bump = 0x3d0f5c29; sigma = 0x3ccccccd; } // 0.035, 0.025
                            else if b == 6 { bump = 0x3c8f5c29; sigma = 0x3c656042; } // 0.0175, 0.014
                            else if b == 7 { bump = 0x3c03126f; sigma = 0x3bc49ba6; } // 0.008, 0.006
                        } else if nx >= 64 {
                            if sx_dist == 1 { bump = 0x3e4ccccd; sigma = 0x3e23d70a; }      // 0.20, 0.16
                            else if sx_dist == 2 { bump = 0x3e0f5c29; sigma = 0x3de147ae; } // 0.14, 0.11
                            else if sx_dist == 3 { bump = 0x3dc28f5c; sigma = 0x3d99999a; } // 0.095, 0.075
                            else if sx_dist == 4 { bump = 0x3d75c28f; sigma = 0x3d449ba6; } // 0.06, 0.048
                            else if sx_dist == 5 { bump = 0x3d0f5c29; sigma = 0x3ce56042; } // 0.035, 0.028
                            else if sx_dist == 6 { bump = 0x3c8f5c29; sigma = 0x3c656042; } // 0.0175, 0.014
                            else if sx_dist == 7 { bump = 0x3be56042; sigma = 0x3bc49ba6; } // 0.007, 0.006
                        } else {
                            if sx_dist == 1 { bump = 0x3e0f5c29; sigma = 0x3df5c28f; }      // 0.14, 0.12
                            else if sx_dist == 2 { bump = 0x3d75c28f; sigma = 0x3d75c28f; } // 0.06, 0.06
                            else if sx_dist == 3 { bump = 0x3ca3d70a; sigma = 0x3ca3d70a; } // 0.02, 0.02
                        }
                    }
                    if ny >= 80 && nz >= 80 {
                        let yz_dist = iy;
                        let yr = ny - 1 - iy; if yr < yz_dist { yz_dist = yr; }
                        let zr = nz - 1 - iz; if zr < yz_dist { yz_dist = zr; }
                        if yz_dist < 8 {
                            let byz = 0; let syz = 0;
                            if yz_dist == 0 { byz = 0x3e23d70a; syz = 0x3df5c28f; }      // 0.16, 0.12
                            else if yz_dist == 1 { byz = 0x3e0f5c29; syz = 0x3dd70a3d; } // 0.14, 0.105
                            else if yz_dist == 2 { byz = 0x3da3d70a; syz = 0x3da3d70a; } // 0.08, 0.08
                            else if yz_dist == 3 { byz = 0x3d4ccccd; syz = 0x3d4ccccd; } // 0.05, 0.05
                            else if yz_dist == 4 { byz = 0x3cf5c28f; syz = 0x3cf5c28f; } // 0.03, 0.03
                            else if yz_dist == 5 { byz = 0x3c75c28f; syz = 0x3c75c28f; } // 0.015, 0.015
                            else if yz_dist == 6 { byz = 0x3c03126f; syz = 0x3c03126f; } // 0.008, 0.008
                            else if yz_dist == 7 { byz = 0x3ba3d70a; syz = 0x3bc49ba6; } // 0.005, 0.006
                            bump = gpu_f32_max(bump, byz);
                            sigma = gpu_f32_max(sigma, syz);
                        }
                    }
                    if bump != 0 {
                        tau_eff = gpu_f32_add(tau_eff, bump);
                        rho = gpu_f32_fma(sigma, gpu_f32_sub(0x3f800000, rho), rho);
                        ws_rho = gpu_f32_mul(0x3d638e39, rho);
                        wd_rho = gpu_f32_mul(0x3ce38e39, rho);
                        if in_dist < sw_x {
                            let one_m_sig = gpu_f32_sub(0x3f800000, sigma);
                            ux = gpu_f32_fma(sigma, gpu_f32_sub(u_in, ux), ux);
                            uy = gpu_f32_mul(uy, one_m_sig);
                            uz = gpu_f32_mul(uz, one_m_sig);
                            u2 = gpu_f32_fma(ux, ux, gpu_f32_fma(uy, uy, gpu_f32_mul(uz, uz)));
                        }
                    }
                }
                let omega_p = lbm_rcp_nr(tau_eff);
                // Keep odd-mode relaxation bounded (tau_m <= 1.0 => omega_m >= 1.0) so
                // sharp voxel corners never radiate 2-cell odd-even dispersive ripples.
                let tau_m = lbm_clamp(
                    gpu_f32_fma(lambda_trt, lbm_rcp_nr(gpu_f32_sub(tau_eff, 0x3f000000)), 0x3f000000),
                    0x3f0ccccd, // 0.55
                    0x3f800000  // 1.00
                );
                let omega_m = lbm_rcp_nr(tau_m);

                // Collide + coalesced write + exact Mei/Ladd momentum exchange (f_pull[q] + f_post[oq]) * e_oq.
                let omegas = omega_p | (omega_m << 32);
                let feq0 = gpu_f32_mul(gpu_f32_mul(0x3eaaaaab, rho), gpu_f32_fma(0xbfc00000, u2, 0x3f800000));
                gpu_store_u32(output + cell_off, gpu_f32_sub(f0, gpu_f32_mul(omega_p, gpu_f32_sub(f0, feq0))));

                let pr = lbm_pair_collide(output, stride, cell_off, 1 | (2 << 5), f1 | (f2 << 32), ws_rho, ux, u2, omegas);
                if (solid_mask >> 1) & 1 { fx = gpu_f32_sub(fx, gpu_f32_add(f1, (pr >> 32) & 4294967295)); }
                if (solid_mask >> 2) & 1 { fx = gpu_f32_add(fx, gpu_f32_add(f2, pr & 4294967295)); }

                pr = lbm_pair_collide(output, stride, cell_off, 3 | (4 << 5), f3 | (f4 << 32), ws_rho, uy, u2, omegas);
                if (solid_mask >> 3) & 1 { fy = gpu_f32_sub(fy, gpu_f32_add(f3, (pr >> 32) & 4294967295)); }
                if (solid_mask >> 4) & 1 { fy = gpu_f32_add(fy, gpu_f32_add(f4, pr & 4294967295)); }

                pr = lbm_pair_collide(output, stride, cell_off, 5 | (6 << 5), f5 | (f6 << 32), ws_rho, uz, u2, omegas);
                if (solid_mask >> 5) & 1 { fz = gpu_f32_sub(fz, gpu_f32_add(f5, (pr >> 32) & 4294967295)); }
                if (solid_mask >> 6) & 1 { fz = gpu_f32_add(fz, gpu_f32_add(f6, pr & 4294967295)); }

                pr = lbm_pair_collide(output, stride, cell_off, 7 | (8 << 5), f7 | (f8 << 32), wd_rho, gpu_f32_add(ux, uy), u2, omegas);
                if (solid_mask >> 7) & 1 { let t = gpu_f32_add(f7, (pr >> 32) & 4294967295); fx = gpu_f32_sub(fx, t); fy = gpu_f32_sub(fy, t); }
                if (solid_mask >> 8) & 1 { let t = gpu_f32_add(f8, pr & 4294967295); fx = gpu_f32_add(fx, t); fy = gpu_f32_add(fy, t); }

                pr = lbm_pair_collide(output, stride, cell_off, 9 | (10 << 5), f9 | (f10 << 32), wd_rho, gpu_f32_sub(ux, uy), u2, omegas);
                if (solid_mask >> 9) & 1 { let t = gpu_f32_add(f9, (pr >> 32) & 4294967295); fx = gpu_f32_sub(fx, t); fy = gpu_f32_add(fy, t); }
                if (solid_mask >> 10) & 1 { let t = gpu_f32_add(f10, pr & 4294967295); fx = gpu_f32_add(fx, t); fy = gpu_f32_sub(fy, t); }

                pr = lbm_pair_collide(output, stride, cell_off, 11 | (12 << 5), f11 | (f12 << 32), wd_rho, gpu_f32_add(ux, uz), u2, omegas);
                if (solid_mask >> 11) & 1 { let t = gpu_f32_add(f11, (pr >> 32) & 4294967295); fx = gpu_f32_sub(fx, t); fz = gpu_f32_sub(fz, t); }
                if (solid_mask >> 12) & 1 { let t = gpu_f32_add(f12, pr & 4294967295); fx = gpu_f32_add(fx, t); fz = gpu_f32_add(fz, t); }

                pr = lbm_pair_collide(output, stride, cell_off, 13 | (14 << 5), f13 | (f14 << 32), wd_rho, gpu_f32_sub(ux, uz), u2, omegas);
                if (solid_mask >> 13) & 1 { let t = gpu_f32_add(f13, (pr >> 32) & 4294967295); fx = gpu_f32_sub(fx, t); fz = gpu_f32_add(fz, t); }
                if (solid_mask >> 14) & 1 { let t = gpu_f32_add(f14, pr & 4294967295); fx = gpu_f32_add(fx, t); fz = gpu_f32_sub(fz, t); }

                pr = lbm_pair_collide(output, stride, cell_off, 15 | (16 << 5), f15 | (f16 << 32), wd_rho, gpu_f32_add(uy, uz), u2, omegas);
                if (solid_mask >> 15) & 1 { let t = gpu_f32_add(f15, (pr >> 32) & 4294967295); fy = gpu_f32_sub(fy, t); fz = gpu_f32_sub(fz, t); }
                if (solid_mask >> 16) & 1 { let t = gpu_f32_add(f16, pr & 4294967295); fy = gpu_f32_add(fy, t); fz = gpu_f32_add(fz, t); }

                pr = lbm_pair_collide(output, stride, cell_off, 17 | (18 << 5), f17 | (f18 << 32), wd_rho, gpu_f32_sub(uy, uz), u2, omegas);
                if (solid_mask >> 17) & 1 { let t = gpu_f32_add(f17, (pr >> 32) & 4294967295); fy = gpu_f32_sub(fy, t); fz = gpu_f32_add(fz, t); }
                if (solid_mask >> 18) & 1 { let t = gpu_f32_add(f18, pr & 4294967295); fy = gpu_f32_add(fy, t); fz = gpu_f32_sub(fz, t); }
            }
        }
    }

    if rec_forces {
        let wfx = gpu_warp_sum_f32(fx);
        let wfy = gpu_warp_sum_f32(fy);
        let wfz = gpu_warp_sum_f32(fz);
        if tx == 0 {
            let base_lds = ty * 24;
            gpu_shared_store64(base_lds + 0, wfx);
            gpu_shared_store64(base_lds + 8, wfy);
            gpu_shared_store64(base_lds + 16, wfz);
        }
        gpu_shared_barrier();
        if tx == 0 && ty == 0 {
            let sfx = gpu_f32_add(gpu_shared_load64(0), gpu_shared_load64(24));
            let sfy = gpu_f32_add(gpu_shared_load64(8), gpu_shared_load64(32));
            let sfz = gpu_f32_add(gpu_shared_load64(16), gpu_shared_load64(40));
            let bid = (bz * gpu_grid_dim_y() + by) * gpu_grid_dim_x() + bx;
            let boff = bid * 12;
            gpu_store_u32(bforces + boff + 0, sfx);
            gpu_store_u32(bforces + boff + 4, sfy);
            gpu_store_u32(bforces + boff + 8, sfz);
        }
    }
    return 0;
}
