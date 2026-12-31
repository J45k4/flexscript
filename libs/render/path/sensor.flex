import "math.flex";
// The retained camera's display transform. The first pass gathers bright
// radiance horizontally. The second filters vertically, adds optical bloom
// and applies the same exposure, display curve and lens falloff across the
// entire sensor. Launch words: curve, exposure, world, crop width, height,
// horizontal glow (zero for the first pass).
fn pt_glow(src,x,y,w,h,vertical) {
    let r=0;let g=0;let b=0;let k= -8;
    while k<=8 {
        let u=x;let v=y;
        if vertical {v=pt_clamp(y+k,0,h-1);}else {u=pt_clamp(x+k,0,w-1);}
        let c=load64(src+8*(u+v*w));let weight=9-film_abs(k);
        if !vertical {
            c=film_scale(c,gpu_launch_word(1));
            let peak=pt_max(c&65535,pt_max((c>>16)&65535,c>>32));
            let excess=pt_clamp(peak-2949,0,32768);
            c=film_scale(c,pt_ratio(excess*4096,peak));
        }
        r=r+weight*(c&65535);g=g+weight*((c>>16)&65535);b=b+weight*(c>>32);
        k=k+1;
    }
    return film_pack((r+40)/81,(g+40)/81,(b+40)/81);
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let w=gpu_launch_word(3);let h=gpu_launch_word(4);let glow=gpu_launch_word(5);
    let x=index%w;let y=index/w;
    if !glow {
        store64(output+index*8,pt_glow(input,x,y,w,h,0));return 0;
    }
    let lut=gpu_launch_word(0);let exposure=gpu_launch_word(1);
    let c=film_scale(load64(input+index*8),exposure);
    c=film_sum(c,film_scale(pt_glow(glow,x,y,w,h,1),942));
    let crop=load64(gpu_launch_word(2)+248)+112;
    let u=pt_div16((x+load64(crop+16))*2+1,load64(crop)*2)-32768;
    let v=pt_div16((y+load64(crop+24))*2+1,load64(crop+8)*2)-32768;
    let f=65536-pt_mul(34079,pt_mul(u,u)+pt_mul(v,v));
    let r=(load8(lut+(c&65535))*f+32768)>>16;
    let g=(load8(lut+((c>>16)&65535))*f+32768)>>16;
    let b=(load8(lut+(c>>32))*f+32768)>>16;
    gpu_store_u32(output+index*4,r|(g<<8)|(b<<16)|0xff000000);return 0;
}
fn main(){return 78;}
