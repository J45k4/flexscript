import "common.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let rect=load64(input+index*96+80);
    if rect {rz_references(rect,index,output);}
    return 0;
}
fn main(){return 78;}
