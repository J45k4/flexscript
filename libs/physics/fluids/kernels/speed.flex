import "common.flex";

// A whole wave reduces a batch of 256 velocities (or previous partials).
// Padding lanes remain live for all five shuffles.
fn kernel(index,input,output,count) {
    let end=gpu_launch_word(2);
    let raw=gpu_launch_word(1);
    let first=gpu_block_x()*256;let i=first+gpu_thread_x();
    let maximum=0;
    while i<first+256 && i<end {
        let value=load64(input+i*8);
        if raw {value=gas_linf(value);}
        maximum=gas_max(maximum,value);i=i+32;
    }
    let step=16;
    while step {
        let other=gpu_shuffle(maximum,gpu_thread_x()^step,4294967295);
        maximum=gas_max(maximum,other);step=step>>1;
    }
    if !gpu_thread_x() {store64(output+gpu_block_x()*8,maximum);}
    return 0;
}
fn main() {return 78;}
