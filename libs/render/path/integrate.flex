import "math.flex";
// Two signed 32-bit accumulators in the first word. The maximum spectral
// response is 5.78 so even a saturated 4096-sample sum fits. Do not clamp
// negative matching-function lobes until the pixel is resolved.
fn pt_i32(x) {return ((x&4294967295)^2147483648)-2147483648;}
// Mean channel energy, with green counted twice. Store one quarter of
// the second moment in 48 bits. Even 4096 samples at the peak spectral
// response fit. The high lane holds the standard error at resolve time.
fn pt_second_moment(index,count,primary,sample,r,g,b) {
    let plane=13;if primary {plane=12;}
    let slot=gpu_launch_word(6)+(plane*count+index)*8;
    let sum=(r*r+2*g*g+b*b+8)>>4;
    if sample {sum=sum+(load64(slot)&0xffffffffffff);}
    store64(slot,sum);return slot;
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=output+index*16;let ray=input+index*160;let c=load64(ray+56);
    let primary=gpu_launch_word(7)&8;
    if primary {store64(ray+56,0);}
    let sample=gpu_launch_word(3);
    let r=c&65535;let g=(c>>16)&65535;let b=c>>32;
    let band=pt_band(ray);
    if band {
        // Only the final CIE projection needs the inverse sampling weight.
        // Scattering, dispersion and photon lookup use the physical band.
        band=band+((gpu_launch_word(7)>>5)&3)*640;
        let v=r;
        r=(v*load64(band+8)+32768)>>16;
        g=(v*load64(band+16)+32768)>>16;
        b=(v*load64(band+24)+32768)>>16;
    }
    let moment=0;
    if gpu_launch_word(7)&16 {moment=pt_second_moment(index,count,primary,sample,r,g,b);}
    if sample {
        let old=load64(p);
        r=r+pt_i32(old);g=g+pt_i32(old>>32);b=b+load64(p+8);
    }
    store64(p,(r&4294967295)|(g<<32));store64(p+8,b);
    if gpu_launch_word(7)&4 {
        let a=sample+1;
        r=(r+a/2)/a;g=(g+a/2)/a;b=(b+a/2)/a;
        if moment && sample {
            let sum=load64(moment);
            let mean=(r*r+2*g*g+b*b+2)>>2;
            let error=pt_min(65535,pt_sqrt(pt_max(0,4*sum/a-mean)/sample));
            store64(moment,sum|(error<<48));
        }
        let color=film_pack(r,g,b);
        let direct=gpu_launch_word(6)+count*48+index*8;
        if primary {store64(direct,color);}
        else {
            store64(direct+count*8,color);
            store64(gpu_launch_word(5)+index*8,film_sum(color,load64(direct)));
        }
    }
    return 0;
}
fn main(){return 78;}
