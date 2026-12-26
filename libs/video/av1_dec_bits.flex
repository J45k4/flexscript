// Uncompressed bit fields are big-endian. All source reads, including
// the last partial byte of a header, are bounded by the current OBU.
fn av1d_reader(d,p,n) {
    store64(d,p);store64(d+8,0);store64(d+16,n*8);store64(d+24,0);
    return 1;
}
fn av1d_bits(d,k) {
    let pos=load64(d+8);let end=pos+k;
    if k<0 || k>32 || end>load64(d+16) {return av1d_fail(d);}
    let src=load64(d);let v=0;
    while pos<end {
        let n=vid_min(end-pos,8-(pos&7));
        let b=load8(src+(pos>>3));
        v=(v<<n)|((b>>(8-(pos&7)-n))&((1<<n)-1));
        pos=pos+n;
    }
    store64(d+8,end);return v;
}
fn av1d_bit(d) {return av1d_bits(d,1);}
fn av1d_uvlc(d) {
    let zeros=0;
    while !av1d_bit(d) {
        zeros=zeros+1;
        if zeros>=32 || av1d_error(d) {return av1d_fail(d);}
    }
    return (1<<zeros)-1+av1d_bits(d,zeros);
}
fn av1d_ns(d,n) {
    if n<=1 {return 0;}
    let w=word_high_bit(n)+1;let m=(1<<w)-n;let v=av1d_bits(d,w-1);
    if v<m {return v;}return 2*v-m+av1d_bit(d);
}
fn av1d_aligned(d) {return !av1d_bits(d,(-load64(d+8))&7) && !av1d_error(d);}
fn av1d_trailing(d) {
    if !av1d_bit(d) || !av1d_aligned(d) {return 0;}
    let pos=load64(d+8);let end=load64(d+16);let p=load64(d);
    while pos<end {if load8(p+(pos>>3)) {return 0;}pos=pos+8;}
    return 1;
}

// Low-overhead OBU. Only the last OBU of an MP4 sample may omit its size.
// leb128() permits non-minimal encodings of up to eight bytes.
fn av1d_obu(d,p,end,config) {
    if p>=end {return 0;}
    let h=load8(p);p=p+1;
    if h&129 {return 0;}
    if h&4 {
        if p>=end || load8(p) {return 0;} // no temporal or spatial layers
        p=p+1;
    }
    let n=end-p;
    if h&2 {
        n=0;let shift=0;let more=1;
        while more {
            if p>=end || shift>=56 {return 0;}
            let b=load8(p);p=p+1;
            n=n|((b&127)<<shift);shift=shift+7;more=b&128;
        }
        if n>end-p {return 0;}
    }else if config {return 0;}
    av1d_reader(d,p,n);store64(d+32,(h>>3)&15);store64(d+40,n);
    return p+n;
}
fn av1d_opaque(d,kind) {
    let p=load64(d);let n=load64(d+40);
    if kind==5 {
        // metadata_type and at least a trailing bit. The payload does
        // not affect reconstruction for this single operating point.
        let i=0;let more=1;let value=0;
        while more {
            if i>=8 || i+1>=n {return 0;}
            let b=load8(p+i);value=value|((b&127)<<(7*i));more=b&128;i=i+1;
        }
        if value>4294967295 {return 0;}
        p=p+i;n=n-i;
    }else if kind!=15 {return 0;}
    else if !n {return 1;}
    while n && !load8(p+n-1) {n=n-1;}
    return n>0;
}
