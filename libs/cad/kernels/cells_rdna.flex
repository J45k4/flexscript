import "../../../lib/gpu.flex";
import "../compute-math.flex";

// One workgroup per row of cells. No floating point classification at the
// isovalue, and no races over the shared faces of neighbouring cells.
fn kernel(index,input,output,count) {
    let nx=gpu_launch_word(0);let ny=gpu_launch_word(1);
    let x=gpu_thread_x();let y=gpu_block_y();let z=gpu_block_z();
    if x>=nx {return 0;}
    let row=(nx+1)*8;let slab=row*(ny+1);
    let p=input+x*8+y*row+z*slab;
    let level=gpu_launch_word(2);let mask=0;
    if gpu_launch_word(3) {mask=cg_band_masks(p,row,slab,level);}
    else {mask=cg_cell_mask(p,row,slab,level);}
    store64(output+((z*ny+y)*nx+x)*8,mask);return 0;
}
