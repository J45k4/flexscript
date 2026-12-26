// H.264 section 9.3 binary arithmetic encoder. Share the probability
// tables and state numbering with the decoder. A null output cursor
// runs the same range and state transitions for mode decisions.
import "avc_cabac.flex";

// 0..459 contexts, 464 range, 472 renormalization bits, 480 tables,
// 488 cursor, 496 first arithmetic byte, 504 limit, 512 low, 520 bins,
// 528 sticky failure, 536..1047 significant coefficient scratch.
fn avch_cab_init(c,tables,kind,qp,p,end) {
    let idc=0;if kind==1 {idc= -1;}
    avc_cab_contexts(c,idc,qp);
    store64(c+464,510);store64(c+472,0);store64(c+480,tables);
    store64(c+488,p);store64(c+496,p);store64(c+504,end);
    store64(c+512,0);store64(c+520,0);store64(c+528,0);
    return c;
}

// low/2^(9+bits) is the interval's lower endpoint after the emitted
// prefix. A later subdivision may carry through an arbitrary run of FF.
// The slice header and the bytes of a preceding PCM block are immutable.
fn avch_byte(c,v) {
    let p=load64(c+488);
    if p>=load64(c+504) {store64(c+528,1);return 0;}
    if v>=256 {
        let q=p;let start=load64(c+496);
        while q>start && load8(q-1)==255 {q=q-1;store8(q,0);}
        if q<=start {store64(c+528,1);return 0;}
        store8(q-1,load8(q-1)+1);
    }
    store8(p,v);store64(c+488,p+1);return 1;
}
fn avch_shift(c,low,n) {
    let bits=load64(c+472)+n;
    while bits>=8 {
        bits=bits-8;
        avch_byte(c,low>>(9+bits));
        low=low&((1<<(9+bits))-1);
    }
    store64(c+472,bits);store64(c+512,low);
    return 0;
}
fn avch_bin(c,ctx,v) {
    let state=load8(c+ctx);let s=state>>1;
    let r=load64(c+464);let tables=load64(c+480);
    let lps=load8(tables+4*s+((r>>6)&3));
    r=r-lps;let add=0;let output=load64(c+488);
    if output {store64(c+520,load64(c+520)+1);}
    if (v!=0)==(state&1) {
        if s<62 {store8(c+ctx,state+2);}
        if r>=256 {store64(c+464,r);return 0;}
    }else {
        add=r;r=lps;
        store8(c+ctx,2*load8(tables+256+s)+((state&1)^!s));
    }
    let n=8-word_high_bit(r);
    store64(c+464,r<<n);
    if output {avch_shift(c,(load64(c+512)+add)<<n,n);}
    else {store64(c+472,load64(c+472)+n);}
    return 0;
}

// A string of equiprobable bins has the same width as the original
// interval. The bits form one multiplier for the whole displacement.
fn avch_bypass(c,v,n) {
    if !load64(c+488) {store64(c+472,load64(c+472)+n);return 0;}
    store64(c+520,load64(c+520)+n);
    return avch_shift(c,(load64(c+512)<<n)+v*load64(c+464),n);
}
// Bypass Exp-Golomb suffix with k=0 for levels and k=3 for MVD.
fn avch_escape(c,v,k) {
    let x=v+(1<<k);let width=word_high_bit(x);
    let code=(((1<<(width-k))-1)<<(width+1))|(x-(1<<width));
    return avch_bypass(c,code,2*width-k+1);
}
fn avch_continue(c) {
    let r=load64(c+464)-2;let n=r<256;
    store64(c+464,r<<n);
    if load64(c+488) {
        store64(c+520,load64(c+520)+1);
        if n {avch_shift(c,load64(c+512)<<1,1);}
    }else {store64(c+472,load64(c+472)+n);}
    return 0;
}

// The terminating interval has width two. Pick its odd integer so
// the last of the decoder's nine lookahead bits is rbsp_stop_one_bit.
// Pad to a byte boundary. PCM restarts the registers but keeps contexts.
fn avch_terminate(c) {
    let low=load64(c+512)+load64(c+464)-2;
    let final=(low|1)<<(7-load64(c+472));
    store64(c+520,load64(c+520)+1);
    return avch_byte(c,final>>8) && avch_byte(c,final&255) && !load64(c+528);
}
fn avch_cab_pcm(c,samples) {
    if !avch_terminate(c) {return 0;}
    let p=load64(c+488);if p+384>load64(c+504) {return 0;}
    bytes_copy(p,samples,384);
    store64(c+488,p+384);store64(c+496,p+384);store64(c+512,0);
    store64(c+464,510);store64(c+472,0);
    return 1;
}
