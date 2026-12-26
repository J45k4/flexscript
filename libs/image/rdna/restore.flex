import "common.flex";
import "../restore-features.flex";

// Share the exact inference math (including coverage) with the CPU. Each
// work item keeps a private 256-byte patch, reused as it advances down a
// column. The dispatch never needs scratch proportional to image height.
fn bytes_load32(p) {return gpu_load_u32(p);}
fn bytes_store32(p,v) {return gpu_store_u32(p,v);}
fn bytes_copy(dst,src,n) {
    let j=0;
    while j<n {gpu_store_u32(dst+j,gpu_load_u32(src+j));j=j+4;}
    return dst;
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w {return 0;}
    let p=gpu_launch_word(2)+256*index;
    let weights=gpu_launch_word(3);let alpha=gpu_launch_word(4);
    let variance=gpu_launch_word(5);
    while y<h {
        let mixed=imr_patch(p,input,w,h,x,y,alpha);
        let opacity=255;if alpha {opacity=load8(p+51);}
        if variance {
            gpu_store_u32(output+4*(y*w+x),imr_denoise_pixel(p,weights,variance,opacity));
        }else {
            imr_super_pixel(p,weights,mixed,opacity,output+8*(2*y*w+x),w*8);
        }
        y=y+gpu_launch_word(6);
    }
    return 0;
}
fn main() {return 78;}
