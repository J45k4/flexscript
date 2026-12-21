// Same independent reference data as the generic RDNA mesh kernel.
import "../../libs/render/path/traversal.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let r=input+index*48;
    let hit=pt_mesh_hit(gpu_launch_word(0),gpu_launch_word(1),load64(r),load64(r+8),load64(r+16),
        load64(r+24),load64(r+32),load64(r+40));
    store64(output+index*8,hit);return 0;
}
fn main(){return 78;}
