import "common.flex";

// Reuse the CPU's Q20 tables for both Gaussians. The RGB product is
// rounded only once to Q26. Even a white 15x15 patch fits signed i64.
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w {return 0;}
    let pos=4*(y*w+x);let center=gpu_load_u32(input+pos);
    let radius=gpu_launch_word(2);let spatial=gpu_launch_word(3);let range=gpu_launch_word(4);
    let rt=range-8*(center&255);let gt=range-8*((center>>8)&255);let bt=range-8*((center>>16)&255);
    let r=0;let g=0;let b=0;let total=0;let dy=-radius;
    while dy<=radius {
        let row=input+4*w*imk_clamp(y+dy,h);let dx=-radius;
        while dx<=radius {
            let v=gpu_load_u32(row+4*imk_clamp(x+dx,w));
            let red=v&255;let green=(v>>8)&255;let blue=(v>>16)&255;
            let color=gpu_load_u64(rt+8*red)*gpu_load_u64(gt+8*green)*gpu_load_u64(bt+8*blue);
            let weight=((color+(1<<33))>>34)*gpu_load_u64(spatial);
            total=total+weight;r=r+red*weight;g=g+green*weight;b=b+blue*weight;
            spatial=spatial+8;dx=dx+1;
        }
        dy=dy+1;
    }
    let half=total>>1;
    gpu_store_u32(output+pos,imk_pack(center,(r+half)/total,(g+half)/total,(b+half)/total));
    return 0;
}
fn main() {return 78;}
