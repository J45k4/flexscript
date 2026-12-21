import "intersect.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;
    if load64(p+48) {pt_trace(p,536870912,0);}
    return 0;
}
fn main(){return 78;}
