import "common.flex";
fn kernel(index,input,output,count) {
    let p=output+8*index;
    let c=load64(input+index*8);let j=gpu_launch_word(3);
    if j>0 {
        let prev=load64(p);
        c=film_pack(((prev&65535)*j+(c&65535))/(j+1),(((prev>>16)&65535)*j+((c>>16)&65535))/(j+1),((prev>>32)*j+(c>>32))/(j+1));
    }
    store64(p,c);return 0;
}
fn main(){return 78;}
