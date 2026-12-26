import "common.flex";

// Match the scalar path for negative as well as positive half-way values.
fn imk_round(v,d,bias) {
    let neg=v<0;
    if neg {v=-v;}
    v=v+(d>>1);
    if d==256 {v=v>>8;}
    else if d!=1 {v=v/d;}
    if neg {v=-v;}
    return imk_clamp(v+bias,256);
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w {return 0;}
    let side=gpu_launch_word(2);let k=gpu_launch_word(3);
    let r=0;let g=0;let b=0;
    let dy=0;
    while dy<side {
        let row=input+4*w*imk_clamp(y+dy-(side>>1),h);
        let dx=0;
        while dx<side {
            let v=gpu_load_u32(row+4*imk_clamp(x+dx-(side>>1),w));
            let weight=gpu_load_u64(k);
            r=r+weight*(v&255);
            g=g+weight*((v>>8)&255);
            b=b+weight*((v>>16)&255);
            dx=dx+1;k=k+8;
        }
        dy=dy+1;
    }
    let p=4*(y*w+x);let center=gpu_load_u32(input+p);
    let d=gpu_launch_word(4);let bias=gpu_launch_word(5);
    gpu_store_u32(output+p,imk_pack(center,imk_round(r,d,bias),
        imk_round(g,d,bias),imk_round(b,d,bias)));
    return 0;
}
fn main() {return 78;}
