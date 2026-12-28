// RFC 7541 section 5.1. Support 1..8 prefix bits, values through
// 2^31-1 and at most five continuation octets. The explicit widths
// keep the shift bounds fixed even for non-minimal encodings.
import "../crypto/common.flex";

fn hpk_mask(mask) {return mask>0 && mask<=255 && !(mask&(mask+1));}

// Return value * 8 + bytes consumed, or -1. In the last octet even
// a set continuation bit by itself exceeds the value limit.
fn hpk_read_int(p,n,mask) {
    if n<1 || !hpk_mask(mask) || !cr_span(p,n) {return -1;}
    let v=load8(p)&mask;
    if v<mask {return v*8+1;}
    if n<2 {return -1;}
    let b=load8(p+1);let extra=b&127;
    if b<128 {return (v+extra)*8+2;}
    if n<3 {return -1;}
    b=load8(p+2);extra=extra|((b&127)<<7);
    if b<128 {return (v+extra)*8+3;}
    if n<4 {return -1;}
    b=load8(p+3);extra=extra|((b&127)<<14);
    if b<128 {return (v+extra)*8+4;}
    if n<5 {return -1;}
    b=load8(p+4);extra=extra|((b&127)<<21);
    if b<128 {return (v+extra)*8+5;}
    if n<6 {return -1;}
    v=v+(extra|(load8(p+5)<<28));
    if v>0x7fffffff {return -1;}
    return v*8+6;
}

fn hpk_int_size(x,mask) {
    if !hpk_mask(mask) || x<0 || x>0x7fffffff {return -1;}
    if x<mask {return 1;}
    x=x-mask;
    if x<128 {return 2;}
    if x<16384 {return 3;}
    if x<2097152 {return 4;}
    if x<268435456 {return 5;}
    return 6;
}

fn hpk_write_int(p,cap,tag,mask,x) {
    let n=hpk_int_size(x,mask);
    if n<0 || cap<n || !cr_span(p,cap) || tag<0 || tag>255 || (tag&mask) {return -1;}
    if n==1 {store8(p,tag|x);return 1;}
    store8(p,tag|mask);x=x-mask;
    if n==2 {store8(p+1,x);return 2;}
    store8(p+1,x|128);
    if n==3 {store8(p+2,x>>7);return 3;}
    store8(p+2,(x>>7)|128);
    if n==4 {store8(p+3,x>>14);return 4;}
    store8(p+3,(x>>14)|128);
    if n==5 {store8(p+4,x>>21);return 5;}
    store8(p+4,(x>>21)|128);
    store8(p+5,x>>28);
    return 6;
}
