import "intersect.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let q=input+index*64;let c=load64(q+56);
    if c && !pt_trace(q,load64(q+48),1) {
        let p=output+index*160+56;
        store64(p,film_sum(load64(p),load64(q+56)));
    }
    return 0;
}
fn main(){return 78;}
