// One wave per macroblock. Each lane computes one 4-sample edge segment.
// The strengths depend only on syntax and motion, so all blocks can run at
// once. Save one descriptor per lane for the ordered sample passes.
import "../../../lib/gpu.flex";
import "../avc_filter_math.flex";

fn avcg_param(table,bs,qp) {
    return gpu_load_u32(table+16*qp+4*(bs-1));
}
fn avcg_strength(table,mb,x,lane,count) {
    if mb<gpu_launch_word(0) || mb>=gpu_launch_word(1) {return 0;}
    let meta=table+832;let mvs=meta+32*count;
    let q=meta+32*mb;
    let edge=(lane>>2)&3;let seg=lane&3;
    if (edge&1) && load8(q+3) {return 0;}
    let prev=1;let across=1;let along=4;let border=!x;
    if lane>=16 {
        prev=gpu_grid_dim_x();across=4;along=1;border=mb<prev;
    }
    let other=mb;let j=edge*across+seg*along;let i=j-across;
    if !edge {
        other=mb-prev;
        if border || other<gpu_launch_word(2) {return 0;}
        i=j+3*across;
    }
    let bs=avc_db_strength(meta,mvs,other,mb,i,j);
    if !bs {return 0;}
    let p=meta+32*other;
    let y=avcg_param(table,bs,(load8(p)+load8(q)+1)>>1);
    if edge&1 {return y;}
    let u=avcg_param(table,bs,(load8(p+1)+load8(q+1)+1)>>1);
    let v=avcg_param(table,bs,((load8(p+31)>>2)+(load8(q+31)>>2)+1)>>1);
    return y|(u<<20)|(v<<40);
}
fn kernel(index,input,output,count) {
    // Coalesced reads of 8 luma and 4 chroma bytes per thread cover the
    // mapped picture once. Start both scratch images and the result from
    // those bytes, so a wave with no active edges needs no further work.
    let src=gpu_launch_word(4);let dst=gpu_launch_word(3);
    let y=gpu_load_u64(src+index*8);
    let uv=gpu_load_u32(src+count*8+index*4);
    store64(dst+index*8,y);
    gpu_store_u32(dst+count*8+index*4,uv);
    dst=dst+count*12;
    store64(dst+index*8,y);
    gpu_store_u32(dst+count*8+index*4,uv);
    dst=gpu_launch_word(5);
    store64(dst+index*8,y);
    gpu_store_u32(dst+count*8+index*4,uv);
    store64(output+index*8,avcg_strength(input,index>>5,gpu_block_x(),gpu_lane(),count>>5));
    return 0;
}
