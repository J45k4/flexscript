import "intersect.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;
    if load64(p+48) {
        let end=536870912;
        if (gpu_launch_word(7)&128) && !gpu_launch_word(4) {
            let cam=gpu_launch_word(2);let lens=load64(cam+248);
            let forward=pt_max(1,pt_dot(cam+72,load64(p+24),load64(p+32),load64(p+40)));
            end=pt_min(end,pt_div16(load64(lens+152)-load64(lens+144),forward));
        }
        pt_trace(p,end,0);
    }
    return 0;
}
fn main(){return 78;}
