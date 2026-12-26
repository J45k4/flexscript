// CABAC syntax elements shared with the CAVLC macroblock pipeline.
// Macroblock metadata (32 bytes): Y/C QP, intra, transform8, 24 counts,
// coded block pattern, DC flags, type flags, packed Cr QP and
// chroma prediction mode (low two bits).
// Type flags are skip (1), B_Direct (2) and Intra16x16 or PCM (4).
import "avc_cabac.flex";

// Use a common internal type range: -1 skip, 0..22 inter (P or B
// table as appropriate), 23 I_NxN, 24..47 I_16x16, 48 I_PCM.
fn avc_cab_intra_type(b,base,first,pure) {
    if !avc_cab_bin(b,first) {return 23;}
    if avc_cab_end(b) {return 48;}
    let code=12*avc_cab_bin(b,base);
    if avc_cab_bin(b,base+1) {
        code=code+4+4*avc_cab_bin(b,base+1+pure);
    }
    code=code+2*avc_cab_bin(b,base+2+pure);
    return 24+code+avc_cab_bin(b,base+2+2*pure);
}
fn avc_cab_type(b,kind,m,col,row,cols) {
    let a=0;let d=0;
    if col {a=load8(m-32+30);}
    if row {d=load8(m-32*cols+30);}
    if kind==1 {return avc_cab_intra_type(b,6,3+((a&4)!=0)+((d&4)!=0),1);}
    let ctx=11;if kind==3 {ctx=24;}
    if avc_cab_bin(b,ctx+(col && !(a&1))+(row && !(d&1))) {return -1;}
    if kind==2 {
        if avc_cab_bin(b,14) {return avc_cab_intra_type(b,18,17,0);}
        if avc_cab_bin(b,15) {return 2-avc_cab_bin(b,17);}
        return 3*avc_cab_bin(b,16);
    }
    if !avc_cab_bin(b,27+(col && !(a&2))+(row && !(d&2))) {return 0;}
    if !avc_cab_bin(b,30) {return 1+avc_cab_bin(b,32);}
    let code=avc_cab_bin(b,31);
    let i=0;
    while i<3 {code=2*code+avc_cab_bin(b,32);i=i+1;}
    if code<8 {return code+3;}
    if code==13 {return avc_cab_intra_type(b,33,32,0);}
    if code==14 {return 11;}
    if code==15 {return 22;}
    return code*2+avc_cab_bin(b,32)-4;
}
fn avc_transform_flag(b,m,col,row,cols) {
    if !load64(b+3880) {return avc_bit(b);}
    let ctx=399;
    if col {ctx=ctx+load8(m-32+3);}
    if row {ctx=ctx+load8(m-32*cols+3);}
    return avc_cab_bin(b,ctx);
}
fn avc_pred_mode(b,mode) {
    let rem=0;
    if load64(b+3880) {
        if avc_cab_bin(b,68) {return mode;}
        rem=avc_cab_bin(b,69);
        rem=rem+2*avc_cab_bin(b,69);
        rem=rem+4*avc_cab_bin(b,69);
    }else {
        if avc_bit(b) {return mode;}
        rem=avc_bits(b,3);
    }
    if rem>=mode {rem=rem+1;}return rem;
}
fn avc_chroma_mode(b,m,col,row,cols) {
    if !load64(b+3880) {return avc_ue(b);}
    let ctx=64;
    if col && (load8(m-32+31)&3) {ctx=ctx+1;}
    if row && (load8(m-32*cols+31)&3) {ctx=ctx+1;}
    if !avc_cab_bin(b,ctx) {return 0;}
    if !avc_cab_bin(b,67) {return 1;}
    return 2+avc_cab_bin(b,67);
}
fn avc_cbp_codes(intra) {
    // Table 9-4, each entry biased by 40 for printable ASCII.
    if intra {return "WG7(?CEF/356OSUV8+-24;=BDKMRT)*,09:<@.1>AHIJLPNQ";}
    return "(8)*,0H+-247W/356.1GKMRTIJLPOSUV9:<@;=BD?CEF>ANQ";
}
fn avc_cbp(b,m,col,row,cols,intra) {
    if !load64(b+3880) {
        let code=avc_ue(b);if code>47 {return avc_fail(b);}
        return load8(avc_cbp_codes(intra)+code)-40;
    }
    // Unavailable neighbours have all luma flags set and no chroma.
    let a=15;let d=15;
    if col {a=load8(m-32+28);}
    if row {d=load8(m-32*cols+28);}
    let cbp=avc_cab_bin(b,73+!(a&2)+2*!(d&4));
    cbp=cbp+2*avc_cab_bin(b,73+!(cbp&1)+2*!(d&8));
    cbp=cbp+4*avc_cab_bin(b,73+!(a&8)+2*!(cbp&1));
    cbp=cbp+8*avc_cab_bin(b,73+!(cbp&4)+2*!(cbp&2));
    if avc_cab_bin(b,77+(a>15)+2*(d>15)) {
        cbp=cbp+16+16*avc_cab_bin(b,81+(a>31)+2*(d>31));
    }
    return cbp;
}
fn avc_qp_delta(b) {
    if !load64(b+3880) {return avc_se(b);}
    if !avc_cab_bin(b,60+load64(b+4032)) {return 0;}
    let code=1;let ctx=62;
    while avc_cab_bin(b,ctx) {
        code=code+1;ctx=63;
        if code>52 {return avc_fail(b);}
    }
    if code&1 {return (code+1)>>1;}return 0-(code>>1);
}
