// H.265 8.5.3.3. One lane reconstructs two horizontal samples of a
// single 4x4 luma (or 2x2 chroma) motion block. The input reference
// planes are immutable. Row filters are shared within the motion block.
import "../../../lib/gpu.flex";

fn hevc_mc_clip(v,max) {
    // Border extension and both clamps around the residual addition
    // are lane-local. Select either limit with a signed arithmetic mask.
    let d=(v&((v>>63)^ -1))-max;
    return max+(d&(d>>63));
}
// Represent the two signed accumulators as lo + hi*2^32. Linear filters
// and weights operate on both with one word multiply. All intermediate
// components fit signed 32 bits. Undo the borrow from a negative lo
// before extracting hi, and truncate each component independently.
fn hevc_mc_lo(v) {return (v<<32)>>32;}
fn hevc_mc_hi(v) {return (v>>32)+((v>>31)&1);}
fn hevc_mc_shift(v,k) {
    return (hevc_mc_lo(v)>>k)+((hevc_mc_hi(v)>>k)<<32);
}
// Filter coefficients, one signed byte per tap, leftmost tap first.
fn hevc_mc_taps(chroma,f) {
    if !f {return 0;}
    if !chroma {
        if f==1 {return 0x0001fb113af604ff;}
        if f==2 {return 0xff04f52828f504ff;}
        return 0xff04f63a11fb0100;
    }
    if f==1 {return 0xfe0a3afe;}
    if f==2 {return 0xfe1036fc;}
    if f==3 {return 0xfc1c2efa;}
    if f==4 {return 0xfc2424fc;}
    if f==5 {return 0xfa2e1cfc;}
    if f==6 {return 0xfc3610fe;}
    return 0xfe3a0afe;
}
fn hevc_mc_row(row,w,x,taps,pad,shift) {
    if !taps {
        let a=gpu_load_u16(row+2*hevc_mc_clip(x,w-1));
        let b=gpu_load_u16(row+2*hevc_mc_clip(x+1,w-1));
        return (a|(b<<32))<<(6-shift);
    }
    x=x-pad;
    // Issue independent loads in the common interior. Only a straddling
    // filter needs the per-tap boundary extension below.
    if x>=0 && x+2*pad+2<w {
        let p=row+2*x;
        let a=gpu_load_u16(p);let b=gpu_load_u16(p+2);let c=gpu_load_u16(p+4);
        let d=gpu_load_u16(p+6);let e=gpu_load_u16(p+8);
        let v=(a|(b<<32))*((taps<<56)>>56)+(b|(c<<32))*((taps<<48)>>56)+
              (c|(d<<32))*((taps<<40)>>56)+(d|(e<<32))*((taps<<32)>>56);
        if pad==3 {
            let f=gpu_load_u16(p+10);let g=gpu_load_u16(p+12);
            let h=gpu_load_u16(p+14);let i=gpu_load_u16(p+16);
            v=v+(e|(f<<32))*((taps<<24)>>56)+(f|(g<<32))*((taps<<16)>>56)+
                (g|(h<<32))*((taps<<8)>>56)+(h|(i<<32))*(taps>>56);
        }
        return hevc_mc_shift(v,shift);
    }
    let a=gpu_load_u16(row+2*hevc_mc_clip(x,w-1));
    let sum=0;let left=2*pad+2;
    while left {
        x=x+1;
        let b=gpu_load_u16(row+2*hevc_mc_clip(x,w-1));
        sum=sum+(a|(b<<32))*((taps<<56)>>56);
        a=b;taps=taps>>8;left=left-1;
    }
    return hevc_mc_shift(sum,shift);
}
fn hevc_mc_predict(src,w,h,x,y,sub,mv,shift) {
    let k=2+sub;let mask=(1<<k)-1;
    let group=4>>sub;let pos=y&(group-1);
    let dx=(mv<<48)>>48;let dy=(mv<<32)>>48;
    x=x+(dx>>k);y=y+(dy>>k);
    let pad=3-2*sub;
    let fx=hevc_mc_taps(sub,dx&mask);
    let fy=hevc_mc_taps(sub,dy&mask);

    // A wave covers 16x4 pixels. The two or four lanes at the same
    // x inside one motion block always use the same reference and MV.
    // Together they need 5 or 11 horizontal pairs, including padding.
    // Each lane filters three rows and shares them for the vertical pass.
    if fy {y=y-pad;}
    let a=hevc_mc_row(src+2*w*hevc_mc_clip(y,h-1),w,x,fx,pad,shift);
    if !fy {return a;}
    let b=hevc_mc_row(src+2*w*hevc_mc_clip(y+group,h-1),w,x,fx,pad,shift);
    let c=hevc_mc_row(src+2*w*hevc_mc_clip(y+2*group,h-1),w,x,fx,pad,shift);
    let high=fy>>(8*group);
    let sum=a*((fy<<56)>>56)+b*((high<<56)>>56);
    let base=gpu_lane()-8*pos;let i=1;
    while i<group {
        // For each pair of taps, a lane sends the next group of rows
        // when the receiving row wraps around the motion block.
        let wrap=0-(pos<i);
        let lane=base+8*((pos+i)&(group-1));
        let lo=gpu_shuffle(a^((a^b)&wrap),lane,4294967295);
        let hi=gpu_shuffle(b^((b^c)&wrap),lane,4294967295);
        fy=fy>>8;high=high>>8;
        sum=sum+lo*((fy<<56)>>56)+hi*((high<<56)>>56);
        i=i+1;
    }
    return hevc_mc_shift(sum,6);
}
fn hevc_mc_weighted(ref,base,w,h,x,y,c,mv,shift) {
    let src=gpu_load_u64(ref)+base;
    let blend=gpu_load_u64(ref+8+8*c);
    let pair=hevc_mc_predict(src,w,h,x,y,c!=0,mv,shift);
    let bias=blend>>32;
    return pair*hevc_mc_lo(blend)+bias+(bias<<32);
}
fn kernel(index,input,output,count) {
    let width=gpu_launch_word(0);let w=width;let h=gpu_launch_word(1);
    // Keep each wave on a 16x4 region to share motion records and reduce
    // divergence between integer, fractional and bidirectional prediction.
    let lane=gpu_thread_x();
    let x=gpu_block_x()*16+2*(lane&7);let y=gpu_block_y()*8+(lane>>3);
    if x>=w || y>=h+(h>>1) {return 0;}
    let n=w*h;let c=0;let base=0;
    // Both chroma planes fit side by side in the same dispatch row.
    if y>=h {
        y=y-h;w=w>>1;h=h>>1;c=1;base=2*n;
        if x>=w {x=x-w;c=2;base=base+(n>>1);}
    }
    let sub=c!=0;let off=base+2*(y*w+x);
    let block=((y<<sub)>>2)*2*width+((x<<sub)>>2)*8;
    let meta=gpu_load_u64(input+n+block);
    // Intra blocks and inter neighbours already needed by intra are final.
    if (meta&(16<<16)) || ((meta>>40)&255)==2 {return 0;}
    let pair=gpu_load_u32(output+off);
    let a=(meta>>48)&255;let d=(meta>>56)&255;let table=gpu_launch_word(3);
    if (!a && !d) || a>gpu_launch_word(4) || d>gpu_launch_word(5) {
        gpu_system_store_release64(table+1024,1);return 0;
    }
    let depth=gpu_launch_word(2);
    let shift=(gpu_launch_word(6)>>(8*sub))&255;
    let mv=input+2*block;let sum=0;
    if a {
        sum=hevc_mc_weighted(table+32*(a-1),base,w,h,x,y,c,gpu_load_u32(mv+4),depth-8);
    }
    if d {
        sum=sum+hevc_mc_weighted(table+32*(d+15),base,w,h,x,y,c,gpu_load_u32(mv+12),depth-8);
        if a {shift=shift+1;}
    }
    // Clip the prediction before adding the signed transform residual.
    let limit=(1<<depth)-1;
    let p=hevc_mc_clip(hevc_mc_lo(sum)>>shift,limit);
    let q=hevc_mc_clip(hevc_mc_hi(sum)>>shift,limit);
    p=hevc_mc_clip(p+((pair<<48)>>48),limit);
    q=hevc_mc_clip(q+((pair<<32)>>48),limit);
    gpu_store_u32(output+off,p|(q<<16));
    return 0;
}
fn main() {return 78;}
