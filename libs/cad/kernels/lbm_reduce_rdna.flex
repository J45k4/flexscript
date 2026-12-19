// Reduces per-block [Fx, Fy, Fz] FP32 forces into output[step_idx * 12].
// Single 512-thread workgroup (gx=1, bx=512, group_bytes=512).
// input = block_forces, output = step_forces, count = 512.
// w0 = n_blocks, w1 = step_idx.
import "../../../lib/gpu.flex";

fn kernel(index, input, output, count) {
    let n_blocks = gpu_launch_word(0);
    let step_idx = gpu_launch_word(1);
    let tid = gpu_thread_x();
    let fx = 0; let fy = 0; let fz = 0;
    let i = tid;
    while i < n_blocks {
        let off = i * 12;
        fx = gpu_f32_add(fx, gpu_load_u32(input + off + 0));
        fy = gpu_f32_add(fy, gpu_load_u32(input + off + 4));
        fz = gpu_f32_add(fz, gpu_load_u32(input + off + 8));
        i = i + 512;
    }
    let wfx = gpu_warp_sum_f32(fx);
    let wfy = gpu_warp_sum_f32(fy);
    let wfz = gpu_warp_sum_f32(fz);
    let lane = tid & 31;
    let wave = tid >> 5;
    if lane == 0 {
        let bo = wave * 24;
        gpu_shared_store64(bo + 0, wfx);
        gpu_shared_store64(bo + 8, wfy);
        gpu_shared_store64(bo + 16, wfz);
    }
    gpu_shared_barrier();
    if tid == 0 {
        let sfx = 0; let sfy = 0; let sfz = 0;
        let w = 0;
        while w < 16 {
            let bo = w * 24;
            sfx = gpu_f32_add(sfx, gpu_shared_load64(bo + 0));
            sfy = gpu_f32_add(sfy, gpu_shared_load64(bo + 8));
            sfz = gpu_f32_add(sfz, gpu_shared_load64(bo + 16));
            w = w + 1;
        }
        let ooff = step_idx * 12;
        gpu_store_u32(output + ooff + 0, sfx);
        gpu_store_u32(output + ooff + 4, sfy);
        gpu_store_u32(output + ooff + 8, sfz);
    }
    return 0;
}
