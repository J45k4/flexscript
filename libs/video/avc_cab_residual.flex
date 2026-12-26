// H.264 residual_block_cabac for progressive 8-bit 4:2:0 pictures.
import "../../lib/bytes.flex";
import "avc_cabac.flex";
import "avc_8x8.flex";
import "avc_residual.flex";

// coded_block_flag uses the left and upper transform blocks. Missing
// neighbours take the current macroblock's intra flag. PCM and coded
// 8x8 neighbours already have nonzero counts in each covered 4x4 slot.
fn avc_cab_cbf_inc(m,i,col,row,cols) {
    let a=load8(m+2);let d=a;
    if i>=24 {
        let mask=1<<(i-24);
        if col {a=load8(m-32+29)&mask;}
        if row {d=load8(m-32*cols+29)&mask;}
    }else {
        // Luma indices interleave the x and y bits, so crossing an
        // internal 8x8 edge steps back 3 horizontally or 6 vertically.
        let p=m+4+i;let edge=1;if i<16 {edge=5;}
        if i&1 {a=load8(p-1);}
        else if i<16 && (i&4) {a=load8(p-3);}
        else if col {a=load8(p-32+edge);}
        if i&2 {d=load8(p-2);}
        else if i<16 && (i&8) {d=load8(p-6);}
        else if row {d=load8(p-32*cols+2*edge);}
    }
    return (a!=0)+2*(d!=0);
}

// Fourteen regular one bins introduce an order-0 Exp-Golomb suffix.
// Magnitude is 14 + (1 << k) + suffix. A prefix longer than 14 ones
// already exceeds the signed 16-bit level range for 8-bit pictures.
fn avc_cab_level_escape(b) {
    let k=0;
    while avc_cab_bypass(b) {
        k=k+1;
        if k>14 || avc_error(b) {return avc_fail(b);}
    }
    let x=1;
    while k {x=2*x+avc_cab_bypass(b);k=k-1;}
    return 14+x;
}

// Table 9-43, frame 8x8 context increments shared by both directions.
fn avc_cab_sig8(i) {
    return load8("0123455443344455444433677789:98776;<=;6789>:986;<=;69>:9;<=;>:<"+i)-48;
}
fn avc_cab_last8(i) {
    return load8("011111111111111122222222222222223333333344444444555566667777888"+i)-48;
}

// Tables 9-34, 9-40 and 9-42. Categories 0..5 are Intra16 DC, Intra16 AC,
// luma 4x4, chroma DC, chroma AC and luma 8x8. The 8x8 coded flag is
// inferred from the coded block pattern.
fn avc_cab_block(b,dst,cat,inc) {
    if cat!=5 && !avc_cab_bin(b,85+4*cat+inc) {return 0;}
    let max=16;let sig=105;let level=227;
    if cat==1 {max=15;sig=120;level=237;}
    if cat==2 {sig=134;level=247;}
    if cat==3 {max=4;sig=149;level=257;}
    if cat==4 {max=15;sig=152;level=266;}
    let last=sig+61;
    if cat==5 {max=64;sig=402;last=417;level=426;}

    // Keep at most 64 significant scan indices. If no last flag was set,
    // the final position is significant without consuming another bin.
    let scan=b+5000;let n=0;let i=0;let done=0;
    while i<max-1 && !done {
        let s=i;let t=i;
        if cat==5 {s=avc_cab_sig8(i);t=avc_cab_last8(i);}
        if avc_cab_bin(b,sig+s) {
            store8(scan+n,i);n=n+1;
            done=avc_cab_bin(b,last+t);
        }
        if avc_error(b) {return 0;}
        i=i+1;
    }
    if !done {store8(scan+n,i);n=n+1;}

    // Read levels backwards. The first bin distinguishes magnitude one.
    // Later bins share a context selected by preceding larger magnitudes.
    let ones=0;let larger=0;i=n;
    while i {
        i=i-1;
        let first=0;if !larger {first=1+ones;}
        let v=1;
        if avc_cab_bin(b,level+first) {
            v=2;
            while v<15 && avc_cab_bin(b,level+5+larger) {v=v+1;}
            if v==15 {v=avc_cab_level_escape(b);}
            if larger<4 {larger=larger+1;}
        }else if ones<3 {ones=ones+1;}
        if avc_cab_bypass(b) {v=0-v;}
        if avc_error(b) || v< -32768 || v>32767 {return avc_fail(b);}
        let pos=load8(scan+i);
        if cat==5 {store64(dst+8*avc_scan8(pos),v);}
        else {store64(avc_scan(dst,max,pos),v);}
    }
    return n;
}

fn avc_cab_coeff_block(b,m,col,row,cols,i,cat) {
    let inc=0;
    if cat!=5 {inc=avc_cab_cbf_inc(m,i,col,row,cols);}
    let n=avc_cab_block(b,b+256+128*i,cat,inc);
    if avc_error(b) {return 0;}
    if i>=24 {
        if n {store8(m+29,load8(m+29)|(1<<(i-24)));}
    }else if cat==5 {bytes_fill(m+4+i,n,4);}
    else {store8(m+4+i,n);}
    return 1;
}

fn avc_cab_coefficients(b,m,col,row,cols,cbp,i16,tr8) {
    bytes_fill(b+256,0,27*128);
    bytes_fill(m+4,0,24);store8(m+29,0);
    if avc_error(b) || cbp<0 || cbp>47 || (i16 && tr8) ||
       col<0 || col>=cols || row<0 {return avc_fail(b);}
    let cat=2;let step=1;
    if i16 {
        if !avc_cab_coeff_block(b,m,col,row,cols,24,0) {return 0;}
        cat=1;
    }else if tr8 {cat=5;step=4;}
    let i=0;
    while i<16 {
        if (cbp&(1<<(i>>2))) && !avc_cab_coeff_block(b,m,col,row,cols,i,cat) {return 0;}
        i=i+step;
    }
    if cbp&48 {
        if !avc_cab_coeff_block(b,m,col,row,cols,25,3) ||
           !avc_cab_coeff_block(b,m,col,row,cols,26,3) {return 0;}
    }
    if cbp&32 {
        while i<24 {
            if !avc_cab_coeff_block(b,m,col,row,cols,i,4) {return 0;}
            i=i+1;
        }
    }
    return 1;
}
