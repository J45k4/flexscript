import "common.flex";

// Hysteresis is 8-connected component membership. Each lane exclusively
// owns one 2s by 2s tile. Merge four disjoint s by s trees across their
// inner seams, including diagonal contacts. Doubling s between dispatches
// gives a bounded number of passes even on a long winding one-pixel ridge.
fn imk_root(p,k) {
    let v=gpu_load_u32(p+4*k);
    while v && !(v&0x80000000) {k=v-1;v=gpu_load_u32(p+4*k);}
    if !v {return -1;}
    return k;
}
fn imk_join(p,a,b) {
    if a==b {return a;}
    let u=gpu_load_u32(p+4*a);let v=gpu_load_u32(p+4*b);
    // Attach the smaller tree. The longest possible path is 24 links.
    let top=a;let child=b;
    if (u&0x3fffffff)<(v&0x3fffffff) {top=b;child=a;}
    let value=((u|v)&0xc0000000)+((u&0x3fffffff)+(v&0x3fffffff));
    gpu_store_u32(p+4*child,top+1);
    gpu_store_u32(p+4*top,value);
    return top;
}
fn imk_seam(p,start,step,across,n) {
    let i=0;
    while i<n {
        let k=start+i*step;
        let a=imk_root(p,k);
        if a>=0 {
            let j=i-(i>0);let end=i+(i+1<n);
            while j<=end {
                let b=imk_root(p,start+across+j*step);
                if b>=0 {a=imk_join(p,a,b);}
                j=j+1;
            }
        }
        i=i+1;
    }
    return 0;
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let s=gpu_launch_word(2);
    let x=(gpu_block_x()*64+gpu_thread_x())*s*2;let y=gpu_block_y()*s*2;
    if x>=w {return 0;}
    let width=w-x;let height=h-y;
    if width>2*s {width=2*s;}if height>2*s {height=2*s;}
    if width>s {imk_seam(input,y*w+x+s-1,w,1,height);}
    if height>s {imk_seam(input,(y+s-1)*w+x,1,w,width);}
    return 0;
}
fn main() {return 78;}
