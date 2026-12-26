import "core.flex";
import "vp8tables.flex";
import "vp8enc-entropy.flex";
import "vp8enc-transform.flex";
import "vp8enc-predict.flex";
import "vp8enc-subblocks.flex";

// VP8 intra key frame (RFC 6386). The caller owns the RIFF and alpha
// framing. Nothing in this module depends on a decoder or a codec handle.
//
// Per-frame scratch contains the bool writer at 0, quantizers at 64,
// mode budget at 120, left edges at 128 and corner samples at 176.
// Trial scores start at 184, skip count at 216, mode table flag at 224.
// Source and predictor planes start at 256/640/1024, transforms at 1536.
// Coefficient probabilities, update probabilities and decision counts
// occupy 4096..23103. The final part of the 32 KiB holds 4x4 mode tables
// and one trial macroblock. Each 48-byte edge record holds Y/U/V pixels
// (16+8+8), nonzero contexts (4+2+2+1) and four subblock mode contexts.
fn ivp8e_qindex(quality) {
    // Piecewise interpolation gives the fine end of the slider more
    // steps, with progressively wider quantizers below quality 50.
    if quality>=90 {return ((100-quality)*9+5)/10;}
    if quality>=75 {return 9+((90-quality)*17+7)/15;}
    if quality>=50 {return 26+((75-quality)*15+12)/25;}
    if quality>=25 {return 41+((50-quality)*18+12)/25;}
    if quality>=10 {return 59+((25-quality)*17+7)/15;}
    return 76+((10-quality)*25+4)/9;
}
fn ivp8e_quantizers(s,quality) {
    let q=ivp8e_qindex(quality);
    let dc=ivp8_quant(q,1);let ac=ivp8_quant(q,0);
    let y2=ac*155/100;if y2<8 {y2=8;}
    // Finer chroma steps reduce banding after 4:2:0 upsampling.
    let uv=ivp8_quant(q-4,1);if uv>132 {uv=132;}
    store64(s+64,q);store64(s+72,dc);store64(s+80,ac);
    store64(s+88,dc*2);store64(s+96,y2);store64(s+104,uv);
    store64(s+112,ivp8_quant(q-2,0));
    return 0;
}
fn ivp8e_luma(s,above,left,out) {
    let src=s+256;let pred=s+640;
    let blocks=s+1536;let y2=blocks+2048;let stats=s+184;
    store64(stats,0);store64(stats+8,0);
    let i=0;
    while i<16 {
        let off=(i&3)*4+(i>>2)*64;
        let block=blocks+i*128;
        ivp8e_dct(src+off,pred+off,16,block);
        store64(y2+i*8,load64(block));i=i+1;
    }
    ivp8e_walsh(y2,1,1);
    out=ivp8e_quantize(y2,1,load64(s+88),load64(s+96),above+40,left+40,out,stats);
    ivp8e_walsh(y2,3,3);
    let ac=load64(s+80);
    i=0;
    while i<16 {
        let x=i&3;let y=i>>2;let block=blocks+i*128;
        store64(block,load64(y2+i*8));
        let start=out;
        out=ivp8e_quantize(block,0,0,ac,above+32+x,left+32+y,out,stats);
        if x==3 || y==3 {
            ivp8e_edges(block,pred+y*64+x*4,16,above+x*4,left+y*4,out>start+1);
        }
        i=i+1;
    }
    return out;
}
fn ivp8e_chroma(s,above,left,out) {
    let src=s+512;let pred=s+896;let block=s+1536;
    let dc=load64(s+104);let ac=load64(s+112);
    let i=0;
    while i<8 {
        let plane=i>>2;let x=i&1;let y=(i>>1)&1;
        let off=plane*64+y*32+x*4;
        ivp8e_dct(src+off,pred+off,8,block);
        let start=out;
        out=ivp8e_quantize(block,2,dc,ac,above+36+plane*2+x,left+36+plane*2+y,out,0);
        if x || y {
            let has_ac=out>start+1 && load8(out-1)>=16;
            ivp8e_edges(block,pred+off,8,above+16+plane*8+x*4,left+16+plane*8+y*4,has_ac);
        }
        i=i+1;
    }
    return out;
}
fn ivp8e_analyze(s,image,cols,rows,top,modes,out) {
    let left=s+128;let corners=s+176;let skipped=0;
    // Reserve room in partition 0 for probability updates, skip flags
    // and both large-mode trees. Limit extra subblock syntax separately.
    store64(s+120,((524287-4096)*8-10*cols*rows)*256);
    let x=0;
    while x<cols {bytes_fill(top+x*48,127,32);x=x+1;}
    let y=0;
    while y<rows {
        bytes_fill(left,129,32);bytes_fill(left+32,0,16);
        bytes_fill(corners,127+(y!=0)*2,3);
        x=0;
        while x<cols {
            let above=top+x*48;let available=(y!=0)+2*(x!=0);
            let ac=load64(s+80);
            ivp8e_load(image,x*16,y*16,s+256);
            let luma=ivp8e_choose(s+256,s+640,s+1024,16,above,left,corners,available,ac);
            let uv=ivp8e_choose(s+512,s+896,s+1024,8,above+16,left+16,corners+1,available,load64(s+112));
            let corner=load8(corners);
            store8(corners,load8(above+15));store8(corners+1,load8(above+23));
            store8(corners+2,load8(above+31));
            // The 4x4 trial runs on private edges so a rejected trial
            // cannot change the pixels or contexts of the 16x16 result.
            let ta=s+32128;let tl=s+32176;
            bytes_copy(ta,above,48);bytes_copy(tl,left,48);
            if x+1<cols {bytes_store32(ta+16,bytes_load32(above+48));}
            else {bytes_fill(ta+16,load8(above+15),4);}
            let start=out;
            out=ivp8e_luma(s,above,left,out);
            // Avoid spending sixteen mode tokens on a prediction with
            // fewer than four nonzero coefficients across Y2 and Y.
            if out-start>=17+2*4 && load64(s+120)>0 {
                let n=ivp8e_trial4(s,corner,ivp8e_score(s+184,ac)+512);
                if n {
                    luma=4;bytes_copy(start,s+32240,n);out=start+n;
                    bytes_copy(modes+1,s+32224,16);
                    bytes_copy(above,ta,16);bytes_copy(left,tl,16);
                    bytes_copy(above+32,ta+32,13);bytes_copy(left+32,tl+32,13);
                }
            }
            if luma!=4 {ivp8e_modes16(above+41,left+41,luma);}
            out=ivp8e_chroma(s,above,left,out);
            // Only the 24 or 25 one-byte descriptors remain in an empty MB.
            let skip=out==start+25-(luma==4);
            if skip {out=start;skipped=skipped+1;}
            store8(modes,luma|(uv<<3)|(skip<<5));
            modes=modes+1+16*(luma==4);x=x+1;
        }
        y=y+1;
    }
    store64(s+216,skipped);return out;
}

