import "coverage.flex";

fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*8+(gpu_thread_x()&7);let y=gpu_block_y()*8+(gpu_thread_x()>>3);
    if x>=w || y>=h {return 0;}
    let sample=rz_sample(x,y);let sx=rz_x(sample);let sy=rz_y(sample);
    let best=0;let rank=0;let winner=0;let base=rz_bin_base();let shift=3;
    let tris=gpu_launch_word(4);let refs=gpu_launch_word(5);
    while shift<=9 {
        let stride=rz_bin_side(w,shift);
        let bin=base+((sy>>(shift+8))*stride+(sx>>(shift+8)))*16;
        let n=load64(bin);let list=refs+load64(bin+8)*4;
        let i=0;
        while i<n {
            let slot=gpu_load_u32(list+i*4);let q=tris+slot*96;
            let d=rz_cover(q,sx,sy);
            // Round only the visibility key, retaining 16 explicit
            // fraction bits. This suppresses interpolation speckle on
            // coplanar faces. A stable key gives the same answer for
            // every atomic bin order. Keep the full depth for shading.
            let key=(d+64)>>7;
            if key && (key>rank || (key==rank && load64(q+88)<load64(tris+(winner-1)*96+88))) {
                if rz_keep(q,x,y,d) {best=d;rank=key;winner=slot+1;}
            }
            i=i+1;
        }
        base=base+stride*rz_bin_side(h,shift)*16;shift=shift+3;
    }
    store64(output+(y*w+x)*8,rz_pair(winner,best));return 0;
}
fn main(){return 78;}
