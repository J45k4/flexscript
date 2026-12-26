// H.265 inverse integer cosine transform. A workgroup owns a whole
// 4x4, 8x8, 16x16 or 32x32 transform. Each pass rounds and clips
// independently, including the intermediate values at Main 10 depth.
import "../../../lib/gpu.flex";

fn hevc_tx_clip(v) {
    if v< -32768 {return -32768;}
    if v>32767 {return 32767;}
    return v;
}
// The opposite row has all odd-frequency signs reversed. Compute both
// outputs from one matrix row, one accumulator per frequency parity.
fn hevc_tx_dot(src,step,row,n,shift) {
    let even=1<<(shift-1);let odd=0;
    while n {
        let weights=gpu_load_u32(row);
        let a=gpu_shared_load64(src);let b=gpu_shared_load64(src+step);
        let c=gpu_shared_load64(src+2*step);let d=gpu_shared_load64(src+3*step);
        even=even+a*((weights&255)-128)+c*(((weights>>16)&255)-128);
        odd=odd+b*(((weights>>8)&255)-128)+d*((weights>>24)-128);
        src=src+4*step;row=row+4;n=n-4;
    }
    let lo=hevc_tx_clip((even+odd)>>shift);let hi=hevc_tx_clip((even-odd)>>shift);
    return (lo&65535)|(hi<<16);
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let lg=gpu_launch_word(3);let matrix=gpu_launch_word(4);
    let job=gpu_load_u32(input+4*gpu_block_x());
    let x=job&16383;let y=(job>>14)&16383;let c=job>>28;let sub=c!=0;
    // The entire group takes the same branch. An intra neighbour may
    // already have consumed this transform during CPU bitstream decoding.
    let meta=gpu_launch_word(5)+((y<<sub)>>2)*2*w+((x<<sub)>>2)*8;
    if ((load8(meta+4)>>(2*c+sub))&(7>>sub))!=lg-1 {return 0;}
    if sub {output=output+2*w*h+(c-1)*(w*h>>1);w=w>>1;}
    output=output+2*(y*w+x);
    let n=1<<lg;let area=n*n;let lane=gpu_thread_x();let lanes=gpu_block_dim_x();
    let i=lane;
    while i<area {
        let v=gpu_load_u16(output+2*((i>>lg)*w+(i&(n-1))));
        gpu_shared_store64(8*i,(v<<48)>>48);i=i+lanes;
    }
    gpu_shared_barrier();
    i=lane;
    while i<(area>>1) {
        let col=i&(n-1);let row=i-col;
        let v=hevc_tx_dot(8*col,8*n,matrix+row,n,7);
        gpu_shared_store64(8*(area+i),(v<<48)>>48);
        gpu_shared_store64(8*(2*area-n-row+col),v>>16);i=i+lanes;
    }
    gpu_shared_barrier();
    i=lane;
    while i<(area>>1) {
        let col=i&((n>>1)-1);let row=i>>(lg-1);
        let v=hevc_tx_dot(8*(area+row*n),8,matrix+col*n,n,20-gpu_launch_word(2));
        let p=output+2*(row*w+col);let q=output+2*(row*w+n-1-col);
        store8(p,v);store8(p+1,v>>8);
        store8(q,v>>16);store8(q+1,v>>24);i=i+lanes;
    }
    return 0;
}
fn main() {return 78;}
