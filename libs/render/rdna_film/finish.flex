import "common.flex";
fn glow(p,w,h,x,y) {
    let total=0;let j= -2;
    while j<=2 {
        let b=y+8*j;
        if b>=0 && b<h {
            let i= -2;
            while i<=2 {
                let a=x+8*i;
                if a>=0 && a<w {
                    let dist=(a&7)-4-8*i;let dy=(b&7)-4-8*j;
                    let k=1024-dist*dist-2*dy*dy;
                    if k>0 {total=total+k*load64(p+((b>>3)*((w+7)>>3)+(a>>3))*8);}
                }
                i=i+1;
            }
        }
        j=j+1;
    }
    return total>>16;
}
fn print_channel(curve,c,luma,gain,noise) {
    let k=film_sat(((c*3+luma)*gain)>>14);
    let code=load8(curve+k)+noise;
    if code<0 {return 0;}if code>255 {return 255;}return code;
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=index%w;let y=index/w;
    let c=load64(input+index*8);
    let halo=glow(gpu_launch_word(3),w,h,x,y);
    let r=(c&65535)+halo;let g=((c>>16)&65535)+halo*3/4;let b=(c>>32)+halo/2;
    let luma=(r*3+g*6+b)/10;
    let nx=(2*x-w)*1024/w;let ny=(2*y-h)*1024/h;
    let gain=gpu_launch_word(5)*(4096-((nx*nx+ny*ny)>>10))>>12;
    let curve=gpu_launch_word(4);
    let noise=((film_hash(index+gpu_launch_word(2)*217)*5)>>12)-2;
    let red=print_channel(curve,r,luma,gain,noise);
    let green=print_channel(curve,g,luma,gain,noise);
    let blue=print_channel(curve,b,luma,gain,noise);
    gpu_store_u32(output+index*4,red|(green<<8)|(blue<<16)|0xff000000);
    return 0;
}
fn main(){return 78;}
