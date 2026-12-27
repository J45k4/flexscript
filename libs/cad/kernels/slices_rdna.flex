import "../../../lib/gpu.flex";

// Each wave classifies 32 triangles at a mid-layer plane. Low bits mark
// half-open contour cuts. High bits mark faces in the wider skin slab.
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let depth=gpu_launch_word(1);
    let i=gpu_block_x()*64+gpu_thread_x();let layer=gpu_block_y();
    let z=load64(input+n*16+layer*8);let cut=0;let skin=0;
    if i<n {
        let lo=load64(input+i*16);let hi=load64(input+i*16+8);
        cut=lo<=z && hi>z;skin=lo<z+depth && hi>=z-depth;
    }
    let edges=gpu_ballot(cut,4294967295);let faces=gpu_ballot(skin,4294967295);
    if !(i&31) && i<n {
        let offset=layer*((n+31)>>5)+(i>>5);
        store64(output+offset*8,edges|(faces<<32));
    }
    return 0;
}
