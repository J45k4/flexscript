import "display.flex";
fn rz_atmosphere(w,x,y,width,height) {
    let src=load64(w+560);
    if load64(w+552)==1 {return load64(src+(y*width+x)*8);}
    let stride=(width+1)>>1;
    let u=x>>1;let v=y>>1;
    let s=pt_clamp(u+(x&1)*2-1,0,stride-1);
    let t=pt_clamp(v+(y&1)*2-1,0,(height-1)>>1);
    let a=load64(src+(v*stride+u)*8);let b=load64(src+(v*stride+s)*8);
    let c=load64(src+(t*stride+u)*8);let d=load64(src+(t*stride+s)*8);
    let mask=0xffff0000ffff;
    let rb=((a&mask)*9+((b&mask)+(c&mask))*3+(d&mask)+0x800000008)>>4;
    let g=((a&0xffff0000)*9+((b&0xffff0000)+(c&0xffff0000))*3+(d&0xffff0000)+0x80000)>>4;
    return (rb&mask)|(g&0xffff0000);
}
fn kernel(index,input,output,count) {
    let width=gpu_launch_word(0);let height=gpu_launch_word(1);
    let x=gpu_block_x()*8+(gpu_thread_x()&7);let y=gpu_block_y()*8+(gpu_thread_x()>>3);
    if x>=width || y>=height {return 0;}
    let i=y*width+x;
    if load64(input+i*8) {return 0;}
    let w=gpu_launch_word(2);let c=load64(w+264);
    if load64(w+552) {c=pt_product(c,rz_atmosphere(w,x,y,width,height));}
    else if load64(w+272) || load64(w+336) {
        let uv=rz_film_pair(w,2*x+1-width,height-2*y-1);let u=rz_x(uv);let v=rz_y(uv);
        let a=pt_eye(w,u,v,0);let b=pt_eye(w,u,v,8);let d=pt_eye(w,u,v,16);
        let s=pt_norm(a,b,d);a=pt_unit(a,s);b=pt_unit(b,s);d=pt_unit(d,s);
        c=rz_environment(w,a,b,d);
    }
    return rz_output(output,i,c);
}
fn main(){return 78;}
