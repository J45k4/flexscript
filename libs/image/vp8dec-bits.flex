// RFC 6386 sections 7 and 9. Each partition has its own 48-byte decoder:
// cursor, end, normalized range, code value, bits below the high byte, error.
// Refill only when a decision needs more input, never across a partition.
fn ivp8_reader(r,p,n) {
    store64(r,p);store64(r+8,p+n);store64(r+16,255);
    store64(r+24,0);store64(r+32,-8);store64(r+40,0);return r;
}

fn ivp8_bit(r,prob) {
    let count=load64(r+32);let value=load64(r+24);let range=load64(r+16);
    if count<0 {
        let p=load64(r);let end=load64(r+8);
        if p>=end {store64(r+40,1);return 0;}
        if end-p>=4 {
            value=(value<<32)|im_be32(p);count=count+32;store64(r,p+4);
        }else {
            value=(value<<8)|load8(p);count=count+8;store64(r,p+1);
        }
        if value>=(range<<count) {store64(r+40,1);return 0;}
    }
    let split=1+(((range-1)*prob)>>8);
    let pivot=split<<count;
    let bit=value>=pivot;
    if bit {value=value-pivot;range=range-split;}else {range=split;}
    if range<128 {
        let shift=7-word_high_bit(range);range=range<<shift;count=count-shift;
    }
    store64(r+16,range);store64(r+24,value);store64(r+32,count);return bit;
}
fn ivp8_bits(r,n) {
    let v=0;
    while n {v=v*2+ivp8_bit(r,128);n=n-1;}
    return v;
}
fn ivp8_delta(r,n) {
    if !ivp8_bit(r,128) {return 0;}
    let v=ivp8_bits(r,n);
    if ivp8_bit(r,128) {return -v;}
    return v;
}
fn ivp8_partitions(d,p,n) {
    let count=1<<ivp8_bits(d,2);let sizes=p;
    store8(d+432,count-1);
    let prefix=(count-1)*3;
    if n<=prefix {return 0;}
    p=p+prefix;n=n-prefix;
    let i=0;
    while i<count {
        let size=n;
        if i<count-1 {
            size=im_le16(sizes)|(load8(sizes+2)<<16);sizes=sizes+3;
            if size>=n {return 0;}
        }
        ivp8_reader(d+48+i*48,p,size);
        p=p+size;n=n-size;i=i+1;
    }
    return 1;
}

