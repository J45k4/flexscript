// HEVC in-loop filters for a single-slice 4:2:0 picture. Pixel addresses
// and steps below are in bytes, coordinates are in samples.
import "hevc_filter_math.flex";

// Each CTU has three 64-byte SAO records. Bytes 0 and 1 hold type and
// direction, 2..5 stage the four magnitudes, and 8..39 map band or edge
// indices to signed offsets biased by 32. Main and Main 10 need no scaling.
fn hevc_sao_component(b,p,c) {
    let kind=0;
    if c==2 {kind=load8(p-64);}
    else if hevc_bin(b,1) {kind=1+hevc_bypass(b);}
    store8(p,kind);
    if !kind {return !hevc_error(b);}
    let limit=(1<<(hevc_depth(b)-5))-1;
    let i=0;
    while i<4 {
        let n=0;
        while n<limit && hevc_bypass(b) {n=n+1;}
        store8(p+2+i,n);i=i+1;
    }
    let table=p+8;
    bytes_fill(table,32,32);
    if kind==1 {
        i=0;
        while i<4 {
            let n=load8(p+2+i);
            if n && hevc_bypass(b) {n=0-n;}
            store8(p+2+i,32+n);i=i+1;
        }
        let start=hevc_bypass_n(b,5);
        i=0;
        while i<4 {
            store8(table+((start+i)&31),load8(p+2+i));i=i+1;
        }
    }else {
        // Cb and Cr share the edge direction but have separate offsets.
        if c==2 {store8(p+1,load8(p-63));}
        else {store8(p+1,hevc_bypass_n(b,2));}
        store8(table,32+load8(p+2));store8(table+1,32+load8(p+3));
        store8(table+3,32-load8(p+4));store8(table+4,32-load8(p+5));
    }
    return !hevc_error(b);
}

fn hevc_sao_read(b,x,y) {
    if hevc_error(b) {return 0;}
    let luma=hevc_sao_luma(b);let chroma=hevc_sao_chroma(b);
    if !luma && !chroma {return 1;}
    let p=hevc_sao_mem(b,x,y);
    let size=1<<hevc_ctb_log(b);
    if x && hevc_bin(b,0) {
        bytes_copy(p,hevc_sao_mem(b,x-size,y),192);
    }else if y && hevc_bin(b,0) {
        bytes_copy(p,hevc_sao_mem(b,x,y-size),192);
    }else {
        if luma && !hevc_sao_component(b,p,0) {return 0;}
        if chroma && !hevc_sao_component(b,p+64,1) {return 0;}
        if chroma && !hevc_sao_component(b,p+128,2) {return 0;}
    }
    return !hevc_error(b);
}

fn hevc_db_beta(i) {
    if i<16 {return 0;}
    if i<=28 {return i-10;}
    if i>51 {return 64;}
    return 2*i-38;
}
fn hevc_db_tc(i) {
    if i<18 {return 0;}
    if i>53 {return 24;}
    let t="01 01 01 01 01 01 01 01 01 02 02 02 02 03 03 03 03 04 04 04 05 05 06 06 07 08 09 10 11 13 14 16 18 20 22 24";
    let p=t+3*(i-18);
    return 10*(load8(p)-48)+load8(p+1)-48;
}

fn hevc_db_strength(b,x,y,horizontal,edges,flags) {
    if flags&16 {return 2;}
    if (edges&4) && (flags&32) {return 1;}
    let p=hevc_mv(b,x-1+horizontal,y-horizontal);
    let q=hevc_mv(b,x,y);
    return hevc_db_motion_strength(p,q);
}

