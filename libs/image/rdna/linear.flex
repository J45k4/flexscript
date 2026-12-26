import "common.flex";

fn kernel(index,input,output,count) {
    let x=gpu_block_x()*64+gpu_thread_x();let w=gpu_launch_word(0);
    if x>=w {return 0;}
    let pos=gpu_block_y()*w+x;let lut=gpu_launch_word(3);
    if !gpu_launch_word(2) {
        let v=gpu_load_u32(input+4*pos);
        let r=gpu_load_u64(lut+8*(v&255));
        let g=gpu_load_u64(lut+8*((v>>8)&255));
        let b=gpu_load_u64(lut+8*((v>>16)&255));
        let a=((v>>24)*4096+127)/255;
        store64(output+8*pos,r|(g<<16)|(b<<32)|(a<<48));
    }else {
        let v=gpu_load_u64(input+8*pos);let a=255;
        if gpu_launch_word(4) {a=imk_clamp((((v>>48)&65535)*255+2048)>>12,256);}
        let r=load8(lut+(v&65535));let g=load8(lut+((v>>16)&65535));
        let b=load8(lut+((v>>32)&65535));
        gpu_store_u32(output+4*pos,r|(g<<8)|(b<<16)|(a<<24));
    }
    return 0;
}
fn main() {return 78;}
