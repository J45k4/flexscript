import "../../../lib/gpu.flex";
import "lattice.flex";
// Jacobi gather. The second pass reads the first pass from a separate buffer.
fn kernel(index,input,output,count) {
    let cell=index>>12;let uv=index&4095;
    let hits=gpu_launch_word(0)+4194304+uv*8;
    let table=gpu_launch_word(1);
    let sum=0;let i=0;
    while i<64 {
        let hit=load64(hits+i*32768);
        let other=rt_target(cell,hit);
        if other>=0 {
            let at=other*4096+load64(table+((hit>>16)&32767)*8);
            let light=load64(input+at*8);
            let radiance=((light>>24)&65535)+(light>>40);
            sum=sum+((radiance*123)>>8);
            if (hit&0x80000000) && rt_target(other,hit>>32)<0 {sum=sum+1992;}
        }
        i=i+1;
    }
    store64(output+index*8,(load64(input+index*8)&0xffffffffff)|(((sum+32)>>6)<<40));
    return 0;
}
fn main(){return 78;}
