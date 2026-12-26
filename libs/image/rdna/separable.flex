import "common.flex";

// The same clamped line iterator serves min, max and binomial convolution.
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w {return 0;}
    let op=gpu_launch_word(2);let radius=gpu_launch_word(3);
    let step=4;let coord=x;let length=w;
    if gpu_launch_word(4) {step=w*4;coord=y;length=h;}
    let start=4*(y*w+x);let center=gpu_load_u32(input+start);
    let base=input+start-coord*step;let k=gpu_launch_word(5);
    let r=0;let g=0;let b=0;
    if op==0 {r=255;g=255;b=255;}
    let i=0;
    while i<=2*radius {
        let v=gpu_load_u32(base+imk_clamp(coord+i-radius,length)*step);
        let red=v&255;let green=(v>>8)&255;let blue=(v>>16)&255;
        if op==2 {
            let weight=gpu_load_u64(k+8*i);
            r=r+weight*red;g=g+weight*green;b=b+weight*blue;
        }else if op==1 {
            if red>r {r=red;}if green>g {g=green;}if blue>b {b=blue;}
        }else {
            if red<r {r=red;}if green<g {g=green;}if blue<b {b=blue;}
        }
        i=i+1;
    }
    if op==2 {
        let shift=2*radius;let half=1<<(shift-1);
        r=(r+half)>>shift;g=(g+half)>>shift;b=(b+half)>>shift;
    }
    gpu_store_u32(output+start,imk_pack(center,r,g,b));
    return 0;
}
fn main() {return 78;}
