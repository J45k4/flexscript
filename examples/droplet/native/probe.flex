import "../../../libs/render/rdna_mesh/hardware.flex";
// Orthographic inspection camera in the mesh's local frame.
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let p=gpu_launch_word(3);
    let x=((index%w)*2+1-w)*load64(p)/(2*h);
    let y=(h-(index/w)*2-1)*load64(p)/(2*h);
    let a=(x*load64(p+8)-y*load64(p+16))/65536-load64(p+40);
    let b=(x*load64(p+16)+y*load64(p+8))/65536;
    let co=load64(p+24);let si=load64(p+32);
    let hit=0;
    if a> -109000 && a<109000 && b> -56000 && b<56000 {
        hit=mesh_hw_hit(input,gpu_launch_word(4),a*co/65536-4*si,b,a*si/65536+4*co,si,0,-co);
    }
    store64(output+index*8,hit);
    return 0;
}
fn main(){return 78;}
