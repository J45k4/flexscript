import "math.flex";
import "atmosphere.flex";
fn pt_angle(y,x) {
    let a=film_abs(x);let b=film_abs(y);
    let u=pt_min(a,b);let v=pt_max(a,b);
    let t=pt_div16(u,v)>>4;
    let r=t*(8192+((2848*(4096-t))>>12))>>12;
    if b>a {r=16384-r;}if x<0 {r=32768-r;}if y<0 {r= -r;}return r;
}
fn pt_latlong(w,x,y,z) {
    let a=(pt_angle(z,x)+32768)&65535;
    let b=pt_clamp(32768-pt_angle(y,pt_len(x,0,z))*2,0,65535);
    let width=load64(w+344);let height=load64(w+352);
    let u=(a*width-32768+width*65536)%(width*65536);
    let v=pt_clamp(b*height-32768,0,(height-1)*65536);
    let x0=u>>16;let x1=(x0+1)%width;let row=v>>16;
    let top=load64(w+336)+8*row*width;
    let bottom=load64(w+336)+8*pt_min(height-1,row+1)*width;
    let t=(u&65535)>>4;
    return pt_mix(pt_mix(load64(top+8*x0),load64(top+8*x1),t),
                  pt_mix(load64(bottom+8*x0),load64(bottom+8*x1),t),(v&65535)>>4);
}
fn pt_background(w,x,y,z) {
    let mode=load64(w+272);
    if load64(w+336) {return pt_product(pt_latlong(w,x,y,z),load64(w+264));}
    let base=load64(w+264);
    if mode==2 {return pt_product(pt_planet(w,x,y,z),base);}
    if mode==1 {
        let u=pt_clamp((y+12000)>>4,0,4096);
        let c=pt_mix(0x0d200df01000,0x0e8007300370,u);
        if y< -12000 {c=pt_mix(c,0x00b000d00100,pt_clamp((-12000-y)>>3,0,4096));}
        return pt_product(base,c);
    }
    return base;
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;
    if !load64(p+48) || load64(p+64) {return 0;}
    let env=pt_background(gpu_launch_word(2),load64(p+24),load64(p+32),load64(p+40));
    store64(p+56,film_sum(load64(p+56),pt_product(load64(p+48),pt_spectrum(p,env))));store64(p+48,0);return 0;
}
fn main(){return 78;}
