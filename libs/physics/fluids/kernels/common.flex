import "../../../../lib/gpu.flex";
import "../fields.flex";

// 8 x 4 x 4 workgroups unless a kernel explicitly states otherwise.
// Every field has two ghost cells on each side for the limiter stencil.
fn gas_kx() {return gpu_block_x()*8+gpu_thread_x();}
fn gas_ky() {return gpu_block_y()*4+gpu_thread_y();}
fn gas_kz() {return gpu_block_z()*4+gpu_thread_z();}
fn gas_at(n) {
    let x=gas_kx();let y=gas_ky();let z=gas_kz();
    if x>=n || y>=n || z>=n {return 0;}
    return gas_offset(n,x,y,z);
}
fn gas_tile(n) {
    return gpu_block_x()+((n+7)>>3)*(gpu_block_y()+((n+3)>>2)*gpu_block_z());
}
fn gas_dormant(n,active) {
    if !active {return 0;}
    return !load64(active+gas_tile(n)*8);
}
