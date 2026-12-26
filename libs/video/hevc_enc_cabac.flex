// H.265 clause 9.3. Use the same state transitions, initialization and
// LPS ranges as the decoder. The arithmetic encoder occupies the first
// 64 bytes of hevc_cabac_mem. Its low endpoint has 9 bits of precision
// plus one bit for each pending renormalization shift.
fn hevce_cabac(b,dst,cap) {
    if !hevc_cabac_init(b,hevc_slice_type(b),load64(b+584)) {return 0;}
    let c=hevc_cabac_mem(b);
    store64(c,510);store64(c+8,0);store64(c+16,0);
    store64(c+24,dst);store64(c+32,dst+cap);store64(c+40,dst);
    store64(c+48,0);store64(c+56,0);
    return c;
}
fn hevce_overflow(c) {store64(c+56,1);return 0;}
// An interval spanning a word boundary can still add a carry to the
// preceding word. It cannot reach the slice header.
fn hevce_carry(c,p) {
    while p>load64(c+40) {
        p=p-1;let v=load8(p);store8(p,v+1);
        if v!=255 {return 1;}
    }
    return hevce_overflow(c);
}
// Emit complete 16-bit words. At entry there were at most 15 pending
// shifts and at most 32 new bypass bits, safely inside a signed word.
fn hevce_shift(c,low,n) {
    while n>=16 {
        let p=load64(c+24);
        if p+2>load64(c+32) {return hevce_overflow(c);}
        n=n-16;
        let v=low>>(n+9);
        if v>>16 && !hevce_carry(c,p) {return 0;}
        store64(c+24,vid_put16(p,v));
        low=low&((1<<(n+9))-1);
    }
    store64(c+8,low);store64(c+16,n);return 1;
}
fn hevce_bin(c,ctx,v) {
    let range=load64(c);let p=c+64+ctx;
    let state=load8(p);let i=state>>1;
    let lps=load8(c+512+4*i+((range>>6)&3));
    range=range-lps;
    store64(c+48,load64(c+48)+1);
    let low=load64(c+8);
    if v==(state&1) {
        if i<62 {store8(p,state+2);}
        if range>=256 {store64(c,range);return 1;}
    }else {
        low=low+range;range=lps;
        store8(p,(load8(c+768+i)<<1)|((state&1)^(i==0)));
    }
    let shift=8-word_high_bit(range);
    store64(c,range<<shift);
    return hevce_shift(c,low<<shift,load64(c+16)+shift);
}
// For equiprobable bins the range is constant. Shift in an entire
// codeword by adding the product of that codeword and the range.
fn hevce_bypass(c,v,n) {
    store64(c+48,load64(c+48)+n);
    return hevce_shift(c,(load64(c+8)<<n)+load64(c)*v,load64(c+16)+n);
}
fn hevce_terminate(c,last) {
    if load64(c+56) {return 0;}
    let range=load64(c)-2;
    store64(c+48,load64(c+48)+1);
    if !last {
        if range>=256 {store64(c,range);return 1;}
        store64(c,range<<1);
        return hevce_shift(c,load64(c+8)<<1,load64(c+16)+1);
    }
    // A terminating 1 selects an interval of width two. Its unique odd
    // integer ends with the mandatory stop bit. Zero-pad only after it.
    let bits=9+load64(c+16);
    let code=(load64(c+8)+range)|1;let p=load64(c+24);
    if code>>bits && !hevce_carry(c,p) {return 0;}
    if p+((bits+7)>>3)>load64(c+32) {return hevce_overflow(c);}
    while bits>=8 {bits=bits-8;store8(p,code>>bits);p=p+1;}
    if bits {store8(p,code<<(8-bits));p=p+1;}
    store64(c+24,p);return p-load64(c+40);
}
// H.265 limits the bin count as a function of escaped NAL
// bytes and uncompressed picture bits. One escaped cabac_zero_word is
// the three bytes 00 00 03, also for the last pair.
fn hevce_pad(dst,len,cap,bins,area) {
    return hevce_pad_depth(dst,len,cap,bins,area,8);
}
fn hevce_pad_depth(dst,len,cap,bins,area,depth) {
    // RawMinCuBits * PicSizeInMinCbsY / 32 for 4:2:0.
    let excess=3*(bins-3*area*depth/64)-32*len;
    while excess>0 {
        if len+3>cap {return 0;}
        vid_put16(dst+len,0);store8(dst+len+2,3);
        len=len+3;excess=excess-96;
    }
    return len;
}
