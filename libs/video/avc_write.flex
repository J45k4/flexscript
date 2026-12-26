// Bitstream primitives for progressive Constrained Baseline AVC.
// All positions below are in the RBSP, before emulation prevention.
import "avc_residual.flex";
import "avc_syntax.flex";
import "common.flex";

// A writer occupies 4096 bytes. Offset 0 is the output base, 8 the bit
// cursor, 16 the bit limit, 24 pending bits and 32 the sticky error.
// Partial bytes stay in the low bits of the accumulator. This lets mode
// decisions roll back to a bit position without rereading the destination.
fn avce_start(w,p,capacity) {
    store64(w,p);store64(w+8,0);store64(w+16,capacity*8);
    store64(w+24,0);store64(w+32,0);return w;
}
fn avce_put(w,v,n) {
    let pos=load64(w+8);
    if n<0 || n>48 || pos+n>load64(w+16) {store64(w+32,1);return 0;}
    let s=(load64(w+24)<<n)|v;
    let p=load64(w)+(pos>>3);store64(w+8,pos+n);
    n=n+(pos&7);
    while n>=8 {n=n-8;store8(p,s>>n);p=p+1;}
    store64(w+24,s);return 1;
}
fn avce_ue(w,v) {
    return avce_put(w,v+1,1+2*word_high_bit(v+1));
}
fn avce_se(w,v) {
    if v>0 {return avce_ue(w,2*v-1);}
    return avce_ue(w,0-2*v);
}
fn avce_stop(w) {
    let n=8-(load64(w+8)&7);
    if load64(w+32) || !avce_put(w,1<<(n-1),n) {return 0;}
    return load64(w+8)>>3;
}
// The caller reserves 1 + ceil(3*n/2) bytes including the NAL header.
fn avce_nal(dst,header,src,n) {
    store8(dst,header);let p=dst+1;let i=0;let zeros=0;
    while i<n {
        let v=load8(src+i);i=i+1;
        if zeros==2 && v<4 {store8(p,3);p=p+1;zeros=0;}
        store8(p,v);p=p+1;
        if v {zeros=0;}else {zeros=zeros+1;}
    }
    return p-dst;
}

// Invert the decoder's normative VLC descriptions once per encoder.
// A 32-bit entry packs the number of bits above the low 16-bit code.
fn avce_reverse(dst,table) {
    let n=1;
    while load8(table)!=33 {
        let width=load8(table)-48;let i=0;
        while i<width {
            let v=load8(table+1+i)-48;
            if v>=0 {bytes_store32(dst+4*v,(n<<16)|i);}
            i=i+1;
        }
        n=n+1;table=table+1+width;
    }
    return 0;
}
fn avce_codes(w) {
    // 256..1343 coeff_token, 1344..2623 total_zeros, 2624..3135
    // run_before and 3136..3231 coded_block_pattern.
    avce_reverse(w+256,avc_token_codes(-1));
    avce_reverse(w+528,avc_token_codes(0));
    avce_reverse(w+800,avc_token_codes(2));
    avce_reverse(w+1072,avc_token_codes(4));
    let i=1;
    while i<16 {
        avce_reverse(w+1344+64*i,avc_zero_codes(i,16));
        if i<4 {avce_reverse(w+2368+64*i,avc_zero_codes(i,4));}
        if i<8 {avce_reverse(w+2624+64*i,avc_run_codes(i));}
        i=i+1;
    }
    i=0;
    while i<48 {
        store8(w+3136+load8(avc_cbp_codes(0)+i)-40,i);
        store8(w+3184+load8(avc_cbp_codes(1)+i)-40,i);i=i+1;
    }
    return 1;
}
fn avce_code(w,p) {
    let packed=bytes_load32(p);
    if !packed {store64(w+32,1);return 0;}
    return avce_put(w,packed&65535,packed>>16);
}
fn avce_token(w,nc,token) {
    if nc>=8 {
        if !token {return avce_put(w,3,6);}
        return avce_put(w,token-4,6);
    }
    let table=(nc>=0)+(nc>=2)+(nc>=4);
    return avce_code(w,w+256+272*table+4*token);
}
// The 14-zero prefix has four suffix bits only for suffixLength zero.
// A prefix above 15 requires a different profile. Return failure so a
// very high contrast block at low QP can be sent as I_PCM instead.
fn avce_level(w,code,suffix) {
    let prefix=code>>suffix;
    if prefix<14 || (suffix && prefix==14) {
        let one=1<<suffix;
        return avce_put(w,one|(code&(one-1)),prefix+suffix+1);
    }
    if !suffix && code<30 {return avce_put(w,16+code-14,19);}
    code=code-(15<<suffix)-15*!suffix;
    if code>4095 {return 0;}
    return avce_put(w,4096+code,28);
}
// Gather signed nonzero coefficients and positions in reverse scan
// order. max is 4 for chroma DC, 15 for AC only and 16 otherwise.
fn avce_residual(w,nc,max,block,total) {
    if !total {return avce_token(w,nc,0);}
    let i=max;let count=0;let levels=w+64;let pos=w+192;
    while count<total && i {
        i=i-1;let v=load64(avc_scan(block,max,i));
        if v {
            store64(levels+8*count,v);store8(pos+count,i);count=count+1;
        }
    }
    if count!=total {return 0;}
    let ones=0;let signs=0;
    while ones<3 && ones<total &&
          (load64(levels+8*ones)==1 || load64(levels+8*ones)== -1) {
        let v=load64(levels+8*ones);
        signs=2*signs+(v<0);ones=ones+1;
    }
    if !avce_token(w,nc,total*4+ones) {return 0;}
    if ones {avce_put(w,signs,ones);}
    let suffix=total>10 && ones<3;i=ones;
    while i<total {
        let v=load64(levels+8*i);let negative=v<0;
        if negative {v=0-v;}
        let code=2*v-2+negative;
        if i==ones && ones<3 {code=code-2;}
        if !avce_level(w,code,suffix) {return 0;}
        if !suffix {suffix=1;}
        if suffix<6 && v>(3<<(suffix-1)) {suffix=suffix+1;}
        i=i+1;
    }
    if total<max {
        let left=load8(pos)+1-total;
        let table=w+1344+64*total;if max==4 {table=table+1024;}
        avce_code(w,table+4*left);i=1;
        while left && i<total {
            let run=load8(pos+i-1)-load8(pos+i)-1;
            avce_code(w,w+2624+64*vid_min(left,7)+4*run);
            left=left-run;i=i+1;
        }
    }
    return !load64(w+32);
}
