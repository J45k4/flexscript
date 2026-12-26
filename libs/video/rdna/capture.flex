// Display RGBA8 in VRAM to tightly packed limited-range BT.709 4:2:0
// in mapped host memory. One lane owns four luma samples and one Cb/Cr pair.
import "../../../lib/gpu.flex";
import "../avc_color.flex";

fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let n=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w/2 {return 0;}
    let i=2*(y*w+x);let p=input+i*4;let c=output+n+y*(w/2)+x;
    return avce_quad(gpu_load_u32(p),gpu_load_u32(p+4),
                     gpu_load_u32(p+w*4),gpu_load_u32(p+w*4+4),
                     output+i,w,c,c+n/4);
}
fn main() {return 78;}
