import "../../../lib/gpu.flex";
import "../compute-math.flex";

// The host supplies the exact same fixed-point sin/cos table as the CPU.
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let band=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();let z=gpu_block_z();
    if x>=n {return 0;}
    let value=band;let clip=gpu_launch_word(2);
    if clip {value=cg_gyroid_adjusted(input+x*48,input+y*48,input+z*48,input+n*48);}
    else if x && y && z && x<n-1 && y<n-1 && z<n-1 {
        value=cg_gyroid_value(input+x*48,input+y*48,input+z*48,band);
    }
    store64(output+((z*n+y)*n+x)*8,value);return 0;
}
