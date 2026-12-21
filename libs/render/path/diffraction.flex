import "pyramid.flex";
// A separable diffraction filter for cylindrical optics. Only the hot
// part of an exposed highlight can generate a line. Sampling the image
// after transport accounts for partial occlusion and reflections.
fn pt_hot(c) {
    let v=pt_max(c&65535,pt_max((c>>16)&65535,c>>32));
    if v<16384 {return 0;}
    return film_scale(c,4096-pt_ratio(67108864,v));
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let stride=gpu_launch_word(2);let x=index%w;let y=index/w;
    let c=0;
    if !stride {
        let a=pt_hot(pt_texel(input,w,h,x,y-1));
        let b=pt_hot(pt_texel(input,w,h,x,y));
        let d=pt_hot(pt_texel(input,w,h,x,y+1));
        c=pt_mix(b,pt_mix(a,d,2048),2048);
    }else {
        let i= -3;let r=0;let g=0;let b=0;
        while i<=3 {
            let at=x+i*stride;
            if at>=0 && at<w {
                let t=load64(input+(y*w+at)*8);
                let k=4-film_abs(i);
                r=r+k*(t&65535);g=g+k*((t>>16)&65535);b=b+k*(t>>32);
            }
            i=i+1;
        }
        c=film_pack(r>>4,g>>4,b>>4);
    }
    store64(output+index*8,c);return 0;
}
fn main(){return 78;}
