// Classify both samples from the immutable deblocked picture, including
// neighbours in other CTUs. Each pair is inside one CU and one SAO record.
import "hevc_device.flex";

fn hevc_rdna_offset(src,v,table,across,shift,max) {
    let k=v>>shift;
    if across {
        k=2+hevc_sao_sign(v-hevc_get16(src-across))+hevc_sao_sign(v-hevc_get16(src+across));
    }
    return hevc_clip(v+load8(table+k)-32,0,max);
}
fn hevc_rdna_pair(src,pair,record,x,y,w,h,depth) {
    let kind=load8(record);
    if !kind {return pair;}
    let across=0;let sideways=0;
    if kind==2 {
        let dir=load8(record+1);
        sideways=dir!=1;
        if dir && (!y || y+1==h) {return pair;}
        across=2;
        if dir==1 {across=2*w;}
        if dir==2 {across=2*w+2;}
        if dir==3 {across=2*w-2;}
    }
    let a=pair&65535;let b=pair>>16;
    let max=(1<<depth)-1;
    if !sideways || x {
        a=hevc_rdna_offset(src,a,record+8,across,depth-5,max);
    }
    if !sideways || x+2<w {
        b=hevc_rdna_offset(src+2,b,record+8,across,depth-5,max);
    }
    return a|(b<<16);
}
fn kernel(index,input,output,count) {
    let width=gpu_launch_word(0);let w=width;let h=gpu_launch_word(1);
    let x=2*(gpu_block_x()*gpu_block_dim_x()+gpu_thread_x());
    if x>=w {return 0;}
    // Each workgroup row covers one luma row or two half-width Cb/Cr
    // rows. Coded dimensions are multiples of eight, even for cropped YUV.
    let y=gpu_block_y();let c=0;let base=0;
    if y>=h {
        base=w*h;y=y-h;w=w>>1;h=h>>1;c=1;
        if x>=w {x=x-w;base=base+w*h;c=2;}
    }
    let off=2*(base+y*w+x);
    let pair=gpu_load_u32(input+off);
    let sub=c!=0;
    if (gpu_launch_word(7)>>sub)&1 {
        let xx=x<<sub;let yy=y<<sub;
        let meta=gpu_launch_word(3)+(yy>>2)*2*width+(xx>>2)*8;
        if !(load8(meta+2)&64) {
            let log=gpu_launch_word(5);
            let ctu=(yy>>log)*gpu_launch_word(6)+(xx>>log);
            let record=gpu_launch_word(4)+256*ctu+64*c;
            pair=hevc_rdna_pair(input+off,pair,record,x,y,w,h,gpu_launch_word(2));
        }
    }
    // Low bits of the aligned optional DPB address carry the two enables.
    // Keep CPU references coherent without re-uploading them on later frames.
    let mirror=gpu_launch_word(7)&-4;
    if mirror {gpu_store_u32(mirror+off,pair);}
    if output {gpu_store_u32(output+off,pair);}
    return 0;
}
fn main(){return 78;}
