import "math.flex";
// Record one camera path's first intersection and its final colour.
// The sky is at the trace limit so it sorts behind every real hit.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;let dest=output+index*16;
    let c=load64(p+56);
    if gpu_launch_word(5) {
        let d=load64(dest+8);
        let r=(d&65535)+(c&65535);let g=((d>>16)&65535)+((c>>16)&65535);
        let b=(d>>32)+(c>>32);
        store64(dest+8,r|(g<<17)|(b<<34));
    }else {
        let o=load64(p+64);let depth=536870912;let id=0;
        if o && load64(p+104) {depth=load64(p+72)&4294967295;id=load64(o+16);}
        store64(dest,depth|(id<<32));store64(dest+8,c);
    }
    return 0;
}
fn main(){return 78;}
