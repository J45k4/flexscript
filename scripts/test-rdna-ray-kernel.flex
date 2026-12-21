import "../lib/rdna.flex";

fn kernel(index,input,output,count) {
    let ray=input+128+index*32;
    let node=input+(index&1)*64;
    let t=gpu_rdna_triangle_t(node,gpu_load_u32(ray),gpu_load_u32(ray+4),
        gpu_load_u32(ray+8),gpu_load_u32(ray+12),gpu_load_u32(ray+16),
        gpu_load_u32(ray+20),gpu_load_u32(ray+24));
    store64(output+index*8,t);
    return 0;
}
fn main() {return 78;}
