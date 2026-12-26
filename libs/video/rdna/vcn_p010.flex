// Linear Rec.709 Q12 to HDR10. Feed the VA-API surface directly. P010
// stores each 10-bit code in the high bits of a little-endian word.
import "../../../lib/gpu.flex";
import "../hdr10_color.flex";

fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let stride=gpu_launch_word(2);let plane=gpu_launch_word(3);let table=gpu_launch_word(4);
    let x=2*(gpu_block_x()*64+gpu_thread_x());let y=2*gpu_block_y();
    let sx=x;let sy=y;if sx>=w {sx=w-2;}if sy>=h {sy=h-2;}
    let p=input+8*(sy*w+sx);
    let a=vh_scene(table,load64(p));let b=vh_scene(table,load64(p+8));
    let c=vh_scene(table,load64(p+8*w));let d=vh_scene(table,load64(p+8*w+8));
    let dst=output+y*stride+x*2;let uv=output+plane+(y>>1)*stride+x*2;
    gpu_store_u32(uv,vh_chroma(a,b,c,d)<<6);
    // Copy edge samples into the coded picture's padding.
    if x>=w {a=b;c=d;}
    if y>=h {a=c;b=d;}
    gpu_store_u32(dst,(vh_luma(a)<<6)|(vh_luma(b)<<22));
    gpu_store_u32(dst+stride,(vh_luma(c)<<6)|(vh_luma(d)<<22));
    return 0;
}
fn main() {return 78;}
