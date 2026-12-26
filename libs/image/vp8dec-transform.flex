// RFC 6386 section 13. Scan order, band offsets (3 contexts of 11 nodes),
// then the extra bit probabilities for magnitude categories 3 through 6.
fn ivp8_token_tables(d) {
    let z=d+2976;let bands=d+2992;let cat=d+3008;
    ivp8_p9(z,0,1,4,8,5,2,3,6,9);
    store8(z+9,12);store8(z+10,13);store8(z+11,10);store8(z+12,7);
    store8(z+13,11);store8(z+14,14);store8(z+15,15);
    ivp8_p9(bands,0,33,66,99,198,132,165,198,198);
    bytes_fill(bands+9,198,6);store8(bands+15,231);
    ivp8_p11(cat,173,148,140,0,0,0,0,0,0,0,0);
    ivp8_p11(cat+12,176,155,140,135,0,0,0,0,0,0,0);
    ivp8_p11(cat+24,180,157,141,134,130,0,0,0,0,0,0);
    ivp8_p11(cat+36,254,254,243,230,196,177,153,140,133,130,129);
    return 0;
}
fn ivp8_magnitude(r,p,cat) {
    if !ivp8_bit(r,load8(p+3)) {
        if !ivp8_bit(r,load8(p+4)) {return 2;}
        return 3+ivp8_bit(r,load8(p+5));
    }
    if !ivp8_bit(r,load8(p+6)) {
        if !ivp8_bit(r,load8(p+7)) {return 5+ivp8_bit(r,159);}
        return 7+2*ivp8_bit(r,165)+ivp8_bit(r,145);
    }
    let top=ivp8_bit(r,load8(p+8));
    let index=top*2+ivp8_bit(r,load8(p+9+top));
    let n=3+index;if index==3 {n=11;}
    let v=0;let i=0;let probs=cat+12*index;
    while i<n {v=v*2+ivp8_bit(r,load8(probs+i));i=i+1;}
    return (8<<index)+3+v;
}

// Return the scan position after the last nonzero token. Empty blocks leave
// the transform scratch untouched. A zero token suppresses the next EOB bit.
fn ivp8_coeff(d,r,kind,q,above,left,b) {
    let base=d+704+264*kind;let i=kind==0;
    let ctx=load8(above)+load8(left);
    let p=base+load8(d+2992+i)+ctx*11;
    if !ivp8_bit(r,load8(p)) {
        store8(above,0);store8(left,0);return 0;
    }
    bytes_fill(b,0,128);
    let last=0;
    while i<16 {
        ctx=0;
        if ivp8_bit(r,load8(p+1)) {
            let v=1;ctx=1;
            if ivp8_bit(r,load8(p+2)) {v=ivp8_magnitude(r,p,d+3008);ctx=2;}
            if ivp8_bit(r,128) {v=-v;}
            let step=load64(q+8*(i!=0));
            store64(b+8*load8(d+2976+i),(v*step<<48)>>48);
            last=i+1;
        }
        i=i+1;
        if i<16 {
            p=base+load8(d+2992+i)+11*ctx;
            if ctx && !ivp8_bit(r,load8(p)) {i=16;}
        }
    }
    store8(above,last!=0);store8(left,last!=0);
    return last;
}

// RFC 6386 section 14. The Y2 Walsh-Hadamard block supplies one DC value
// for each of the 16 Y1 blocks. Both transforms run columns before rows.
fn ivp8_walsh(b,n) {
    if n<=1 {
        let dc=0;if n {dc=(load64(b)+3)>>3;}
        let i=0;while i<128 {store64(b+i,dc);i=i+8;}
        return 0;
    }
    let i=0;
    while i<32 {
        let p=b+i;let a=load64(p)+load64(p+96);let d=load64(p)-load64(p+96);
        let x=load64(p+32)+load64(p+64);let y=load64(p+32)-load64(p+64);
        store64(p,a+x);store64(p+32,d+y);store64(p+64,a-x);store64(p+96,d-y);
        i=i+8;
    }
    i=0;
    while i<128 {
        let p=b+i;let a=load64(p)+load64(p+24)+3;let d=load64(p)-load64(p+24)+3;
        let x=load64(p+8)+load64(p+16);let y=load64(p+8)-load64(p+16);
        store64(p,(a+x)>>3);store64(p+8,(d+y)>>3);
        store64(p+16,(a-x)>>3);store64(p+24,(d-y)>>3);
        i=i+32;
    }
    return 0;
}
fn ivp8_clip(v) {
    if v<0 {return 0;}if v>255 {return 255;}return v;
}
fn ivp8_dc(dst,s,dc) {
    let v=(dc+4)>>3;
    if v {
        let y=0;
        while y<4 {
            store8(dst,ivp8_clip(load8(dst)+v));store8(dst+1,ivp8_clip(load8(dst+1)+v));
            store8(dst+2,ivp8_clip(load8(dst+2)+v));store8(dst+3,ivp8_clip(load8(dst+3)+v));
            dst=dst+s;y=y+1;
        }
    }
    return 0;
}
fn ivp8_idct(dst,s,b) {
    // cos(pi/8)*sqrt(2) and sin(pi/8)*sqrt(2) in Q16. Each product
    // must be truncated separately, including for negative coefficients.
    let i=0;
    while i<32 {
        let p=b+i;let x=load64(p+32);let y=load64(p+96);
        let a=load64(p)+load64(p+64);let z=load64(p)-load64(p+64);
        let c=((x*35468)>>16)-((y*85627)>>16);
        let d=((x*85627)>>16)+((y*35468)>>16);
        store64(p,a+d);store64(p+32,z+c);store64(p+64,z-c);store64(p+96,a-d);
        i=i+8;
    }
    i=0;
    while i<128 {
        let p=b+i;let x=load64(p+8);let y=load64(p+24);
        let a=load64(p)+load64(p+16)+4;let z=load64(p)-load64(p+16)+4;
        let c=((x*35468)>>16)-((y*85627)>>16);
        let d=((x*85627)>>16)+((y*35468)>>16);
        store8(dst,ivp8_clip(load8(dst)+((a+d)>>3)));
        store8(dst+1,ivp8_clip(load8(dst+1)+((z+c)>>3)));
        store8(dst+2,ivp8_clip(load8(dst+2)+((z-c)>>3)));
        store8(dst+3,ivp8_clip(load8(dst+3)+((a-d)>>3)));
        dst=dst+s;i=i+32;
    }
    return 0;
}
