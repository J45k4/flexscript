import "core.flex";
import "vp8tables.flex";
import "vp8dec-bits.flex";
import "vp8dec-transform.flex";
import "vp8dec-predict.flex";
import "vp8dec-filter.flex";

// VP8 keyframe decoder, RFC 6386. All state belongs to this decode.
//    0  partition 0 reader, followed by up to eight token readers
//  432  partition mask, segmentation map flag and three tree probabilities,
//       filter type/sharpness/base level, then skip probability at 440
//  448  four 64-byte segment records (Y1, Y2, UV quantizers, filter levels)
//  704  coefficient probabilities, then update / subblock modes at 1760
// 2688  Y2 coefficients, then a single DCT block at 2816
// 2944  left contexts, then sixteen 4x4 luma prediction modes at 2960
// 2976  scan, bands and token category probabilities
// 3072  one 16-byte context per macroblock column. Each context holds
//       4 Y, 2 U, 2 V, 1 Y2 nonempty flags, then 4 subblock modes.

// kind is the coefficient type of RFC 6386 section 13.3. Reconstruct each
// 4x4 luma block before predicting its neighbors in B_PRED macroblocks.
fn ivp8_blocks(d,r,p,s,kind,q,above,left,mode,mx,my,skip) {
    let side=4;if kind==2 {side=2;}
    if kind!=3 {
        ivp8_predict(p,s,4*side,mode,mx,my);
        if skip {return 0;}
    }
    let b=d+2816;let any=0;let y=0;
    while y<side {
        let x=0;
        while x<side {
            let dst=p+4*(y*s+x);let i=y*side+x;
            if kind==3 {
                let extra=dst-s+4;if x==3 {extra=p-s+16;}
                ivp8_predict4(dst,s,load8(d+2960+i),extra);
            }
            if !skip {
                let n=ivp8_coeff(d,r,kind,q,above+x,left+y,b);
                if n {any=1;}
                if kind==0 {store64(b,load64(d+2688+i*8));}
                if n>1 {ivp8_idct(dst,s,b);}
                else if n || kind==0 {ivp8_dc(dst,s,load64(b));}
            }
            x=x+1;
        }
        y=y+1;
    }
    return any;
}
fn ivp8_macroblock(d,r,mx,my,yp,up,vp,ys,us) {
    let id=0;
    if load8(d+433) {
        let high=ivp8_bit(d,load8(d+434));
        id=2*high+ivp8_bit(d,load8(d+435+high));
    }
    let seg=d+448+id*64;
    let skip=load64(d+440)>=0 && ivp8_bit(d,load64(d+440));
    let above=d+3072+16*mx;let left=d+2944;
    let mode=ivp8_luma_mode(d,above+9,left+9);
    let uv=ivp8_chroma_mode(d);
    if load64(d+40) {return -1;}
    let sub=mode==4;let inner=sub;
    if skip {
        // A 4x4 macroblock does not change the last Y2 context in its row
        // or column, including when coefficients are skipped explicitly.
        bytes_fill(above,0,9-sub);bytes_fill(left,0,9-sub);
    }else if !sub {
        let n=ivp8_coeff(d,r,1,seg+16,above+8,left+8,d+2688);
        ivp8_walsh(d+2688,n);inner=n!=0;
    }
    inner=inner|ivp8_blocks(d,r,yp,ys,sub*3,seg,above,left,mode,mx,my,skip);
    inner=inner|ivp8_blocks(d,r,up,us,2,seg+32,above+4,left+4,uv,mx,my,skip);
    inner=inner|ivp8_blocks(d,r,vp,us,2,seg+32,above+6,left+6,uv,mx,my,skip);
    if load64(r+40) {return -1;}
    return load64(seg+48+8*sub)|(inner<<6);
}
fn ivp8_plane(p,stride,height) {
    bytes_fill(p,127,stride);
    let i=1;
    while i<=height {store8(p+i*stride,129);i=i+1;}
    return p+stride+1;
}
fn ivp8_reconstruct(d,map,cols,rows,yp,up,vp,ys,us) {
    ivp8_token_tables(d);
    let my=0;
    while my<rows {
        let r=d+48+48*(my&load8(d+432));
        bytes_fill(d+2944,0,16);
        // Extend the top-right predictors at the rightmost macroblock.
        let end=yp-ys+16*cols;bytes_fill(end,load8(end-1),4);
        let mx=0;
        while mx<cols {
            let flags=ivp8_macroblock(d,r,mx,my,yp+16*mx,up+8*mx,vp+8*mx,ys,us);
            if flags<0 {return 0;}
            store8(map,flags);map=map+1;mx=mx+1;
        }
        yp=yp+16*ys;up=up+8*us;vp=vp+8*us;my=my+1;
    }
    return 1;
}
fn ivp8_frame(c,d,w,h,cols,rows) {
    // All planes cover whole macroblocks plus one top row and a left
    // column. Luma also needs four extra samples on the right. With 14-bit
    // dimensions and the image pixel limit the workspace is under 64 MiB.
    let ys=16*cols+8;let us=8*cols+4;
    let yn=ys*(16*rows+1);let un=us*(8*rows+1);
    let size=yn+un*2+cols*rows;
    if size>67108864 {return im_fail(c,"VP8 workspace too large");}
    let work=alloc(size);
    if work<=0 {return im_fail(c,"Cannot allocate VP8 planes");}
    let yp=ivp8_plane(work,ys,16*rows);
    let up=ivp8_plane(work+yn,us,8*rows);
    let vp=ivp8_plane(work+yn+un,us,8*rows);
    let map=work+yn+un*2;
    let image=0;
    if ivp8_reconstruct(d,map,cols,rows,yp,up,vp,ys,us) {
        if load8(d+439) {ivp8_filter(d,map,cols,rows,yp,up,vp,ys,us);}
        image=image_create(c,w,h,0);
        if image {ivp8_convert(image,yp,up,vp,ys,us);}
    }else {im_fail(c,"Invalid or truncated VP8 macroblock data");}
    syscall(11,work,size,0,0,0,0);
    return image;
}

// Input is the VP8 chunk payload, without its RIFF header or alignment byte.
fn im_decode_vp8(c,p,n) {
    if c<=0 {return 0;}
    im_ok(c);
    if p<=0 || n<10 || n>67108864 {return im_fail(c,"Invalid VP8 input size");}
    let tag=im_le16(p)|(load8(p+2)<<16);let first=tag>>5;
    // Bit 0 must signal a keyframe, profiles 4..7 are reserved and
    // bit 4 must mark this frame for display.
    if (tag&0x19)!=0x10 || im_le16(p+3)!=0x019d || load8(p+5)!=42 {
        return im_fail(c,"Invalid VP8 keyframe header");
    }
    let w=im_le16(p+6)&16383;let h=im_le16(p+8)&16383;
    if !im_valid(w,h) {return im_fail(c,"Invalid VP8 image dimensions");}
    if !first || first>=n-10 {return im_fail(c,"Invalid VP8 partition size");}
    let cols=(w+15)>>4;let rows=(h+15)>>4;
    let size=3072+16*cols;let d=alloc(size);
    if d<=0 {return im_fail(c,"Cannot allocate VP8 decoder");}
    ivp8_reader(d,p+10,first);
    let image=0;
    if ivp8_header(d,p+10+first,n-10-first) {
        image=ivp8_frame(c,d,w,h,cols,rows);
    }else {im_fail(c,"Invalid or truncated VP8 partition header");}
    syscall(11,d,size,0,0,0,0);
    return image;
}
