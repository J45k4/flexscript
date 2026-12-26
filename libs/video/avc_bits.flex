// RBSP reader. Four words hold bytes, bit cursor, bit limit and sticky error.
// The stop bit and its alignment padding are outside the readable range.
fn avc_fail(b) {store64(b+24,1);return 0;}
fn avc_error(b) {return load64(b+24);}
fn avc_bit(b) {
    let i=load64(b+8);
    if i>=load64(b+16) {return avc_fail(b);}
    store64(b+8,i+1);
    return (load8(load64(b)+(i>>3))>>(7-(i&7)))&1;
}
fn avc_bits(b,n) {
    let i=load64(b+8);
    if n<0 || n>32 || n>load64(b+16)-i {return avc_fail(b);}
    let v=0;
    while n {
        let k=8-(i&7);if k>n {k=n;}
        let x=load8(load64(b)+(i>>3));
        v=(v<<k)|((x>>(8-(i&7)-k))&((1<<k)-1));
        n=n-k;i=i+k;
    }
    store64(b+8,i);return v;
}
fn avc_ue(b) {
    let n=0;
    while !avc_bit(b) {
        if n>=31 || avc_error(b) {return avc_fail(b);}
        n=n+1;
    }
    return (1<<n)-1+avc_bits(b,n);
}
fn avc_se(b) {
    let x=avc_ue(b);
    if x&1 {return (x+1)>>1;}
    return 0-(x>>1);
}

// Remove emulation prevention bytes. src starts after the NAL header.
// A terminal 00 00 03 can protect the last CABAC padding word.
fn avc_rbsp(b,dst,src,n) {
    let i=0;let len=0;let zeros=0;
    while i<n {
        let x=load8(src+i);i=i+1;
        if zeros==2 && x==3 {
            if i<n && load8(src+i)>3 {return 0;}
            zeros=0;
        }else {
            store8(dst+len,x);len=len+1;
            if x {zeros=0;}else {zeros=zeros+1;}
        }
    }
    while len && !load8(dst+len-1) {len=len-1;}
    if !len {return 0;}
    let v=load8(dst+len-1);let end=len*8-1;
    while !(v&1) {end=end-1;v=v>>1;}
    store64(b,dst);store64(b+8,0);store64(b+16,end);store64(b+24,0);
    return 1;
}
