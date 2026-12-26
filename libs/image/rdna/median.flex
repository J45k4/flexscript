import "common.flex";

// Parallel rank selection. Each bit probe counts how many samples are
// at least the trial value. This uses constant register space at radius 7.
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w {return 0;}
    let radius=gpu_launch_word(2);
    let half=2*radius*(radius+1);
    let r=0;let g=0;let b=0;let bit=128;
    while bit {
        let nr=0;let ng=0;let nb=0;
        let dy=-radius;
        while dy<=radius {
            let row=input+4*w*imk_clamp(y+dy,h);
            let dx=-radius;
            while dx<=radius {
                let v=gpu_load_u32(row+4*imk_clamp(x+dx,w));
                nr=nr+((v&255)>=r+bit);
                ng=ng+(((v>>8)&255)>=g+bit);
                nb=nb+(((v>>16)&255)>=b+bit);
                dx=dx+1;
            }
            dy=dy+1;
        }
        r=r+bit*(nr>half);g=g+bit*(ng>half);b=b+bit*(nb>half);
        bit=bit>>1;
    }
    let pos=4*(y*w+x);
    gpu_store_u32(output+pos,imk_pack(gpu_load_u32(input+pos),r,g,b));
    return 0;
}
fn main() {return 78;}