// Each four-sample chroma segment takes the strength and QPs from
// the start of the corresponding eight-sample luma span.
fn hevc_db_chroma(b,c,x,y,horizontal,qp,writep,writeq,max) {
    let shift=hevc_depth(b)-8;
    let qpi=hevc_clip(qp+hevc_pps_offset(b,c),0-6*shift,57);
    let tc=hevc_db_tc(hevc_chroma_qp(qpi)+2+hevc_tc(b))<<shift;
    let q=hevc_dst(b,c,x>>1,y>>1);
    let d=2;let step=2*hevc_stride(b,c);
    if horizontal {d=step;step=2;}
    return hevc_db_chroma_samples(q,d,step,tc,writep,writeq,max);
}
fn hevc_db_pass(b,horizontal) {
    let w=hevc_width(b);let h=hevc_height(b);
    let d=2;let step=2*hevc_stride(b,0);
    let xmax=w;let ymax=h;
    if horizontal {d=step;step=2;xmax=h;ymax=w;}
    let shift=hevc_depth(b)-8;let max=(1<<hevc_depth(b))-1;
    let along=0;
    while along<ymax {
        let edge=8;
        while edge<xmax {
            let x=edge;let y=along;
            if horizontal {x=along;y=edge;}
            let q=hevc_meta(b,x,y);
            let fq=load8(q+2);let edges=(fq>>horizontal)&5;
            if edges {
                let p=hevc_meta(b,x-1+horizontal,y-horizontal);
                let fp=load8(p+2);
                let bs=hevc_db_strength(b,x,y,horizontal,edges,fp|fq);
                let writep=!(fp&64);let writeq=!(fq&64);
                if bs && (writep || writeq) {
                    let qp=((load8(p+3)+load8(q+3)+1)>>1)-12;
                    let beta=hevc_db_beta(qp+hevc_beta(b))<<shift;
                    let tc=hevc_db_tc(qp+2*(bs-1)+hevc_tc(b))<<shift;
                    hevc_db_luma(hevc_dst(b,0,x,y),d,step,beta,tc,writep,writeq,max);
                    if bs==2 && !(edge&15) && !(along&7) {
                        hevc_db_chroma(b,1,x,y,horizontal,qp,writep,writeq,max);
                        hevc_db_chroma(b,2,x,y,horizontal,qp,writep,writeq,max);
                    }
                }
            }
            edge=edge+8;
        }
        along=along+4;
    }
    return 1;
}

fn hevc_sao_block(b,c,p,x,y,size,src,w,h) {
    let sub=c!=0;
    let endx=x+size;let endy=y+size;
    if endx>w {endx=w;}if endy>h {endy=h;}
    let across=0;
    if load8(p)==2 {
        // Exclude only picture borders that lack a required neighbour.
        let dir=load8(p+1);
        if dir!=1 {
            if !x {x=1;}if endx==w {endx=w-1;}
        }
        if dir!=0 {
            if !y {y=1;}if endy==h {endy=h-1;}
        }
        across=2;
        if dir==1 {across=2*w;}
        if dir==2 {across=2*w+2;}
        if dir==3 {across=2*w-2;}
    }
    let shift=hevc_depth(b)-5;let max=(1<<hevc_depth(b))-1;
    let table=p+8;let unit=4>>sub;
    let row=y;
    while row<endy {
        let s=src+2*(row*w+x);
        let dst=hevc_dst(b,c,x,row);
        let col=x;
        while col<endx {
            let stop=(col|(unit-1))+1;
            if stop>endx {stop=endx;}
            if load8(hevc_meta(b,col<<sub,row<<sub)+2)&64 {
                let skip=2*(stop-col);dst=dst+skip;s=s+skip;col=stop;
            }else {
                while col<stop {
                    let v=hevc_get16(s);
                    let k=v>>shift;
                    if across {
                        k=2+hevc_sao_sign(v-hevc_get16(s-across))+hevc_sao_sign(v-hevc_get16(s+across));
                    }
                    hevc_put16(dst,hevc_clip(v+load8(table+k)-32,0,max));
                    s=s+2;dst=dst+2;col=col+1;
                }
            }
        }
        row=row+1;
    }
    return 1;
}
fn hevc_sao_plane(b,c) {
    let sub=c!=0;
    let w=hevc_width(b)>>sub;let h=hevc_height(b)>>sub;
    let size=1<<(hevc_ctb_log(b)-sub);
    // Classify all edges from the same deblocked plane, including edges
    // between CTUs. The destination can have padding after each row.
    let src=hevc_filter_scratch(b);
    let y=0;
    while y<h {
        bytes_copy(src+2*y*w,hevc_dst(b,c,0,y),2*w);
        y=y+1;
    }
    y=0;
    while y<h {
        let x=0;
        while x<w {
            let p=hevc_sao_mem(b,x<<sub,y<<sub)+64*c;
            if load8(p) {hevc_sao_block(b,c,p,x,y,size,src,w,h);}
            x=x+size;
        }
        y=y+size;
    }
    return 1;
}
fn hevc_filter(b) {
    if hevc_error(b) {return 0;}
    if hevc_deblock(b) {
        // HEVC coded dimensions are multiples of the minimum CU size.
        if (hevc_width(b)|hevc_height(b))&7 {return hevc_fail(b);}
        hevc_db_pass(b,0);hevc_db_pass(b,1);
    }
    if hevc_sao_luma(b) {hevc_sao_plane(b,0);}
    if hevc_sao_chroma(b) {hevc_sao_plane(b,1);hevc_sao_plane(b,2);}
    return !hevc_error(b);
}
