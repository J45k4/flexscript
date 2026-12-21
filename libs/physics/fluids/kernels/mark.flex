import "common.flex";

// A single wave examines both ping-pong buffers for an 8x4x4 brick. Reading
// both prevents an old value resurfacing when a dormant brick becomes active.
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);
    let x=gas_kx();let y=gas_ky();let z=gpu_block_z()*4;
    let v=0;
    if x<n && y<n {
        let i=0;
        while i<4 && z+i<n {
            let at=gas_offset(n,x,y,z+i);
            v=v|load64(input+at)|load64(gpu_launch_word(1)+at);
            i=i+1;
        }
    }
    let mask=gpu_ballot(v!=0,4294967295);
    if !gpu_thread_x() && !gpu_thread_y() {
        let dx=((n+7)>>3)+2;let dy=((n+3)>>2)+2;
        let tile=gpu_block_x()+1+dx*(gpu_block_y()+1+dy*(gpu_block_z()+1));
        store64(output+tile*8,mask);
    }
    return 0;
}
fn main() {return 78;}
