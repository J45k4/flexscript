import "pyramid.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let mode=gpu_launch_word(2);
    let stride=gpu_launch_word(3);let x=index%stride;let y=index/stride;
    let c=0;
    if mode==2 {
        c=pt_mix(load64(output+index*8),pt_up(input,w,h,x,y),2780);
    }else {
        let j=0;
        while j<4 {
            let k=pt_texel(input,w,h,x*2+(j&1),y*2+(j>>1));
            if mode==0 {k=pt_extract(k);}
            c=c+((k&0xfffcfffcfffc)>>2);j=j+1;
        }
    }
    store64(output+index*8,c);return 0;
}
fn main(){return 78;}
