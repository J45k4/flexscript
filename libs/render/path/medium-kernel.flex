// Sample the exact native transfer function at grid centres. A second
// sample per axis interleaves half steps without shifting the original
// lattice. This bake does not write to the simulation or to a camera path.
import "density.flex";
fn pt_medium_source(value,sigma,opacity,dt) {
    // Match native radiance over one ray-march step. Integrating a
    // homogeneous medium gives L = source * (1 - exp(-sigma*d)) / sigma.
    if !opacity || !sigma {return (value*1048576+dt/2)/dt;}
    return (value*sigma+opacity/2)/opacity;
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let side=gpu_launch_word(0);let step=gpu_launch_word(1);
    let x=2048+(index%side)*step;
    let y=2048+((index/side)%side)*step;
    let z=2048+(index/(side*side))*step;
    let n=load64(input+320);let length=load64(input+312);
    let f=pt_gas(input,x,y,z);let sigma=0;let r=0;let g=0;let b=0;
    if f {
        f=pt_detail(input,f,x,y,z,n);
        // pt_exp uses base 2. Convert the domain coefficient into natural
        // extinction per metre. 45426 is ln(2) in Q16.
        let tau=((f&65535)*load64(input+472))>>12;
        sigma=(tau*45426*16+length/2)/length;
        let opacity=pt_gas_opacity(f,load64(input+472),n,3072);
        let c=pt_transfer(f,opacity,pt_ratio(load64(input+480)*48,n));
        let dt=pt_max(1,pt_ratio(length*3,n*4));
        r=pt_medium_source(c&65535,sigma,opacity,dt);
        g=pt_medium_source((c>>16)&65535,sigma,opacity,dt);
        b=pt_medium_source(c>>32,sigma,opacity,dt);
    }
    let p=output+8*index;let stride=8*count;
    store64(p,sigma);store64(p+stride,r);store64(p+stride*2,g);store64(p+stride*3,b);return 0;
}
fn main(){return 78;}
