// The range coder is the inverse of AV1 section 8.2.6. A tile owns its
// byte stream. In particular a carry can never change a tile size field,
// the frame header, or a previous tile.
import "common.flex";
import "av1_tables.flex";

// Two private 64 KiB table sets follow the encoder's local scratch.
global AV1E_CDF=16384;
global AV1E_DEFAULTS=81920;
global AV1E_LOCAL_BYTES=147456;

// 0 range, 8 low, 16 outstanding bits beyond the 15-bit window,
// 24 first byte, 32 next byte, 40 end, 48 sticky overflow.
fn av1e_start(c,p,end) {
    store64(c,32768);store64(c+8,0);store64(c+16,0);
    store64(c+24,p);store64(c+32,p);store64(c+40,end);store64(c+48,0);
    return 1;
}
fn av1e_digit(c,v) {
    let dst=load64(c+32);
    if dst>=load64(c+40) {store64(c+48,1);return 0;}
    // With only 15 bits retained and a 16-bit range a digit can include
    // a carry of two. Propagate its full value, including through 0xff.
    let carry=v>>8;let q=dst;
    while carry {
        if q<=load64(c+24) {store64(c+48,1);return 0;}
        q=q-1;let sum=load8(q)+carry;
        store8(q,sum);carry=sum>>8;
    }
    store8(dst,v);store64(c+32,dst+1);return 1;
}
// low is the lower endpoint in ordinary, non-inverted bit order. Each
// symbol shifts at most 13 bits, so low fits comfortably in a word.
fn av1e_interval(c,start,span) {
    let shift=15-word_high_bit(span);
    let low=(load64(c+8)+start)<<shift;
    let pending=load64(c+16)+shift;
    store64(c,span<<shift);
    while pending>=8 {
        pending=pending-8;
        let width=pending+15;
        av1e_digit(c,low>>width);
        low=low&((1<<width)-1);
    }
    store64(c+8,low);store64(c+16,pending);
    return 1;
}
// AV1 reserves at least four units per symbol after reducing a 15-bit
// cumulative probability by six bits.
fn av1e_symbol(c,cdf,n,s) {
    let r=load64(c);let top=r;let scale=r>>8;
    let bias=(n-1-s)<<2;
    if s {top=((scale*((32768-load64(cdf+8*s-8))>>6))>>1)+bias+4;}
    let bottom=((scale*((32768-load64(cdf+8*s))>>6))>>1)+bias;
    av1t_update(cdf,n,s);
    return av1e_interval(c,r-top,top-bottom);
}
// A transient binary CDF. The caller supplies the probability of one.
fn av1e_binary(c,prob,bit) {
    let r=load64(c);
    let split=(((r>>8)*(prob>>6))>>1)+4;
    if bit {return av1e_interval(c,r-split,split);}
    return av1e_interval(c,0,r-split);
}
fn av1e_bit(c,bit) {
    let r=load64(c);let split=((r>>8)<<7)+4;
    if bit {return av1e_interval(c,r-split,split);}
    return av1e_interval(c,0,r-split);
}
fn av1e_literal(c,v,n) {
    while n {n=n-1;av1e_bit(c,(v>>n)&1);}
    return 1;
}
fn av1e_finish(c) {
    if load64(c+48) {return 0;}
    // The normalized interval spans at least 32768. Its first point
    // congruent to 16384 mod 32768 carries the required one trailing bit
    // and zero padding, including the decoder's implicit zero extension.
    let prefix=(load64(c+8)+16383)>>15;
    if !av1e_digit(c,((prefix<<1)|1)<<(7-load64(c+16))) {return 0;}
    return load64(c+32)-load64(c+24);
}