// Segment records (64 bytes) initially hold signed quantizer and filter
// adjustments at 0 and 48. Convert once to six dequantizers and two filter
// levels, indexed by the segment id of each macroblock.
fn ivp8_segments(d) {
    let absolute=0;
    if ivp8_bit(d,128) {
        // A keyframe starts with zero absolute segment values. Even when
        // the map is present, the feature-data update can be omitted.
        absolute=1;
        let map=ivp8_bit(d,128);store8(d+433,map);
        if ivp8_bit(d,128) {
            absolute=ivp8_bit(d,128);
            let i=0;
            while i<4 {store64(d+448+64*i,ivp8_delta(d,7));i=i+1;}
            i=0;
            while i<4 {store64(d+448+64*i+48,ivp8_delta(d,6));i=i+1;}
        }
        if map {
            let i=0;
            while i<3 {
                let prob=255;if ivp8_bit(d,128) {prob=ivp8_bits(d,8);}
                store8(d+434+i,prob);i=i+1;
            }
        }
    }
    return absolute;
}
fn ivp8_level(level) {
    if level<0 {return 0;}if level>63 {return 63;}return level;
}
fn ivp8_filter_header(d,absolute) {
    store8(d+437,ivp8_bit(d,128));
    let level=ivp8_bits(d,6);store8(d+438,ivp8_bits(d,3));store8(d+439,level);
    let intra=0;let sub=0;
    if ivp8_bit(d,128) && ivp8_bit(d,128) {
        // Only reference slot 0 (intra) and mode slot 0 (B_PRED) apply.
        let i=0;
        while i<8 {
            let delta=ivp8_delta(d,6);
            if i==0 {intra=delta;}if i==4 {sub=delta;}
            i=i+1;
        }
    }
    let i=0;
    while i<4 {
        let seg=d+448+64*i;let f=load64(seg+48);
        if !absolute {f=f+level;}
        // Apply both signed adjustments before saturating each final level.
        f=f+intra;
        store64(seg+48,ivp8_level(f));store64(seg+56,ivp8_level(f+sub));
        i=i+1;
    }
    return 0;
}
fn ivp8_quant_header(d,absolute) {
    let base=ivp8_bits(d,7);let ydc=ivp8_delta(d,4);
    let y2dc=ivp8_delta(d,4);let y2ac=ivp8_delta(d,4);
    let uvdc=ivp8_delta(d,4);let uvac=ivp8_delta(d,4);
    let i=0;
    while i<4 {
        let seg=d+448+i*64;let q=load64(seg);
        if !absolute {q=q+base;}
        store64(seg,ivp8_quant(q+ydc,1));store64(seg+8,ivp8_quant(q,0));
        store64(seg+16,ivp8_quant(q+y2dc,1)*2);
        let ac=ivp8_quant(q+y2ac,0)*155/100;if ac<8 {ac=8;}
        store64(seg+24,ac);
        let dc=ivp8_quant(q+uvdc,1);if dc>132 {dc=132;}
        store64(seg+32,dc);store64(seg+40,ivp8_quant(q+uvac,0));
        i=i+1;
    }
    return 0;
}
fn ivp8_header(d,p,n) {
    if ivp8_bit(d,128) {return 0;} // Reserved color space.
    ivp8_bit(d,128); // Always clamp, even if the encoder promises in-range samples.
    let absolute=ivp8_segments(d);
    ivp8_filter_header(d,absolute);
    if !ivp8_partitions(d,p,n) || load64(d+40) {return 0;}
    ivp8_quant_header(d,absolute);
    ivp8_bit(d,128); // Entropy refresh has no effect on a single keyframe.
    ivp8_default_probs(d+704);ivp8_update_probs(d+1760);
    let i=0;
    while i<1056 {
        if ivp8_bit(d,load8(d+1760+i)) {store8(d+704+i,ivp8_bits(d,8));}
        i=i+1;
    }
    let skip=-1;if ivp8_bit(d,128) {skip=ivp8_bits(d,8);}
    store64(d+440,skip);
    if load64(d+40) {return 0;}
    ivp8_bmode_probs(d+1760);
    return 1;
}

// RFC 6386 section 11. Mode numbers follow the two distinct enumerations
// in the specification. Macroblock DC/V/H/TM map to subblock DC/VE/HE/TM.
fn ivp8_bmode(d,p) {
    if !ivp8_bit(d,load8(p)) {return 0;}
    if !ivp8_bit(d,load8(p+1)) {return 1;}
    if !ivp8_bit(d,load8(p+2)) {return 2;}
    if !ivp8_bit(d,load8(p+3)) {
        if !ivp8_bit(d,load8(p+4)) {return 3;}
        return 5+ivp8_bit(d,load8(p+5));
    }
    if !ivp8_bit(d,load8(p+6)) {return 4;}
    if !ivp8_bit(d,load8(p+7)) {return 7;}
    return 8+ivp8_bit(d,load8(p+8));
}
fn ivp8_luma_mode(d,above,left) {
    if ivp8_bit(d,145) {
        let mode=0;
        if ivp8_bit(d,156) {mode=2+ivp8_bit(d,128);}else {mode=ivp8_bit(d,163);}
        let bmode=mode;
        if mode==3 {bmode=1;}else if mode {bmode=mode+1;}
        bytes_fill(above,bmode,4);bytes_fill(left,bmode,4);return mode;
    }
    let i=0;
    while i<16 {
        let a=above+(i&3);let l=left+(i>>2);
        let mode=ivp8_bmode(d,d+1760+90*load8(a)+9*load8(l));
        store8(d+2960+i,mode);store8(a,mode);store8(l,mode);i=i+1;
    }
    return 4;
}
fn ivp8_chroma_mode(d) {
    if !ivp8_bit(d,142) {return 0;}
    if !ivp8_bit(d,114) {return 1;}
    return 2+ivp8_bit(d,183);
}
