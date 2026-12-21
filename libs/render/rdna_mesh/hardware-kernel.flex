import "../../../lib/gpu.flex";
import "hardware.flex";
fn kernel(index,input,output,count) {
    let r=input+index*48;
    let hit=mesh_hw_hit(gpu_launch_word(0),gpu_launch_word(1),load64(r),load64(r+8),load64(r+16),
                     load64(r+24),load64(r+32),load64(r+40));
    store64(output+index*8,hit);
    return 0;
}
fn main(){return 78;}
