import "common.flex";
import "../filters-histogram.flex";

// Split bins over 64 banks to keep a flat sky or an opaque alpha plane from
// serializing the entire grid. The second dispatch merges them in VRAM.
fn kernel(index,input,output,count) {
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    let w=gpu_launch_word(0);let channel=gpu_launch_word(2);
    let stage=gpu_launch_word(3);
    if stage>=2 {
        // One lane reduces a fixed 256-entry histogram. Keep both the
        // threshold and the equalization table resident for the pixel pass.
        if index {return 0;}
        let n=w*gpu_launch_word(1);
        if stage==2 {store64(output,im_filter_otsu(input,n,output+8));}
        else {im_filter_equal_lut(input,n);}
    }else if stage==1 {
        let sum=0;let bank=0;
        while bank<64 {
            sum=sum+gpu_load_u64(input+8*(bank*256+x));bank=bank+1;
        }
        store64(output+8*x,sum);
    }else if x<w {
        let pos=y*w+x;let v=gpu_load_u32(input+pos*4);
        let bin=(v>>(channel*8))&255;
        if channel==4 {bin=imk_luma(v);}
        gpu_device_add64(output+8*((pos&63)*256+bin),1);
    }
    return 0;
}
fn main() {return 78;}
