// One lane per 2x2 square of 4:2:0 or per RGBA8 texel. Sample a coded
// picture directly, or tightly packed planes from the presentation queue.
// Launch words: visible width, pixels, YUV params, LUT, coded stride,
// coded luma count, crop origin (x | y<<16), flags (words, HDR10, linear HDR, NV12).
import "../../../lib/gpu.flex";
import "../hdr10_pixel.flex";

fn video_hdr_pair(src,dst,lut,j,i,u,v,linear) {
    let pair=gpu_load_u32(src+2*j);
    let a=vh_linear_pixel(lut,pair&65535,u,v);let b=vh_linear_pixel(lut,pair>>16,u,v);
    if linear {store64(dst+i*8,a);store64(dst+i*8+8,b);}
    else {store64(dst+i*4,vh_monitor_pixel(lut,a)|(vh_monitor_pixel(lut,b)<<32));}
    return 0;
}

fn video_texel(lut,r,g,b,a) {
    return load64(lut+8*r)|(load64(lut+8*g)<<16)|(load64(lut+8*b)<<32)|(a<<48);
}
fn video_clamp(v,max) {
    if v<0 {return 0;}
    if v>max {return max;}
    return v;
}
fn video_rgb(l,red,green,blue,shift,max,lut) {
    let r=video_clamp((l+red)>>shift,max);
    let g=video_clamp((l+green)>>shift,max);
    let b=video_clamp((l+blue)>>shift,max);
    if lut {return video_texel(lut,r,g,b,4096);}
    return 0xff000000|r|(g<<8)|(b<<16);
}
fn video_pair(src,dst,j,i,gain,red,green,blue,lut) {
    let wide=gpu_launch_word(2)>>56;let words=gpu_launch_word(7);
    let l=0;let r=0;
    if words&1 {
        let pair=gpu_load_u32(src+j*2);l=pair&65535;r=(pair>>16)&65535;
    }else {
        let pair=gpu_load_u16(src+j);l=pair&255;r=pair>>8;
    }
    let shift=8+wide;let max=255;
    if lut {shift=8;max=(256<<wide)-1;}
    let a=video_rgb(l*gain,red,green,blue,shift,max,lut);
    let b=video_rgb(r*gain,red,green,blue,shift,max,lut);
    if lut {store64(dst+i*8,a);store64(dst+i*8+8,b);}
    else {store64(dst+i*4,a|(b<<32));}
    return 0;
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let n=gpu_launch_word(1);
    let params=gpu_launch_word(2);let lut=gpu_launch_word(3);
    if !params {
        if index>=n {return 0;}
        let v=gpu_load_u32(input+index*4);
        if !lut {gpu_store_u32(output+index*4,v);return 0;}
        let a=load64(lut+2048+8*((v>>24)&255));
        store64(output+index*8,video_texel(lut,v&255,(v>>8)&255,(v>>16)&255,a));
        return 0;
    }
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w/2 {return 0;}
    let at=2*(y*w+x);
    let stride=gpu_launch_word(4);let plane=gpu_launch_word(5);
    let crop=gpu_launch_word(6);let words=gpu_launch_word(7);
    x=x+((crop&65535)>>1);y=y+(crop>>17);
    let src=2*(y*stride+x);let c=plane+y*(stride/2)+x;
    let wide=params>>56;let center=128<<wide;
    let u=0;let v=0;
    if words&8 {
        let pair=gpu_load_u16(input+plane+y*stride+2*x);u=pair&255;v=pair>>8;
    }else if words&1 {
        u=gpu_load_u16(input+c*2);v=gpu_load_u16(input+(c+plane/4)*2);
    }else {u=load8(input+c);v=load8(input+c+plane/4);}
    if words&2 {
        video_hdr_pair(input,output,lut,src,at,u,v,words&4);
        video_hdr_pair(input,output,lut,src+stride,at+w,u,v,words&4);return 0;
    }
    u=u-center;v=v-center;
    // Keep all ten bits for a linear texture. For RGBA8 perform the
    // same single rounding as the CPU at the final byte boundary.
    let rounding=center;if lut {rounding=128;}
    let gain=params&1023;
    let bias=rounding-gain*(((params>>50)&63)<<wide);
    let red=bias+((params>>10)&1023)*v;
    let green=bias-((params>>20)&1023)*u-((params>>30)&1023)*v;
    let blue=bias+((params>>40)&1023)*u;
    video_pair(input,output,src,at,gain,red,green,blue,lut);
    video_pair(input,output,src+stride,at+w,gain,red,green,blue,lut);
    return 0;
}
fn main() {return 78;}
