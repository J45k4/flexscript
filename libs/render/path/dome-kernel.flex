// Latitude/longitude map of the same analytic planet as the camera sees.
// Input is the standard world header, longitude pairs and latitude pairs.
import "atmosphere.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let width=gpu_launch_word(0);let r=0;let g=0;let b=0;
    let u=input+512+32*(index%width);let v=input+512+32*(width+index/width);
    let sample=0;
    while sample<4 {
        let az=u+(sample&1)*16;let el=v+(sample>>1)*16;
        let x=pt_mul(load64(az),load64(el));let y=load64(el+8);let z=pt_mul(load64(az+8),load64(el));
        let scale=pt_norm(x,y,z);
        let c=pt_planet(input,pt_unit(x,scale),pt_unit(y,scale),pt_unit(z,scale));
        c=pt_product(c,load64(input+264));
        r=r+(c&65535);g=g+((c>>16)&65535);b=b+(c>>32);
        sample=sample+1;
    }
    // Four Q12 samples averaged into one scene-linear Q16 triplet.
    return pt_store(output+24*index,r*4,g*4,b*4);
}
fn main(){return 78;}
