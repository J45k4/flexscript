import "webp-prefix.flex";

fn wple_prefix(v) {
    if v<=4 {return v-1;}
    let high=word_high_bit(v-1);
    return (high<<1)|(((v-1)>>(high-1))&1);
}
fn wple_distance(s,w,d) {
    if d==w {return 1;}if d==1 {return 2;}
    let y=d/w;let x=d-y*w;
    let best=d+120;
    // Narrow images can have several equivalent plane codes.
    if d<=8 {best=load8(s+192+8-d);}
    if y<=7 && x<=8 {
        let code=load8(s+192+y*16+8-x);if code<best {best=code;}
    }
    if y<7 && w-x<=7 {
        let code=load8(s+192+(y+1)*16+8+w-x);if code<best {best=code;}
    }
    return best;
}
fn wple_cache_slot(cache,pixel) {
    return cache+(((pixel*0x1e35a7bd)>>24)&255)*4;
}
fn wple_use_cache(s,p,w,h) {
    let count=w*h;if count<128 {return 0;}
    if count>8192 {count=8192;}
    let cache=s+81920;bytes_fill(cache,0,1024);
    let hits=0;let i=0;
    while i<count {
        let pixel=bytes_load32(p+i*4);
        let slot=wple_cache_slot(cache,pixel);
        if bytes_load32(slot)==pixel && (!i || bytes_load32(p+i*4-4)!=pixel) &&
           (i<w || bytes_load32(p+(i-w)*4)!=pixel) {
            hits=hits+1;
        }
        bytes_store32(slot,pixel);i=i+1;
    }
    return hits*8>=count;
}
fn wple_count(p) {store64(p,load64(p)+1);return 0;}
fn wple_pair(s,a,b) {
    // Two literal codes together carry at most 30 bits.
    return wple_put(s,(a>>4)|((b>>4)<<(a&15)),(a&15)+(b&15));
}

// Two deterministic parses avoid retaining a token array proportional to
// the pixel count. The first builds histograms and counts the extra bits.
// The second emits the same matches using the chosen canonical codes.
fn wple_tokens(s,pixels,w,h,use_cache,write) {
    let green=s+1024;let red=green+536*8;let blue=red+256*8;
    let alpha=blue+256*8;let distance=alpha+256*8;
    if !write {bytes_fill(green,0,1344*8);}
    let cache=s+81920;if use_cache {bytes_fill(cache,0,1024);}
    let total=w*h;let dict=s+131072;let slots=256;
    while slots<total && slots<131072 {slots=slots*2;}
    bytes_fill(dict,0,slots*4);
    let index=0;let extra=0;
    while index<total {
        let p=pixels+index*4;let pixel=bytes_load32(p);
        let length=0;let dist=0;let start=index;
        let limit=total-index;if limit>4096 {limit=4096;}
        if limit>=3 {
            let key=(load64(p)*0x9e3779b185ebca87)^(bytes_load32(p+8)*0xc2b2ae3d);
            let slot=dict+(((key^(key>>32))>>12)&(slots-1))*4;
            let previous=bytes_load32(slot)-1;
            bytes_store32(slot,index+1);
            if previous>=0 && index-previous<=1048456 && bytes_load32(pixels+previous*4)==pixel {
                length=bytes_common_prefix(p,pixels+previous*4,limit*4)>>2;
                dist=index-previous;
            }
            // Row copies and runs can survive a dictionary collision, and
            // can start inside a span skipped by an earlier long match.
            if length<limit && index>=w && dist!=w && bytes_load32(p-w*4)==pixel {
                let above=bytes_common_prefix(p,p-w*4,limit*4)>>2;
                if above>=length {length=above;dist=w;}
            }
            if length<limit && index && dist!=1 && bytes_load32(p-4)==pixel {
                let run=bytes_common_prefix(p,p-4,limit*4)>>2;
                if run>length {length=run;dist=1;}
            }
        }
        if length>=3 {
            let value=wple_distance(s,w,dist);
            let lc=wple_prefix(length);let dc=wple_prefix(value);
            let le=0;let de=0;
            if lc>=4 {le=(lc-2)>>1;}
            if dc>=4 {de=(dc-2)>>1;}
            let lp=green+(256+lc)*8;let dp=distance+dc*8;
            if write {
                wple_emit(s,load64(lp));if le {wple_put(s,length-1,le);}
                wple_emit(s,load64(dp));if de {wple_put(s,value-1,de);}
            }else {
                wple_count(lp);wple_count(dp);extra=extra+le+de;
            }
            index=index+length;
        }else {
            let slot=wple_cache_slot(cache,pixel);
            if use_cache && bytes_load32(slot)==pixel {
                let entry=green+280*8+(slot-cache)*2;
                if write {wple_emit(s,load64(entry));}else {wple_count(entry);}
            }else {
                let gp=green+((pixel>>8)&255)*8;let rp=red+((pixel>>16)&255)*8;
                let bp=blue+(pixel&255)*8;let ap=alpha+(pixel>>24)*8;
                if write {
                    wple_pair(s,load64(gp),load64(rp));wple_pair(s,load64(bp),load64(ap));
                }else {
                    wple_count(gp);wple_count(rp);wple_count(bp);wple_count(ap);
                }
            }
            index=index+1;
        }
        if use_cache {
            while start<index {
                let color=bytes_load32(pixels+start*4);
                bytes_store32(wple_cache_slot(cache,color),color);start=start+1;
            }
        }
    }
    return extra;
}

fn wple_header(s,pixels,w,h,cache,main_image) {
    if cache {wple_put(s,17,5);}else {wple_put(s,0,1);}
    if main_image {wple_put(s,0,1);} // one prefix group
    let cost=wple_tokens(s,pixels,w,h,cache,0);
    let hist=s+1024;
    cost=cost+wple_tree(s,hist,280+cache*256);
    cost=cost+wple_tree(s,hist+536*8,256);
    cost=cost+wple_tree(s,hist+792*8,256);
    cost=cost+wple_tree(s,hist+1048*8,256);
    return cost+wple_tree(s,hist+1304*8,40);
}
