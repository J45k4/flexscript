import "../../../lib/gpu.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    if !index {store64(output,0);store64(output+8,0);}
    store64(output+16+index*16,0);store64(output+24+index*16,0);
    return 0;
}
fn main(){return 78;}