fn ivp8e_header(s,modes,count,top,cols) {
    let level=load64(s+80)*4/10-3;
    if level<0 {level=0;}if level>63 {level=63;}
    // BT.601, clamp reconstruction, no segments, normal loop filter.
    ivp8e_literal(s,0,4);ivp8e_literal(s,level,6);
    // Sharpness zero, no mode/ref deltas, one DCT partition.
    ivp8e_literal(s,0,6);ivp8e_literal(s,load64(s+64),7);
    ivp8e_literal(s,0,3); // Y1 DC and both Y2 deltas
    if load64(s+64) {
        // Signed UV DC and AC deltas, each a flag, four bits and sign.
        ivp8e_put(s,128,1);ivp8e_literal(s,4,4);ivp8e_put(s,128,1);
        ivp8e_put(s,128,1);ivp8e_literal(s,2,4);ivp8e_put(s,128,1);
    }else {ivp8e_literal(s,0,2);}
    ivp8e_put(s,128,0); // no entropy refresh
    ivp8e_updates(s,s+4096,s+5152,s+6208);
    let skipped=load64(s+216);let prob=0;
    ivp8e_put(s,128,skipped!=0);
    if skipped {
        prob=ivp8e_probability(count-skipped,count);ivp8e_literal(s,prob,8);
    }
    let left=s+128;bytes_fill(top,0,4*cols);
    let i=0;
    while i<count {
        let x=i%cols;
        if !x {bytes_store32(left,0);}
        let above=top+4*x;
        let mode=load8(modes);modes=modes+1;
        if skipped {ivp8e_put(s,prob,mode>>5);}
        ivp8e_luma_mode(s,mode&7);
        if (mode&7)==4 {
            ivp8e_modes4(s,above,left,modes);modes=modes+16;
        }else {ivp8e_modes16(above,left,mode&7);}
        ivp8e_chroma_mode(s,(mode>>3)&3);
        i=i+1;
    }
    return ivp8e_finish(s);
}
fn ivp8e_encode(c,s,image,quality,cols,rows,capacity) {
    let count=cols*rows;
    let top=s+32768;let modes=top+48*cols;let records=modes+17*count;
    let frame=records+count*825;let end=frame+capacity;
    ivp8e_quantizers(s,quality);
    let last=ivp8e_analyze(s,image,cols,rows,top,modes,records);
    ivp8_default_probs(s+4096);ivp8_update_probs(s+5152);
    ivp8e_tokens(s+6208,0,records,last);
    let header_end=frame+10+524287;
    if header_end>end {header_end=end;}
    ivp8e_writer(s,frame+10,header_end);
    let first=ivp8e_header(s,modes,count,top,cols);
    if first<0 {return im_fail(c,"VP8 prediction partition exceeds 19-bit limit");}
    ivp8e_writer(s,frame+10+first,end);
    ivp8e_tokens(s,s+4096,records,last);
    let second=ivp8e_finish(s);
    if second<0 {return im_fail(c,"VP8 payload exceeds 64 MiB");}
    // Version zero, displayed key frame. Width and height have scale 0.
    let tag=(first<<5)|16;let w=image_width(image);let h=image_height(image);
    store8(frame,tag);store8(frame+1,tag>>8);store8(frame+2,tag>>16);
    store8(frame+3,0x9d);store8(frame+4,1);store8(frame+5,0x2a);
    store8(frame+6,w);store8(frame+7,w>>8);store8(frame+8,h);store8(frame+9,h>>8);
    let n=10+first+second;let blob=im_blob(c,n,3|(quality<<8));
    if blob {
        bytes_copy(image_blob_data(blob),frame,n);store64(blob+32,w);store64(blob+40,h);
    }
    return blob;
}
fn im_encode_vp8(c,image,quality) {
    if c<=0 {return 0;}
    im_ok(c);
    if quality<1 || quality>100 {return im_fail(c,"WebP quality must be 1 to 100");}
    if image<=0 {return im_fail(c,"Missing image");}
    let w=image_width(image);let h=image_height(image);
    if !im_valid(w,h) || w>16383 || h>16383 {
        return im_fail(c,"Invalid VP8 dimensions");
    }
    let stride=image_stride(image);let size=load64(image+32);
    if image_pixels(image)<=0 || stride<4*w || size<4*w || h-1>(size-4*w)/stride {
        return im_fail(c,"Invalid VP8 source plane");
    }
    let cols=(w+15)/16;let rows=(h+15)/16;let count=cols*rows;
    // At most 25 blocks of 33 bytes each, plus 17 mode bytes per MB.
    // A bool takes at most seven shifts. Allow 19 bools per coefficient
    // and space for prediction syntax, capped by the image blob limit.
    let capacity=4096+count*8192;
    if capacity>67108864 {capacity=67108864;}
    // 256*count <= (w+15)*(h+15), so even for a 40 MP image the
    // workspace including the compressed stream is below 192 MiB.
    let bytes=32768+48*cols+842*count+capacity;
    let s=alloc(bytes);
    if s<=0 {return im_fail(c,"Cannot allocate VP8 encoder workspace");}
    let blob=ivp8e_encode(c,s,image,quality,cols,rows,capacity);
    syscall(11,s,bytes,0,0,0,0);return blob;
}
