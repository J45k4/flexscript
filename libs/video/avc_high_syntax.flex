// CABAC macroblock syntax, using the same type numbers as avc_mb:
// -1 skip, 0..22 inter, 23 I_NxN, 24..27 I_16x16 plus its prediction
// direction, 48 I_PCM. Intra16 carries the CBP in its type binarization.
import "avc_high_residual.flex";

fn avch_intra_type(c,base,first,pure,t,cbp) {
    avch_bin(c,first,t!=23);
    if t==23 || t==48 {return 1;} // I_PCM terminates before its samples
    avch_continue(c);
    avch_bin(c,base,cbp&15);avch_bin(c,base+1,cbp&48);
    if cbp&48 {avch_bin(c,base+1+pure,cbp&32);}
    avch_bin(c,base+2+pure,t&2);avch_bin(c,base+2+2*pure,t&1);
    return 1;
}
fn avch_type(c,kind,m,col,row,cols,t,cbp) {
    let a=0;let d=0;
    if col {a=load8(m-32+30);}
    if row {d=load8(m-32*cols+30);}
    if kind==1 {return avch_intra_type(c,6,3+((a&4)!=0)+((d&4)!=0),1,t,cbp);}
    let ctx=11;if kind==3 {ctx=24;}
    avch_bin(c,ctx+(col && !(a&1))+(row && !(d&1)),t<0);
    if t<0 {return 1;}
    if kind==2 {
        avch_bin(c,14,t>=23);
        if t>=23 {return avch_intra_type(c,18,17,0,t,cbp);}
        let split=t==1 || t==2;
        avch_bin(c,15,split);avch_bin(c,16+split,t==1 || t==3);
        return 1;
    }
    avch_bin(c,27+(col && !(a&2))+(row && !(d&2)),t!=0);
    if !t {return 1;}
    avch_bin(c,30,t>2);
    if t<=2 {avch_bin(c,32,t-1);return 1;}
    let code=t-3;
    if t==11 {code=14;}
    else if t==22 {code=15;}
    else if t>=23 {code=13;}
    else if t>=12 {code=(t+4)>>1;}
    avch_bin(c,31,code&8);avch_bin(c,32,code&4);
    avch_bin(c,32,code&2);avch_bin(c,32,code&1);
    if t>=23 {return avch_intra_type(c,33,32,0,t,cbp);}
    if code>=8 && code<=12 {avch_bin(c,32,t&1);}
    return 1;
}
fn avch_mvd(c,base,sum,v) {
    let sign=v<0;if sign {v=0-v;}
    avch_bin(c,base+(sum>=3)+(sum>32),v);
    if !v {return 0;}
    let i=1;
    while i<9 {
        avch_bin(c,base+vid_min(i+2,6),i<v);
        if i==v {return avch_bypass(c,sign,1);}
        i=i+1;
    }
    avch_escape(c,v-9,3);
    return avch_bypass(c,sign,1);
}
// One active reference per list. All subpartitions are 8x8, with
// independent list-use decisions for B_8x8. MVDs follow in list order.
fn avch_vectors(c,b,diffs,kind,col,row,cols,t) {
    if kind==3 && !t {return 1;}
    let x=4*col;let y=4*row;let mvs=load64(b+200);
    let w=4;let h=4;let i=0;
    if kind==2 {
        if t&1 {h=2;}if t>=2 {w=2;}
        if t==3 {while i<4 {avch_bin(c,21,1);i=i+1;}}
    }else if t==22 {
        w=2;h=2;
        while i<4 {
            let p=avc_mv_cell(mvs,x+2*(i&1),y+(i&2),cols);
            let mode=((load64(p)&63)!=0)+2*((load64(p+12)&63)!=0);
            avch_bin(c,36,1);avch_bin(c,37,mode==3);
            if mode==3 {avch_bin(c,38,0);avch_bin(c,39,0);avch_bin(c,39,0);}
            else {avch_bin(c,39,mode==2);}
            i=i+1;
        }
    }else if t>=4 {if t&1 {w=2;}else {h=2;}}
    let list=0;
    while list<kind-1 {
        i=0;
        while i<16/(w*h) {
            let px=x+((i*w)&3);let py=y+((i*w)>>2)*h;
            if avc_mv_ref(avc_mv_cell(mvs,px,py,cols),list)>=0 {
                let a=avc_mv_word(avc_mv_neighbour(b,px-1,py,cols),list);
                let d=avc_mv_word(avc_mv_neighbour(b,px,py-1,cols),list);
                let delta=diffs+list*64+i*16;
                avch_mvd(c,40,((a>>48)&255)+((d>>48)&255),load64(delta));
                avch_mvd(c,47,((a>>56)&255)+((d>>56)&255),load64(delta+8));
            }
            i=i+1;
        }
        list=list+1;
    }
    return 1;
}
fn avch_transform_flag(c,m,col,row,cols) {
    let ctx=399;
    if col {ctx=ctx+load8(m-32+3);}
    if row {ctx=ctx+load8(m-32*cols+3);}
    return avch_bin(c,ctx,load8(m+3));
}
fn avch_intra_modes(c,m,p,col,row,cols,i16) {
    if !i16 {
        avch_transform_flag(c,m,col,row,cols);
        let i=0;let step=1+3*load8(m+3);
        while i<16 {
            let mode=load8(p+i);let pred=avce_predicted_mode(p,i,col,row,cols);
            avch_bin(c,68,mode==pred);
            if mode!=pred {
                let rem=mode-(mode>pred);
                avch_bin(c,69,rem&1);avch_bin(c,69,rem&2);avch_bin(c,69,rem&4);
            }
            i=i+step;
        }
    }
    let ctx=64;let chroma=load8(m+31)&3;
    if col && (load8(m-32+31)&3) {ctx=ctx+1;}
    if row && (load8(m-32*cols+31)&3) {ctx=ctx+1;}
    avch_bin(c,ctx,chroma);
    if chroma {avch_bin(c,67,chroma>1);}
    if chroma>1 {avch_bin(c,67,chroma>2);}
    return 1;
}
fn avch_cbp(c,m,col,row,cols,cbp) {
    let a=15;let d=15;
    if col {a=load8(m-32+28);}
    if row {d=load8(m-32*cols+28);}
    avch_bin(c,73+!(a&2)+2*!(d&4),cbp&1);
    avch_bin(c,73+!(cbp&1)+2*!(d&8),cbp&2);
    avch_bin(c,73+!(a&8)+2*!(cbp&1),cbp&4);
    avch_bin(c,73+!(cbp&4)+2*!(cbp&2),cbp&8);
    avch_bin(c,77+(a>15)+2*(d>15),cbp&48);
    if cbp&48 {avch_bin(c,81+(a>31)+2*(d>31),cbp&32);}
    return 1;
}
fn avch_syntax(c,b,m,p,col,row,cols,kind,t,diffs,coeff) {
    let cbp=load8(m+28);let intra=t>=23;let i16=t>=24;
    avch_type(c,kind,m,col,row,cols,t,cbp);
    if t<0 || t==48 {return 1;}
    if intra {avch_intra_modes(c,m,p,col,row,cols,i16);}
    else {avch_vectors(c,b,diffs,kind,col,row,cols,t);}
    if !i16 {
        avch_cbp(c,m,col,row,cols,cbp);
        if !intra && (cbp&15) {avch_transform_flag(c,m,col,row,cols);}
    }
    if !cbp && !i16 {return 1;}
    avch_bin(c,60,0); // whole-picture QP, including after PCM
    return avch_coefficients(c,coeff,m,col,row,cols,cbp,i16,load8(m+3));
}
