// D3Q19 LBM equilibrium initializer (native rdna-gfx1201, SoA FP32 layout).
// input = f_a, output = f_b, count = n_cells, w0 = u_in_f32 | (rho0_f32 << 32)
import "../../../lib/gpu.flex";

fn lbm_feq(wi, rho, eu, u2) {
    let t = gpu_f32_fma(0x40400000, eu, 0x3f800000);         // 1 + 3*eu
    t = gpu_f32_fma(gpu_f32_mul(0x40900000, eu), eu, t);     // + 4.5*eu^2
    t = gpu_f32_fma(0xbfc00000, u2, t);                      // - 1.5*u2
    return gpu_f32_mul(gpu_f32_mul(wi, rho), t);
}

fn lbm_store_both(fa, fb, off, val) {
    gpu_store_u32(fa + off, val);
    gpu_store_u32(fb + off, val);
    return 0;
}

fn kernel(index, input, output, count) {
    let packed = gpu_launch_word(0);
    let u_in = packed & 4294967295;
    let rho0 = (packed >> 32) & 4294967295;
    let nu = gpu_f32_sub(0, u_in);
    let u2 = gpu_f32_mul(u_in, u_in);
    let w0 = 0x3eaaaaab; // 1/3
    let ws = 0x3d638e39; // 1/18
    let wd = 0x3ce38e39; // 1/36
    let stride = count << 2;
    let cell_off = index << 2;

    lbm_store_both(input, output, cell_off, lbm_feq(w0, rho0, 0, u2));
    let fp = lbm_feq(ws, rho0, u_in, u2);
    let fm = lbm_feq(ws, rho0, nu, u2);
    let fz = lbm_feq(ws, rho0, 0, u2);
    lbm_store_both(input, output, stride * 1 + cell_off, fp);
    lbm_store_both(input, output, stride * 2 + cell_off, fm);
    lbm_store_both(input, output, stride * 3 + cell_off, fz);
    lbm_store_both(input, output, stride * 4 + cell_off, fz);
    lbm_store_both(input, output, stride * 5 + cell_off, fz);
    lbm_store_both(input, output, stride * 6 + cell_off, fz);

    let dp = lbm_feq(wd, rho0, u_in, u2);
    let dm = lbm_feq(wd, rho0, nu, u2);
    let dz = lbm_feq(wd, rho0, 0, u2);
    lbm_store_both(input, output, stride * 7 + cell_off, dp);
    lbm_store_both(input, output, stride * 8 + cell_off, dm);
    lbm_store_both(input, output, stride * 9 + cell_off, dp);
    lbm_store_both(input, output, stride * 10 + cell_off, dm);
    lbm_store_both(input, output, stride * 11 + cell_off, dp);
    lbm_store_both(input, output, stride * 12 + cell_off, dm);
    lbm_store_both(input, output, stride * 13 + cell_off, dp);
    lbm_store_both(input, output, stride * 14 + cell_off, dm);
    lbm_store_both(input, output, stride * 15 + cell_off, dz);
    lbm_store_both(input, output, stride * 16 + cell_off, dz);
    lbm_store_both(input, output, stride * 17 + cell_off, dz);
    lbm_store_both(input, output, stride * 18 + cell_off, dz);
    return 0;
}
