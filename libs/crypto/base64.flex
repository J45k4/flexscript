// Canonical, padded RFC 4648 Base64. Byte counts exclude any terminator.
// Return bytes written or -1. Decoding validates before writing and allows
// exact in-place use. Encoding requires separate input and output ranges.
import "common.flex";

pure;
fn cr_b64_digit(v) {
    if v<26 {return v+65;}
    if v<52 {return v+71;}
    if v<62 {return v-4;}
    if v==62 {return 43;}
    return 47;
}
pure;
fn cr_b64_value(c) {
    if c>=65 && c<=90 {return c-65;}
    if c>=97 && c<=122 {return c-71;}
    if c>=48 && c<=57 {return c+4;}
    if c==43 {return 62;}
    if c==47 {return 63;}
    return -1;
}
fn crypto_base64_size(n) {
    if n<0 || n>0x5ffffffffffffffd {return -1;}
    return ((n+2)/3)*4;
}
// v holds three bytes in wire order, with missing trailing bytes set to
// zero. Only the last quartet can contain one or two padding characters.
fn cr_b64_write_group(p,v,pad) {
    store8(p,cr_b64_digit(v>>18));
    store8(p+1,cr_b64_digit((v>>12)&63));
    if pad<2 {store8(p+2,cr_b64_digit((v>>6)&63));}
    else {store8(p+2,61);}
    if !pad {store8(p+3,cr_b64_digit(v&63));}
    else {store8(p+3,61);}
    return 0;
}
// Validation precedes this call. Load all digits before an in-place write.
fn cr_b64_read_group(p,pad) {
    let a=cr_b64_value(load8(p));
    let b=cr_b64_value(load8(p+1));
    let c=0;
    let d=0;
    if pad<2 {c=cr_b64_value(load8(p+2));}
    if !pad {d=cr_b64_value(load8(p+3));}
    return (a<<18)|(b<<12)|(c<<6)|d;
}
fn crypto_base64(input,n,out,capacity) {
    let size=crypto_base64_size(n);
    if size<0 || size>capacity || !cr_span(input,n) || !cr_span(out,capacity) {return -1;}
    if cr_overlap(input,n,out,size) {return -1;}
    let i=0;
    let j=0;
    while i<n {
        let v=load8(input+i)<<16;
        if i+1<n {v=v|(load8(input+i+1)<<8);}
        if i+2<n {v=v|load8(input+i+2);}
        let pad=0;
        if n-i<3 {pad=3-(n-i);}
        cr_b64_write_group(out+j,v,pad);
        i=i+3;
        j=j+4;
    }
    return size;
}
fn cr_b64_tail(value,pad) {
    if pad==2 {return (value&15)==0;}
    if pad==1 {return (value&3)==0;}
    return pad==0;
}
fn crypto_unbase64(input,n,out,capacity) {
    if !cr_span(input,n) || !cr_span(out,capacity) || (n&3) {return -1;}
    if !n {return 0;}
    let pad=0;
    if load8(input+n-1)==61 {
        pad=1;
        if load8(input+n-2)==61 {pad=2;}
    }
    let size=(n/4)*3-pad;
    if size>capacity || (input!=out && cr_overlap(input,n,out,size)) {return -1;}
    let i=0;
    let digit=0;
    while i<n-pad {
        digit=cr_b64_value(load8(input+i));
        if digit<0 {return -1;}
        i=i+1;
    }
    if !cr_b64_tail(digit,pad) {return -1;}
    i=0;
    let j=0;
    while i<n {
        let tail=0;
        if i+4==n {tail=pad;}
        let v=cr_b64_read_group(input+i,tail);
        store8(out+j,v>>16);
        if j+1<size {store8(out+j+1,v>>8);}
        if j+2<size {store8(out+j+2,v);}
        i=i+4;
        j=j+3;
    }
    return size;
}
