// Frame-coded 4:2:0 residual_block_cabac. Coefficients stay in transform
// order for reconstruction. Only the significant levels need a stack.
import "avc_high_cabac.flex";
import "avc_cab_residual.flex";
import "avc_macroblock.flex";

fn avch_block(c,block,cat,inc,total) {
    if cat!=5 {avch_bin(c,85+4*cat+inc,total);}
    if !total {return cat!=5;}
    let max=16;let sig=105;let level=227;
    if cat==1 {max=15;sig=120;level=237;}
    if cat==2 {sig=134;level=247;}
    if cat==3 {max=4;sig=149;level=257;}
    if cat==4 {max=15;sig=152;level=266;}
    let last=sig+61;
    if cat==5 {max=64;sig=402;last=417;level=426;}
    let stack=c+536;let n=0;let i=0;
    while n<total && i<max {
        let p=0;let s=i;let t=i;
        if cat==5 {
            p=block+8*avc_scan8(i);
            if i<63 {s=avc_cab_sig8(i);t=avc_cab_last8(i);}
        }else {p=avc_scan(block,max,i);}
        let v=load64(p);
        // The very last scan position is inferred if no earlier
        // significant coefficient was marked as last.
        if i+1<max {avch_bin(c,sig+s,v);}
        if v {
            store64(stack+8*n,v);n=n+1;
            if i+1<max {avch_bin(c,last+t,n==total);}
        }
        i=i+1;
    }
    if n!=total {return 0;}
    let ones=0;let larger=0;
    while n {
        n=n-1;let v=load64(stack+8*n);let sign=v<0;
        if sign {v=0-v;}
        let first=0;if !larger {first=1+ones;}
        avch_bin(c,level+first,v>1);
        if v>1 {
            let ctx=level+5+larger;let k=2;
            while k<v && k<15 {avch_bin(c,ctx,1);k=k+1;}
            if v<15 {avch_bin(c,ctx,0);}
            else {avch_escape(c,v-15,0);}
            if larger<4 {larger=larger+1;}
        }else if ones<3 {ones=ones+1;}
        avch_bypass(c,sign,1);
    }
    return 1;
}
fn avch_coeff_block(c,coeff,m,col,row,cols,i,cat) {
    let block=coeff+128*i;let inc=0;let total=0;
    if cat!=5 {inc=avc_cab_cbf_inc(m,i,col,row,cols);}
    if i>=24 {
        let n=4;if i==24 {n=16;}
        total=avce_nonzero(block,n);
        if total {store8(m+29,load8(m+29)|(1<<(i-24)));}
    }else {total=load8(m+4+i);}
    return avch_block(c,block,cat,inc,total);
}
fn avch_coefficients(c,coeff,m,col,row,cols,cbp,i16,tr8) {
    let cat=2;let step=1;
    if i16 {
        if !avch_coeff_block(c,coeff,m,col,row,cols,24,0) {return 0;}
        cat=1;
    }else if tr8 {cat=5;step=4;}
    let i=0;
    while i<16 {
        if cbp&(1<<(i>>2)) {
            if !avch_coeff_block(c,coeff,m,col,row,cols,i,cat) {return 0;}
        }
        i=i+step;
    }
    if cbp&48 {
        if !avch_coeff_block(c,coeff,m,col,row,cols,25,3) ||
           !avch_coeff_block(c,coeff,m,col,row,cols,26,3) {return 0;}
    }
    if cbp&32 {
        while i<24 {
            if !avch_coeff_block(c,coeff,m,col,row,cols,i,4) {return 0;}
            i=i+1;
        }
    }
    return 1;
}
