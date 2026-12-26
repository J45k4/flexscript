// AV1 segmentation and superblock loop filter deltas (5.9, 5.11, 7.14).
// 3840 flags, 3848 lazy allocation, 3856 primary and 3864 candidate map,
// 3872 eight 16-byte feature rows, 4000 SB filter grid, 4008 filter step,
// 4009 multi-component mode, 4012 four running filter deltas,
// 4024 exact feature masks, including explicitly signalled zero deltas.
// Each segment row holds signed ALT_Q, four signed filter offsets,
// reference number + 1 (zero for automatic), skip, global MV and lossless.
fn av1d_segment(d,i) {return d+3872+16*i;}
fn av1d_feature(d) {return av1d_segment(d,load8(d+3845));}
fn av1d_segment_state(d,slot) {return av1d_saved_info(d,slot)-144;}
fn av1d_save_segments(d,slot) {
    let dst=av1d_segment_state(d,slot);store8(dst,load8(d+3840));
    if load8(dst) {
        store8(dst+1,load8(d+3843));store8(dst+2,load8(d+3844));
        bytes_copy(dst+8,d+3872,128);
        store64(dst+136,load64(d+4024));
    }
    return 1;
}
// Each slot has a byte per 4x4 region. The low bits are the segment ID.
// Bit 3 is the temporal prediction flag for the next spatial neighbour.
// An unpublished picture must never overwrite a pinned entry reference.
fn av1d_maps_size(d) {
    let size=load64(d+208);let sb=av1d_sb(d);
    return 17*(size>>4)+4*(size/(sb*sb));
}
fn av1d_segment_map(d,slot) {return load64(d+3848)+(slot-1)*(load64(d+208)>>4);}
fn av1d_maps_begin(d,slot) {
    if !load8(d+3840) && !load8(d+4008) {return 1;}
    if !load64(d+3848) {
        let n=av1d_maps_size(d);
        if load64(d+224)+n+(load64(d+376)!=0)*8*av1d_extra_size(d)>536870912 {return 0;}
        let p=alloc(n);if p<=0 {return 0;}store64(d+3848,p);
    }
    store64(d+3864,av1d_segment_map(d,slot));store64(d+4000,av1d_segment_map(d,18));
    return 1;
}
fn av1d_segment_data(d) {
    let i=0;
    while i<8 {
        let f=av1d_segment(d,i);let j=0;
        while j<8 {
            if av1d_bit(d) {
                store8(d+4024+i,load8(d+4024+i)|(1<<j));
                store8(d+3843,i);
                if !j {store64(f,av1d_max(-255,(av1d_bits(d,9)^256)-256));}
                else if j<5 {store8(f+7+j,av1d_max(-63,(av1d_bits(d,7)^64)-64));}
                else {
                    store8(d+3844,1);
                    let value=1;if j==5 {value=1+av1d_bits(d,3);}
                    store8(f+7+j,value);
                }
            }
            j=j+1;
        }
        i=i+1;
    }
    return !av1d_error(d);
}
fn av1d_segments(d,zero_deltas) {
    bytes_fill(d+3840,0,8);bytes_fill(d+3856,0,160);store64(d+4024,0);
    let q=load64(d+560);
    store8(d+521,!q && zero_deltas);
    if !av1d_bit(d) {return 1;}
    store8(d+3840,1);store8(d+3841,1);
    let primary=load8(d+526);let update=1;
    if primary!=7 {
        let slot=av1d_slot(d,primary+1);if !slot {return 0;}
        let info=av1d_segment_state(d,slot);
        if load8(info) {store64(d+3856,av1d_segment_map(d,slot));}
        store8(d+3841,av1d_bit(d));
        if load8(d+3841) {store8(d+3842,av1d_bit(d));}
        update=av1d_bit(d);
        if !update && load8(info) {
            store8(d+3843,load8(info+1));store8(d+3844,load8(info+2));
            bytes_copy(d+3872,info+8,128);
            store64(d+4024,load64(info+136));
        }
    }
    store8(d+3846,update);
    if update && !av1d_segment_data(d) {return 0;}
    let i=0;let all=zero_deltas;
    while i<8 {
        let f=av1d_segment(d,i);let lossless=zero_deltas && q+load64(f)<=0;
        store8(f+15,lossless);all=all && lossless;i=i+1;
    }
    store8(d+521,all);return !av1d_error(d);
}
fn av1d_block_lossless(d) {
    if load8(d+3840) {return load8(av1d_feature(d)+15);}
    return av1d_lossless(d);
}
// Spatial prediction uses the left ID unless upper-left agrees with above.
// The entropy symbol counts alternately above and below that prediction.
fn av1d_segment_id(d,up,left,corner,skip) {
    let pred=left;let ctx=0;
    if corner>=0 {
        if corner==up {pred=up;}
        if up==left && up==corner {ctx=2;}
        else if corner==up || corner==left || up==left {ctx=1;}
    }else if left<0 {pred=av1d_max(up,0);}
    if skip {return pred;}
    let diff=av1d_symbol(d,AV1D_SEG_ID+72*ctx,8);
    let last=load8(d+3843);if diff>last {return -1;}
    if diff<=2*vid_min(pred,last-pred) {
        if diff&1 {return pred+(diff+1)/2;}
        return pred-diff/2;
    }
    if 2*pred<=last {return diff;}return last-diff;
}
fn av1d_segment_block(d,b,x,y) {
    let stride=av1d_stride(d,0)>>2;let at=(y>>2)*stride+(x>>2);
    let map=load64(d+3864)+at;let prev=load64(d+3856);
    let width=vid_min(load8(b),av1d_cols(d)-x)>>2;
    let height=vid_min(load8(b+1),av1d_rows(d)-y)>>2;
    let left=-1;let up=-1;let corner=-1;let ctx=0;
    if x>av1d_x0(d) {left=load8(map-1)&7;ctx=load8(map-1)>>3;}
    if y>av1d_y0(d) {up=load8(map-stride)&7;ctx=ctx+(load8(map-stride)>>3);}
    if up>=0 && left>=0 {corner=load8(map-stride-1)&7;}
    let predicted=0;let skip=load8(b+2);
    if !skip && load8(d+3842) {predicted=av1d_symbol(d,AV1D_SEG_PRED+24*ctx,2);}
    let id=0;let j=0;
    if predicted || !load8(d+3841) {
        // The primary reference predicts the smallest ID under the block.
        if prev {
            id=7;
            while j<height && id {
                let p=prev+at+stride*j;let i=0;
                while i<width {id=vid_min(id,load8(p+i)&7);i=i+1;}
                j=j+1;
            }
        }
    }else {id=av1d_segment_id(d,up,left,corner,skip);}
    if id<0 || av1d_error(d) {return 0;}
    store8(d+3845,id);j=0;
    while j<height {bytes_fill(map+j*stride,id+8*predicted,width);j=j+1;}
    return 1;
}
// Quantizer and loop filter deltas share a signed escape syntax. CurrentQIndex
// is a per-tile predictor and must never include a per-block ALT_Q adjustment.
fn av1d_read_delta(d,model) {
    let v=av1d_symbol(d,model,4);
    if v==3 {
        let n=1+av1d_literal(d,3);
        v=av1d_literal(d,n)+(1<<n)+1;
    }
    if v && av1d_literal(d,1) {return -v;}return v;
}
fn av1d_lf_cell(d,x,y) {
    let sb=av1d_sb(d);
    return load64(d+4000)+4*((y/sb)*(av1d_stride(d,0)/sb)+x/sb);
}
fn av1d_block_quant(d,b,x,y) {
    let sb=av1d_sb(d);let step=load8(d+536);let q=load64(d+752);
    if step && !((x|y)&(sb-1)) {
        let read=!load8(b+2) || load8(b)!=sb || load8(b+1)!=sb;
        if read {
            q=av1d_clip(q+av1d_read_delta(d,AV1D_DELTA_Q)*step,1,255);
            store64(d+752,q);
        }
        let lf=load8(d+4008);
        if lf {
            let multi=load8(d+4009);let dst=av1d_lf_cell(d,x,y);let i=0;
            while i<1+multi*3 {
                let v=(load8(d+4012+i)^128)-128;
                if read {
                    let delta=av1d_read_delta(d,AV1D_DELTA_LF+40*(i+multi));
                    v=av1d_clip(v+delta*lf,-63,63);store8(d+4012+i,v);
                }
                store8(dst+i,v);i=i+1;
            }
        }
        if !load8(d+3840) {av1d_quant_scales(d,q);}
    }
    if load8(d+3840) {av1d_quant_scales(d,av1d_sat(q+load64(av1d_feature(d))));}
    return !av1d_error(d);
}
fn av1d_adjust_level(d,m,index,level) {
    let offset=m-load64(d+240);
    if load8(d+4008) {
        let stride=av1d_stride(d,0);
        let y=(offset>>4)/stride*4;let x=((offset>>4)%stride)*4;
        let delta=load8(av1d_lf_cell(d,x,y)+load8(d+4009)*index);
        level=av1d_clip(level+(delta^128)-128,0,63);
    }
    if load8(d+3840) {
        let id=load8(load64(d+3864)+(offset>>4))&7;
        let delta=load8(av1d_segment(d,id)+8+index);
        level=av1d_clip(level+(delta^128)-128,0,63);
    }
    return level;
}
