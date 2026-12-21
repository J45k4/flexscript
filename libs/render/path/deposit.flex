import "math.flex";
// Store only the first non-delta receiver after a specular chain. Each
// sample has a unique slot. No unordered writes or device atomics.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;
    if !load64(p+48) {return 0;}
    let o=load64(p+64);
    if o {
        if pt_glass_event(p,pt_scatter_seed(index)) || (pt_metal(p)>=4000 && pt_rough(p)<320) {return 0;}
        if gpu_launch_word(4)>0 {
            let item=output+index*64;
            store64(item+8,o);pt_store(item+16,load64(p),load64(p+8),load64(p+16));
            let x=(load64(p+80)>>2)&65535;let y=(load64(p+88)>>2)&65535;let z=(load64(p+96)>>2)&65535;
            store64(item+40,x|(y<<16)|(z<<32));
            store64(item+48,load64(p+48));store64(item+56,load64(p+152)&255);
        }
    }
    store64(p+48,0);return 0;
}
fn main(){return 78;}
