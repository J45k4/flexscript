import "display.flex";
import "../path/atmosphere.flex";
// Cache untinted linear radiance. Above one megapixel, evaluate one sample
// per 2x2 footprint and reconstruct at full resolution in the sky pass.
fn kernel(index,input,output,count) {
    let width=gpu_launch_word(0);let height=gpu_launch_word(1);
    let x=gpu_block_x()*8+(gpu_thread_x()&7);let y=gpu_block_y()*8+(gpu_thread_x()>>3);
    let step=input;let stride=width;
    if step==2 {stride=(width+1)>>1;}
    if x*step>=width || y*step>=height {return 0;}
    let w=gpu_launch_word(2);
    let uv=rz_film_pair(w,(2*x+1)*step-width,height-(2*y+1)*step);let u=rz_x(uv);let v=rz_y(uv);
    let a=pt_eye(w,u,v,0);let b=pt_eye(w,u,v,8);let d=pt_eye(w,u,v,16);
    let s=pt_norm(a,b,d);
    let c=pt_planet(w,pt_unit(a,s),pt_unit(b,s),pt_unit(d,s));
    store64(output+(y*stride+x)*8,c);return 0;
}
fn main(){return 78;}
