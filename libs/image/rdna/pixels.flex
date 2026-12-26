import "common.flex";
import "../filters-histogram.flex";

fn imk_abs(v) {if v<0 {return -v;}return v;}
fn imk_unsharp(src,blur,amount) {
    let delta=(src-blur)*amount;
    let change=(imk_abs(delta)+128)>>8;
    if delta<0 {change=-change;}
    return imk_clamp(src+change,256);
}
fn imk_sobel(src,w,h,x,y) {
    let l=x-(x>0);let r=x+(x+1<w);
    let mid=src+4*y*w;
    let top=mid-(y>0)*4*w;let bot=mid+(y+1<h)*4*w;
    let a=imk_luma(gpu_load_u32(bot+4*r))-imk_luma(gpu_load_u32(top+4*l));
    let b=imk_luma(gpu_load_u32(top+4*r))-imk_luma(gpu_load_u32(bot+4*l));
    let dx=imk_luma(gpu_load_u32(mid+4*r))-imk_luma(gpu_load_u32(mid+4*l));
    let dy=imk_luma(gpu_load_u32(bot+4*x))-imk_luma(gpu_load_u32(top+4*x));
    return imk_clamp(imk_abs(a+b+2*dx)+imk_abs(a-b+2*dy),256);
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w {return 0;}
    let p=4*(y*w+x);let v=gpu_load_u32(input+p);
    let op=gpu_launch_word(2);let gray=imk_luma(v);
    let arg=gpu_launch_word(3);
    if op==1 {gray=(gray>=arg)*255;}
    else if op==2 {gray=imk_sobel(input,w,h,x,y);}
    else if op==3 {gray=(gray>=gpu_load_u64(arg))*255;}
    else if op==4 {return im_filter_set_luma(output+p,input+p,gray,gpu_load_u64(arg+8*gray));}
    else if op==5 {
        let blur=gpu_load_u32(arg+p);let amount=gpu_launch_word(4);
        if imk_abs(gray-imk_luma(blur))>=gpu_launch_word(5) {
            v=imk_pack(v,imk_unsharp(v&255,blur&255,amount),
                         imk_unsharp((v>>8)&255,(blur>>8)&255,amount),
                         imk_unsharp((v>>16)&255,(blur>>16)&255,amount));
        }
        gpu_store_u32(output+p,v);return 0;
    }else if op==6 {
        let mask=gpu_load_u32(arg+p);
        let a=((v>>24)*imk_luma(mask)*(mask>>24)+32512)/65025;
        if !a {v=0;}
        gpu_store_u32(output+p,(v&0xffffff)|(a<<24));return 0;
    }
    gpu_store_u32(output+p,(v&0xff000000)|gray*65793);
    return 0;
}
fn main() {return 78;}
