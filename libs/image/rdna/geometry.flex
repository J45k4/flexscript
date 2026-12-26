import "common.flex";

// Output coordinates to stored pixel coordinates for EXIF transforms 1..8.
fn imk_source(x,y,w,h,o) {
    let u=x;let v=y;
    if o>=5 {u=y;v=x;}
    if o==2 || o==3 || o==7 || o==8 {u=w-1-u;}
    if o==3 || o==4 || o==6 || o==7 {v=h-1-v;}
    return v*w+u;
}
fn imk_filter(pos,step,plan,vertical,alpha) {
    pos=pos+step*gpu_load_u64(plan);
    let n=gpu_load_u64(plan+8);let weights=gpu_load_u64(plan+16);
    let r=32768;let g=32768;let b=32768;let a=32768;
    let j=0;
    while j<n {
        let v=gpu_load_u32(pos);let weight=gpu_load_u64(weights+8*j);
        let red=v&255;let green=(v>>8)&255;let blue=(v>>16)&255;let coverage=v>>24;
        if !vertical && alpha && coverage!=255 {
            red=(red*coverage+127)/255;green=(green*coverage+127)/255;blue=(blue*coverage+127)/255;
        }
        r=r+weight*red;g=g+weight*green;b=b+weight*blue;a=a+weight*coverage;
        pos=pos+step;j=j+1;
    }
    r=r>>16;g=g>>16;b=b>>16;a=a>>16;
    if vertical && alpha {
        if !a {return 0;}
        if a<255 {
            r=imk_clamp((r*255+a/2)/a,256);g=imk_clamp((g*255+a/2)/a,256);
            b=imk_clamp((b*255+a/2)/a,256);
        }
    }
    return r|(g<<8)|(b<<16)|(a<<24);
}
fn kernel(index,input,output,count) {
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    let sw=gpu_launch_word(0);let stage=gpu_launch_word(2);let width=gpu_launch_word(3);
    if x>=width {return 0;}
    let v=0;let dst=y*width+x;
    if stage<=8 {
        v=gpu_load_u32(input+4*imk_source(x,y,sw,gpu_launch_word(1),stage));
    }else {
        let start=gpu_launch_word(4);let plan=gpu_launch_word(5);
        let base=input+4*y*sw;let step=4;let coord=x+start;
        if stage==10 {
            base=input+4*x;step=4*width;coord=y;
            dst=y*gpu_launch_word(7)+start+x;
        }
        v=imk_filter(base,step,plan+24*coord,stage==10,gpu_launch_word(6));
    }
    gpu_store_u32(output+4*dst,v);return 0;
}
fn main() {return 78;}
