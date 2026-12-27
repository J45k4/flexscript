import "../../../lib/gpu.flex";
import "../compute-math.flex";

fn kernel(index,input,output,count) {
    if index>=gpu_launch_word(0) {return 0;}
    let table=gpu_launch_word(7);
    let dst=output+index*24;let p=input+index*24;
    let x=gpu_launch_word(1);let y=gpu_launch_word(2);let z=gpu_launch_word(3);
    let span=gpu_launch_word(4);let angle=gpu_launch_word(5);let radius=gpu_launch_word(6);
    if table {
        let axial=load64(p+16)-z;
        if radius {axial=load64(p)-x;}
        let a=(axial*angle/span)%360000;
        if a<0 {a=a+360000;}
        let neg_s=a>180000;
        if neg_s {a=360000-a;}
        let neg_c=a>90000;
        if neg_c {a=180000-a;}
        let s=load64(table+a*8);let c=load64(table+(90000-a)*8);
        if neg_s {s= -s;}if neg_c {c= -c;}
        rm_rotate_to(dst,p,x,y,z,radius,s,c);
    }else {rm_map_to(dst,p,x,y,z,span,angle,radius);}
    return 0;
}
