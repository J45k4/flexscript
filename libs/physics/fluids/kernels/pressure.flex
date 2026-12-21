import "common.flex";

// Each dispatch updates one independent colour of the 7-point stencil.
// AQL packet barriers publish this colour to the next half-sweep.
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let y=gas_ky();let z=gas_kz();
    let x=gas_kx()*2+((y+z+gpu_launch_word(1))&1);
    if x>=n || y>=n || z>=n {return 0;}
    let i=gas_offset(n,x,y,z);
    let rhs=load64(input+i);
    if !rhs {return 0;}
    let p=output+i;let dy=(n+4)*8;let dz=(n+4)*dy;
    let sum=load64(p-8)+load64(p+8)+load64(p-dy)+load64(p+dy)+load64(p-dz)+load64(p+dz);
    let v=(sum-((rhs<<36)>>36))*(rhs>>32);
    let target=(v+2097152-(v<0))>>22;
    let old=load64(p);
    store64(p,old+gas_round16((target-old)*gpu_launch_word(2)));
    return 0;
}
fn main() {return 78;}
