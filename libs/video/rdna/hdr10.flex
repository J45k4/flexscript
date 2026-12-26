// Resolve a 2x2 square of linear Q12 film into PQ 10-bit planar 4:2:0.
import "../../../lib/gpu.flex";
import "../hdr10_color.flex";

// A composited HUD is already display-referred. Replace just the pixels
// changed by that overlay, keeping every uncovered highlight in HDR.
fn vh_device_pixel(p,i) {
    let overlay=gpu_launch_word(4);
    if overlay {
        let a=gpu_load_u32(overlay+i*4);
        let b=gpu_load_u32(overlay+(gpu_launch_word(1)+i)*4);
        if (a&16777215)!=(b&16777215) {
            let t=gpu_launch_word(6);
            return load64(t+8*(b&255))|(load64(t+8*((b>>8)&255))<<16)|(load64(t+8*((b>>16)&255))<<32);
        }
    }
    return load64(p+i*8);
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let n=gpu_launch_word(1);let table=gpu_launch_word(3);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w/2 {return 0;}
    let i=2*(y*w+x);
    let a=vh_device_pixel(input,i);let b=vh_device_pixel(input,i+1);
    let c=vh_device_pixel(input,i+w);let d=vh_device_pixel(input,i+w+1);
    if gpu_launch_word(5)==2 {
        store64(output+8*i,a);store64(output+8*i+8,b);
        store64(output+8*(i+w),c);store64(output+8*(i+w+1),d);
        return 0;
    }
    let u=output+2*n+y*w+x*2;
    return vh_quad(vh_scene(table,a),vh_scene(table,b),vh_scene(table,c),vh_scene(table,d),
                   output+2*i,w*2,u,u+n/2);
}
fn main() {return 78;}
