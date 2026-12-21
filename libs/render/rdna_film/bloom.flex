import "common.flex";
// Extract bright energy into an eighth-resolution HDR buffer.
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let cols=(w+7)>>3;
    let x=index%cols*8;let y=index/cols*8;
    let sum=0;let j=0;
    while j<8 && y+j<h {
        let i=0;
        while i<8 && x+i<w {
            let c=load64(input+((y+j)*w+x+i)*8);
            let power=((c&65535)+((c>>16)&65535)*2+(c>>32))>>2;
            if power>1700 {sum=sum+power-1700;}
            i=i+1;
        }
        j=j+1;
    }
    store64(output+index*8,sum>>6);return 0;
}
fn main(){return 78;}
