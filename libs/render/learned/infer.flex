import "../../../lib/gpu.flex";
import "network.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let c=ld_predict(input+index*ld_row_bytes(),gpu_launch_word(4));
    store64(output+index*8,c);return 0;
}
fn main() {return 78;}
