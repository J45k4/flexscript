// One lane owns four consecutive lines across a luma edge. Adjacent edges
// are eight samples apart and even the strong filter reads only p3..q3.
// The HSA dispatch barrier makes vertical writes visible to the second pass.
import "hevc_device.flex";

fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let horizontal=gpu_launch_word(7);
    let x=gpu_block_x()*gpu_block_dim_x()+gpu_thread_x();
    let y=gpu_block_y();
    let d=2;let step=2*w;let across=8;
    if horizontal {
        x=x*4;y=y*8;d=2*w;step=2;across=2*w;
        if !y || x>=w {return 0;}
    }else {
        x=x*8;y=y*4;
        if !x || x>=w {return 0;}
    }

    // The metadata and motion arrays both index the same raster of 4x4s.
    let off=(y>>2)*2*w+(x>>2)*8;
    let q=gpu_launch_word(3)+off;
    let fq=gpu_load_u16(q+2);
    let edges=(fq>>horizontal)&5;
    if !edges {return 0;}
    let fp=gpu_load_u16(q-across+2);
    let writep=!(fp&64);let writeq=!(fq&64);
    if !writep && !writeq {return 0;}
    let flags=fp|fq;let bs=1;
    if flags&16 {bs=2;}
    else if !(edges&4) || !(flags&32) {
        let mv=output+3*w*h+2*off;
        if !hevc_db_motion_strength(mv-2*across,mv) {return 0;}
    }

    // Average biased QPs directly. The host builds one row per QpY+12
    // with beta, luma tC for each strength, Cb tC and Cr tC.
    let qp=((fp>>8)+(fq>>8)+1)>>1;
    let row=input+8*qp;
    let max=(1<<gpu_launch_word(2))-1;
    hevc_db_luma(output+2*(y*w+x),d,step,gpu_load_u16(row),load8(row+1+bs),writep,writeq,max);
    let edge=x;if horizontal {edge=y;}
    if bs==2 && !((x|y)&7) && !(edge&8) {
        if horizontal {d=w;}else {step=w;}
        q=output+2*w*h+(y>>1)*w+x;
        hevc_db_chroma_samples(q,d,step,load8(row+4),writep,writeq,max);
        hevc_db_chroma_samples(q+((w*h)>>1),d,step,load8(row+5),writep,writeq,max);
    }
    return 0;
}
fn main(){return 78;}
