// A zero byte is necessary for an emulation prevention sequence.
// Subtract one from each byte and test which top bits became set.
fn hevc_no_zero(v) {return !((v-0x0101010101010101)&(v^ -1)&0x8080808080808080);}

// The NAL header is not part of the RBSP. A terminal prevention byte may
// protect a cabac_zero_word. Reject forbidden start-code emulations.
fn hevc_unescape(dst,src,n) {
    let len=0;let zeros=0;let end=src+n;
    while src<end {
        // Only skip a word if there is no pending two-byte prefix.
        while zeros<2 && end-src>=8 && hevc_no_zero(load64(src)) {
            store64(dst+len,load64(src));src=src+8;len=len+8;zeros=0;
        }
        if src==end {return len;}
        let v=load8(src);src=src+1;
        if zeros==2 && v<=3 {
            if v!=3 || (src<end && load8(src)>3) {return 0;}
            zeros=0;
        }else {
            store8(dst+len,v);len=len+1;
            if v {zeros=0;}else {zeros=zeros+1;}
        }
    }
    return len;
}
fn hevc_reader(b,p,n) {
    store64(b,p);store64(b+8,0);store64(b+16,n*8);store64(b+24,0);
    return n>0;
}
fn hevc_bits(b,k) {
    let i=load64(b+8);
    if k<0 || k>32 || i+k>load64(b+16) {return hevc_fail(b);}
    let end=i+k;let p=load64(b);let v=0;
    while i<end {
        let n=vid_min(end-i,8-(i&7));
        let byte=load8(p+(i>>3));
        v=(v<<n)|((byte>>(8-(i&7)-n))&((1<<n)-1));
        i=i+n;
    }
    store64(b+8,i);return v;
}
fn hevc_bit(b) {return hevc_bits(b,1);}
fn hevc_skip_bits(b,n) {
    let pos=load64(b+8)+n;
    if n<0 || pos>load64(b+16) {return hevc_fail(b);}
    store64(b+8,pos);return 1;
}
fn hevc_ue(b) {
    let k=0;
    while !hevc_bit(b) {
        k=k+1;
        if k>31 || hevc_error(b) {return hevc_fail(b);}
    }
    return (1<<k)-1+hevc_bits(b,k);
}
fn hevc_se(b) {
    let code=hevc_ue(b);
    if code&1 {return (code+1)>>1;}
    return -(code>>1);
}
fn hevc_align(b) {
    if !hevc_bit(b) {return 0;}
    return !hevc_bits(b,(-load64(b+8))&7) && !hevc_error(b);
}
fn hevc_trailing(b) {return hevc_align(b) && load64(b+8)==load64(b+16);}

// Short-term picture sets are stored as count and up to sixteen pairs
// (delta POC, used). Sort negative deltas nearest first, then positives.
fn hevc_rps_at(b,i) {return b+8192+272*i;}
fn hevc_rps_add(p,d,used) {
    let i=load64(p);
    if !d || i>=16 {return 0;}
    store64(p,i+1);
    while i {
        let prev=load64(p+16*i-8);
        if (d>0 && prev<d) || (d<0 && prev<0 && prev>d) {
            store64(p+16*i+8,d);store64(p+16*i+16,used);return 1;
        }
        store64(p+16*i+8,prev);store64(p+16*i+16,load64(p+16*i));
        i=i-1;
    }
    store64(p+8,d);store64(p+16,used);return 1;
}
fn hevc_read_rps(b,idx) {
    let p=hevc_rps_at(b,idx);store64(p,0);
    if idx && hevc_bit(b) {
        let ref=idx-1;
        if idx==load64(b+184) {ref=ref-hevc_ue(b);}
        if ref<0 {return 0;}
        let prev=hevc_rps_at(b,ref);
        let sign=hevc_bit(b);let shift=hevc_ue(b)+1;
        if shift>32768 {return 0;}if sign {shift=-shift;}
        let i=0;
        while i<=load64(prev) {
            let used=hevc_bit(b);
            if used || hevc_bit(b) {
                let d=shift;
                if i<load64(prev) {d=d+load64(prev+8+16*i);}
                if d && !hevc_rps_add(p,d,used) {return 0;}
            }
            i=i+1;
        }
    }else {
        let neg=hevc_ue(b);let pos=hevc_ue(b);
        if neg+pos>16 {return 0;}
        let delta=0;
        while neg {
            let diff=hevc_ue(b)+1;delta=delta-diff;
            if diff>32768 || !hevc_rps_add(p,delta,hevc_bit(b)) {return 0;}
            neg=neg-1;
        }
        delta=0;
        while pos {
            let diff=hevc_ue(b)+1;delta=delta+diff;
            if diff>32768 || !hevc_rps_add(p,delta,hevc_bit(b)) {return 0;}
            pos=pos-1;
        }
    }
    if hevc_error(b) || load64(p)>=load64(b+160) {return 0;}
    return p;
}
