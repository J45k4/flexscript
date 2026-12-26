// H.264 section 8.4. One group owns a macroblock, one lane per Y, U or V
// sample. All reads are from earlier decoded pictures, so no workgroup
// depends on another. The CPU resolves intra prediction after this pass.
import "../../../lib/gpu.flex";

fn avm_clip(x,limit) {if x<0 {return 0;}if x>limit {return limit;}return x;}
fn avm_tap(p,s,i,last) {
    let a=load8(p+s*avm_clip(i-2,last))+load8(p+s*avm_clip(i+3,last));
    let b=load8(p+s*avm_clip(i-1,last))+load8(p+s*avm_clip(i+2,last));
    let c=load8(p+s*avm_clip(i,last))+load8(p+s*avm_clip(i+1,last));
    return a-5*b+20*c;
}
fn avm_half(p,s,i,last) {return avm_clip((avm_tap(p,s,i,last)+16)>>5,255);}
fn avm_luma(p,w,h,x,y,fx,fy) {
    let sx=avm_clip(x+(fx>>1),w-1);let sy=avm_clip(y+(fy>>1),h-1);
    if !fx && !fy {return load8(p+sy*w+sx);}
    if !fy {
        let v=avm_half(p+sy*w,1,x,w-1);
        if fx==2 {return v;}return (v+load8(p+sy*w+sx)+1)>>1;
    }
    if !fx {
        let v=avm_half(p+sx,w,y,h-1);
        if fy==2 {return v;}return (v+load8(p+sy*w+sx)+1)>>1;
    }
    if fx!=2 && fy!=2 {
        return (avm_half(p+sy*w,1,x,w-1)+avm_half(p+sx,w,y,h-1)+1)>>1;
    }
    // The second six-tap pass uses unrounded horizontal sums. Save
    // the adjacent horizontal half sample when the vertical phase is odd.
    let j= -2;let sum=0;let row=0;
    while j<=3 {
        let value=avm_tap(p+avm_clip(y+j,h-1)*w,1,x,w-1);
        if j==(fy>>1) {row=value;}
        let k=1;
        if j== -1 || j==2 {k= -5;}
        if j==0 || j==1 {k=20;}
        sum=sum+k*value;j=j+1;
    }
    let v=avm_clip((sum+512)>>10,255);
    if fx!=2 {return (v+avm_half(p+sx,w,y,h-1)+1)>>1;}
    if fy!=2 {return (v+avm_clip((row+16)>>5,255)+1)>>1;}
    return v;
}
fn avm_chroma(p,w,h,x,y,fx,fy) {
    let x0=avm_clip(x,w-1);let x1=avm_clip(x+1,w-1);
    let a=p+w*avm_clip(y,h-1);let b=p+w*avm_clip(y+1,h-1);
    let u=(8-fx)*load8(a+x0)+fx*load8(a+x1);
    let v=(8-fx)*load8(b+x0)+fx*load8(b+x1);
    return ((8-fy)*u+fy*v+32)>>6;
}
fn avm_sample(p,w,h,c,x,y,mv) {
    let dx=(mv<<32)>>48;let dy=(mv<<16)>>48;
    if !c {return avm_luma(p,w,h,x+(dx>>2),y+(dy>>2),dx&3,dy&3);}
    return avm_chroma(p,w,h,x+(dx>>3),y+(dy>>3),dx&7,dy&7);
}
// Each reference record contains its device address and three pairs
// of signed weights and offsets. An implicit B weight is biased by 64.
fn avm_blend(table,i,j,c,a,b) {
    let mode=gpu_launch_word(6);
    if mode==1 {
        let shift=(gpu_launch_word(7)>>(8*(c!=0)))&255;
        let sum=0;let offset=0;
        if i {
            let p=table+(i-1)*64+c*16;
            sum=a*load64(p+8);offset=load64(p+16);
        }
        if j {
            let q=table+2048+(j-1)*64+c*16;
            sum=sum+b*load64(q+8);offset=offset+load64(q+16);
        }
        if i && j {shift=shift+1;offset=(offset+1)>>1;}
        return avm_clip(((sum+((1<<shift)>>1))>>shift)+offset,255);
    }
    if !i {return b;}if !j {return a;}
    if !mode {return (a+b+1)>>1;}
    let weight=load8(table+4096+32*(i-1)+j-1)-64;
    return avm_clip(((64-weight)*a+weight*b+32)>>6,255);
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let col=gpu_block_x();let row=gpu_block_y()+gpu_launch_word(5);
    let mb=row*(w>>4)+col-gpu_launch_word(2);let n=gpu_launch_word(3);
    if mb<0 || mb>=n || load8(input+5120+384*n+32*mb+2) {return 0;}
    let plane=w*h;let k=gpu_thread_x();
    let x=k&15;let y=k>>4;let c=0;let off=0;
    let cell=(y>>2)*4+(x>>2);
    if k>=256 {
        c=1+(k>=320);off=plane+(c-1)*(plane>>2);
        w=w>>1;h=h>>1;x=k&7;y=(k>>3)&7;cell=(y>>1)*4+(x>>1);
    }
    let id=mb*16+cell;let p=input+5120+24*id;
    let m0=load64(p);let m1=load64(p+12);
    let i=m0&63;let j=m1&63;let refs=gpu_launch_word(4);
    if !(i|j) || i>(refs&255) || j>(refs>>8) {
        if !c && !((x|y)&3) {store8(output+plane+plane/2+id,1);}
        return 0;
    }
    let side=16>>(c!=0);x=x+col*side;y=y+row*side;
    let a=0;let b=0;
    if i {a=avm_sample(load64(input+64*(i-1))+off,w,h,c,x,y,m0);}
    if j {b=avm_sample(load64(input+2048+64*(j-1))+off,w,h,c,x,y,m1);}
    store8(output+off+y*w+x,avm_blend(input,i,j,c,a,b));return 0;
}
fn main() {return 78;}
