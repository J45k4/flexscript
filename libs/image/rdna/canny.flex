import "common.flex";

// Each stage has a separate dispatch. Preserve the full horizontal 5-tap
// sum and round only after the vertical pass, as in the CPU detector.
fn imk_blur5(p,w,h,x,y,vertical) {
    let v=0;let j=-2;
    while j<=2 {
        let q=0;
        if vertical {q=gpu_load_u32(p+4*(imk_clamp(y+j,h)*w+x));}
        else {q=imk_luma(gpu_load_u32(p+4*(y*w+imk_clamp(x+j,w))));}
        let k=1;if j==0 {k=6;}else if j==-1 || j==1 {k=4;}
        v=v+k*q;j=j+1;
    }
    if vertical {return (v+128)>>8;}
    return v;
}
fn imk_gradient(p,w,h,x,y) {
    let r=x+(x+1<w);let l=x-(x>0);let row=p+4*w*y;
    let top=row-(y>0)*4*w;let bot=row+(y+1<h)*4*w;
    let a=gpu_load_u32(bot+4*r)-gpu_load_u32(top+4*l);
    let b=gpu_load_u32(top+4*r)-gpu_load_u32(bot+4*l);
    let gx=a+b+2*(gpu_load_u32(row+4*r)-gpu_load_u32(row+4*l));
    let gy=a-b+2*(gpu_load_u32(bot+4*x)-gpu_load_u32(top+4*x));
    let xx=gx*gx;let yy=gy*gy;let xy=2*gx*gy;let dir=0;
    if xy<0 {xy=-xy;}
    if yy>xx+xy {dir=2;}
    else if xx<=yy+xy {dir=1+2*((gx<0)!=(gy<0));}
    return ((xx+yy)<<2)|dir;
}
// A zero word is background. A root stores bit 31, whether its component
// has a strong response in bit 30 and its cardinality in the low bits.
// A non-root stores the flat index of its parent plus one.
fn imk_thin(p,w,h,x,y,low,high) {
    let k=y*w+x;let word=gpu_load_u32(p+4*k);
    let m=word>>2;if !m || m<low {return 0;}
    let dir=word&3;let dy=dir!=0;let dx=1;
    if dir==2 {dx=0;}else if dir==3 {dx=-1;}
    let offset=dy*w+dx;
    if y>=dy && x>=dx && x-dx<w {
        if m<=(gpu_load_u32(p+4*(k-offset))>>2) {return 0;}
    }
    if y+dy<h && x+dx>=0 && x+dx<w {
        if m<(gpu_load_u32(p+4*(k+offset))>>2) {return 0;}
    }
    return 0x80000001|((m>=high)<<30);
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w {return 0;}
    let stage=gpu_launch_word(2);let pos=4*(y*w+x);let result=0;
    if stage<=1 {result=imk_blur5(input,w,h,x,y,stage);}
    else if stage==2 {result=imk_gradient(input,w,h,x,y);}
    else if stage==3 {result=imk_thin(input,w,h,x,y,gpu_launch_word(3),gpu_launch_word(4));}
    else {
        let labels=gpu_launch_word(5);
        let v=gpu_load_u32(labels+pos);
        while v && !(v&0x80000000) {v=gpu_load_u32(labels+4*(v-1));}
        result=(gpu_load_u32(input+pos)&0xff000000)|(((v>>30)&1)*0xffffff);
    }
    gpu_store_u32(output+pos,result);return 0;
}
fn main() {return 78;}
