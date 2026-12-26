// RGBA8 to limited BT.709 NV12 in the linear DMA-BUF consumed by VCN.
// One lane writes a full 2x2 luma footprint plus its interleaved Cb, Cr.
// Replicate the visible edge in the padding of the final macroblock.
import "../../../lib/gpu.flex";
import "../avc_color.flex";

fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let stride=gpu_launch_word(2);let plane=gpu_launch_word(3);
    let x=2*(gpu_block_x()*64+gpu_thread_x());let y=2*gpu_block_y();
    if x>=stride {return 0;}
    let sx=x;let sy=y;if sx>=w {sx=w-2;}if sy>=h {sy=h-2;}
    let p=input+4*(sy*w+sx);
    let a=gpu_load_u32(p);let b=gpu_load_u32(p+4);
    let d=gpu_load_u32(p+4*w);let e=gpu_load_u32(p+4*w+4);
    let dst=output+y*stride+x;let uv=output+plane+(y>>1)*stride+x;
    avce_quad(a,b,d,e,dst,stride,uv,uv+1);
    if x>=w || y>=h {
        if x>=w {a=b;d=e;}
        if y>=h {a=d;b=e;}
        store8(dst,avce_y(a));store8(dst+1,avce_y(b));
        store8(dst+stride,avce_y(d));store8(dst+stride+1,avce_y(e));
    }
    return 0;
}
fn main() {return 78;}
