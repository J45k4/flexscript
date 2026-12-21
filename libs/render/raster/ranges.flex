import "../../../lib/gpu.flex";
// Reserve contiguous ranges for all nonempty bins. No fixed occupancy cap.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let bin=input+16+index*16;let n=load64(bin);
    if n {
        store64(bin+8,gpu_device_add64(input+8,n));
        store64(bin,0);
    }
    return 0;
}
fn main(){return 78;}
