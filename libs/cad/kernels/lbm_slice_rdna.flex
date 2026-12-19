// Extracts macroscopic (ux, uy, uz, rho) FP32 slice from D3Q19 SoA buffer.
// input = f_a, output = slice_out (16 bytes/entry).
// w0 = nx | (ny << 20) | (nz << 40)
// w1 = mode (0=XZ at iy_slice, 1=XY at iz_slice) | (slice_idx << 8)
// w2 = solid_u8_ptr
// w3 = n_cells
import "../../../lib/gpu.flex";

fn lbm_rcp_nr(x) {
    let r = gpu_f32_rcp_approx(x);
    return gpu_f32_mul(r, gpu_f32_sub(0x40000000, gpu_f32_mul(x, r)));
}

fn kernel(index, input, output, count) {
    let dims = gpu_launch_word(0);
    let nx = dims & 1048575;
    let ny = (dims >> 20) & 1048575;
    let nz = (dims >> 40) & 1048575;
    let w1 = gpu_launch_word(1);
    let mode = w1 & 255;
    let slice_idx = (w1 >> 8) & 1048575;
    let solid = gpu_launch_word(2);
    let n_cells = gpu_launch_word(3);
    let stride = n_cells << 2;

    let ix = index % nx;
    let j = index / nx;
    let iy = slice_idx;
    let iz = j;
    if mode == 1 {
        iy = j;
        iz = slice_idx;
    }
    if iy >= ny || iz >= nz { return 0; }
    let cell = (iz * ny + iy) * nx + ix;
    let ooff = index << 4;
    if load8(solid + cell) {
        gpu_store_u32(output + ooff + 0, 0);
        gpu_store_u32(output + ooff + 4, 0);
        gpu_store_u32(output + ooff + 8, 0);
        gpu_store_u32(output + ooff + 12, 0xbf800000); // -1.0f sentinel for solid
        return 0;
    }
    let coff = cell << 2;
    let f0 = gpu_load_u32(input + stride * 0 + coff);
    let f1 = gpu_load_u32(input + stride * 1 + coff);
    let f2 = gpu_load_u32(input + stride * 2 + coff);
    let f3 = gpu_load_u32(input + stride * 3 + coff);
    let f4 = gpu_load_u32(input + stride * 4 + coff);
    let f5 = gpu_load_u32(input + stride * 5 + coff);
    let f6 = gpu_load_u32(input + stride * 6 + coff);
    let f7 = gpu_load_u32(input + stride * 7 + coff);
    let f8 = gpu_load_u32(input + stride * 8 + coff);
    let f9 = gpu_load_u32(input + stride * 9 + coff);
    let f10 = gpu_load_u32(input + stride * 10 + coff);
    let f11 = gpu_load_u32(input + stride * 11 + coff);
    let f12 = gpu_load_u32(input + stride * 12 + coff);
    let f13 = gpu_load_u32(input + stride * 13 + coff);
    let f14 = gpu_load_u32(input + stride * 14 + coff);
    let f15 = gpu_load_u32(input + stride * 15 + coff);
    let f16 = gpu_load_u32(input + stride * 16 + coff);
    let f17 = gpu_load_u32(input + stride * 17 + coff);
    let f18 = gpu_load_u32(input + stride * 18 + coff);
    let rho = gpu_f32_add(gpu_f32_add(gpu_f32_add(f0, gpu_f32_add(f1, f2)), gpu_f32_add(gpu_f32_add(f3, f4), gpu_f32_add(f5, f6))),
        gpu_f32_add(gpu_f32_add(gpu_f32_add(f7, f8), gpu_f32_add(f9, f10)),
        gpu_f32_add(gpu_f32_add(gpu_f32_add(f11, f12), gpu_f32_add(f13, f14)),
        gpu_f32_add(gpu_f32_add(f15, f16), gpu_f32_add(f17, f18)))));
    let inv = 0;
    if gpu_f32_max(rho, 0x38d1b717) == rho { inv = lbm_rcp_nr(rho); }
    let ux = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f1, f2), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f7, f9), gpu_f32_add(f8, f10)), gpu_f32_sub(gpu_f32_add(f11, f13), gpu_f32_add(f12, f14)))), inv);
    let uy = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f3, f4), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f7, f10), gpu_f32_add(f8, f9)), gpu_f32_sub(gpu_f32_add(f15, f17), gpu_f32_add(f16, f18)))), inv);
    let uz = gpu_f32_mul(gpu_f32_add(gpu_f32_sub(f5, f6), gpu_f32_add(gpu_f32_sub(gpu_f32_add(f11, f14), gpu_f32_add(f12, f13)), gpu_f32_sub(gpu_f32_add(f15, f18), gpu_f32_add(f16, f17)))), inv);
    gpu_store_u32(output + ooff + 0, ux);
    gpu_store_u32(output + ooff + 4, uy);
    gpu_store_u32(output + ooff + 8, uz);
    gpu_store_u32(output + ooff + 12, rho);
    return 0;
}
