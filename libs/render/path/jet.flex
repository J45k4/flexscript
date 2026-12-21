import "atmosphere.flex";
// Closest points on the view ray and a capped tapered segment. The core
// and diffusion lobes are evaluated in world space, including reflections.
fn pt_jet(p,e,limit) {
    let x=load64(e)-load64(p);let y=load64(e+8)-load64(p+8);let z=load64(e+16)-load64(p+16);
    let len=load64(e+48);let r=load64(e+56);
    // Reject distant beams using a sphere enclosing the entire filament.
    let a=pt_dot(p+24,x,y,z);
    let bound=len+5*r;
    if a< -bound || a>limit+bound {return 0;}
    let u0=x-pt_mul(load64(p+24),a);
    let v0=y-pt_mul(load64(p+32),a);
    let w0=z-pt_mul(load64(p+40),a);
    if u0*u0+v0*v0+w0*w0>bound*bound {return 0;}
    let dot=pt_dot(p+24,load64(e+24),load64(e+32),load64(e+40));
    let b=pt_dot(e+24,x,y,z);
    let s=pt_div16(pt_mul(a,dot)-b,pt_max(32,65536-pt_mul(dot,dot)));
    let t=a+pt_mul(dot,s);
    if s< -r || s>=len || t>limit+r || t<0 {return 0;}
    x=x+pt_mul(load64(e+24),s)-pt_mul(load64(p+24),t);
    y=y+pt_mul(load64(e+32),s)-pt_mul(load64(p+32),t);
    z=z+pt_mul(load64(e+40),s)-pt_mul(load64(p+40),t);
    let square=x*x+y*y+z*z;
    if square>r*r*16 {return 0;}
    let u=pt_clamp(pt_div16(s,len)>>4,0,4096);
    let v=pt_div16(pt_sqrt(square),r)>>4;
    let taper=4096-u;let pulse=3000+(pt_noise(s*2,1200)>>1);
    let f=(v*v)>>12;
    let core=pt_exp(f*5)*7+pt_exp(f*23)*7;
    let halo=pt_exp(f)*2;
    let weight=((core*pulse>>12)+halo)*taper*taper>>24;
    if s<0 {weight=weight*pt_max(0,4096+(pt_div16(s,r)>>4))>>12;}
    return film_scale(load64(e+64),weight);
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;if !load64(p+48) {return 0;}
    let w=gpu_launch_word(2);let j=0;let sum=0;let limit=536870912;
    if load64(p+64) {limit=load64(p+72)&4294967295;}
    while j<load64(w+488) {
        sum=film_sum(sum,pt_jet(p,load64(w+496)+72*j,limit));j=j+1;
    }
    store64(p+56,film_sum(load64(p+56),pt_product(pt_spectrum(p,sum),load64(p+48))));return 0;
}
fn main(){return 78;}
