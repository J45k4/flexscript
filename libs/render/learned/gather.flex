import "../../../lib/gpu.flex";
import "features.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    return ld_features(output+index*ld_row_bytes(),input,gpu_launch_word(2),
        gpu_launch_word(0),gpu_launch_word(1),index+gpu_launch_word(3));
}
fn main() {return 78;}
