// Only pixels whose nearest surface transmits need a second search. Hold
// the nearest non-transmitting hit and the axial distance to the first exit
// from this glass object. The first visibility buffer stays intact for picks.
import "coverage.flex";

fn rz_transmissive(q,x,y,d) {
    let o=load64(q+72);let tri=load64(q+88)-load64(o+160);
    let id=load64(o+8);let attr=0;
    if load64(o)==3 {
        if load64(o+184)==64 {
            attr=load64(o+232)+tri*128;
            if !id {id=(load64(attr+120)&65535)+load64(o+248);}
        }else if !id {id=load64(load64(o+176)+tri*80+72)+load64(o+248);}
    }
    let w=gpu_launch_word(2);
    if id<=0 || id>load64(w+536) {return 0;}
    let m=load64(w+360)+id*96;let amount=load64(m+32);
    if !amount || load64(m+72)>=0 || !attr {return amount;}
    if load64(m+80)&4 {return 0;}
    let tex=load64(m+64)+544;if !load64(tex) {return amount;}
    let p=attr+72;if load64(tex+40) {p=mt_extra_ptr(attr);}
    let u=0;let v=0;
    if p {
        let bary=rz_bary(q,x,y,gpu_f32_rcp_approx(d));
        u=mt_interp(p,16,bary);v=mt_interp(p+8,16,bary);
    }
    return (amount*(mt_fetch(tex,u,v)&65535)+2048)>>12;
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*8+(gpu_thread_x()&7);let y=gpu_block_y()*8+(gpu_thread_x()>>3);
    if x>=w || y>=h {return 0;}
    let addr=(y*w+x)*8;let front=load64(input+addr);let guide=output+w*h*16+addr;
    let tris=gpu_launch_word(4);let refs=gpu_launch_word(5);
    let first=tris+((front&4294967295)-1)*96;
    if !front || !rz_transmissive(first,x,y,front>>32) {
        store64(output+addr,front);store64(guide,0);return 0;
    }
    let object=load64(load64(first+72)+16);
    let sample=rz_sample(x,y);let sx=rz_x(sample);let sy=rz_y(sample);
    let rank=0;let winner=0;let best=0;let back=0;
    let base=rz_bin_base();let shift=3;
    while shift<=9 {
        let stride=rz_bin_side(w,shift);
        let bin=base+((sy>>(shift+8))*stride+(sx>>(shift+8)))*16;
        let size=load64(bin);let list=refs+load64(bin+8)*4;
        let i=0;
        while i<size {
            let slot=gpu_load_u32(list+i*4);let q=tris+slot*96;
            if q!=first {
                let d=rz_cover(q,sx,sy);let key=(d+64)>>7;
                if key && key>=rank && rz_keep(q,x,y,d) {
                    if rz_transmissive(q,x,y,d) {
                        if d>back && key<(((front>>32)+64)>>7) && load64(load64(q+72)+16)==object {back=d;}
                    }else if key>rank || load64(q+88)<load64(tris+(winner-1)*96+88) {
                        rank=key;best=d;winner=slot+1;
                    }
                }
            }
            i=i+1;
        }
        base=base+stride*rz_bin_side(h,shift)*16;shift=shift+3;
    }
    let near=pt_int(gpu_f32_rcp_approx(front>>32));
    let delta=0;
    if back || best {delta=pt_max(1,pt_int(gpu_f32_rcp_approx(pt_max(back,best)))-near);}
    store64(guide,rz_pair(near,delta));store64(output+addr,rz_pair(winner,best));return 0;
}
fn main(){return 78;}
