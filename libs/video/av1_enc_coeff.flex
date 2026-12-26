// AV1 sections 5.11 and 8.3.2, square two-dimensional transforms.
// Levels are signalled in reverse scan order, then signs and Golomb
// extensions in forward scan order.
import "av1_enc_transform.flex";

fn av1e_eob(c,d,kind,ptype,eob) {
    let point=word_high_bit(eob-1)+1;
    if kind {av1e_symbol(c,d+AV1T_EOB_PT_64+128*ptype,7,point);}
    else {av1e_symbol(c,d+AV1T_EOB_PT_16+96*ptype,5,point);}
    if point>=2 {
        let shift=point-2;let extra=eob-1-(2<<shift);
        let cdf=d+AV1T_EOB_EXTRA+24*((kind*2+ptype)*9+shift);
        av1e_symbol(c,cdf,2,extra>>shift);
        av1e_literal(c,extra,shift);
    }
    return 1;
}
fn av1e_last_context(index,area) {
    return (index>0)+(index>(area>>3))+(index>(area>>2));
}
// A two-pixel zero border on the right and bottom permits the same
// five-neighbor sum at every raster position, including the corners.
fn av1e_base_context(p,pos,x,y) {
    if !pos {return 0;}
    let v=load8(p+1)+load8(p+10)+load8(p+11)+load8(p+2)+load8(p+20);
    let offset=21;
    if x+y==1 {offset=1;}
    else if x+y<=3 {offset=6;}
    return offset+vid_min(4,(v+1)>>1);
}
fn av1e_br_context(p,pos,x,y) {
    let v=load8(p+1)+load8(p+10)+load8(p+11);
    let offset=0;
    if pos {offset=7;if x>=2 || y>=2 {offset=14;}}
    return offset+vid_min(6,(v+1)>>1);
}
fn av1e_levels(c,d,t,kind,ptype,scan) {
    let k=kind*2+ptype;let log2=kind+2;let n=1<<log2;
    let base=d+AV1T_COEFF_BASE+1680*k;
    let br=d+AV1T_COEFF_BR+840*k;
    let last=load64(t)-1;let i=last;
    let buf=t+576;bytes_fill(buf,0,200);
    while i>=0 {
        let pos=load8(scan+i);let x=pos&(n-1);let y=pos>>log2;
        let p=buf+y*10+x;let mag=av1e_abs(load64(t+64+8*pos));
        let level=vid_min(mag,3);
        if i==last {
            let ctx=av1e_last_context(i,n*n);
            av1e_symbol(c,d+AV1T_COEFF_BASE_EOB+32*(4*k+ctx),3,level-1);
        }else {
            let ctx=av1e_base_context(p,pos,x,y);
            av1e_symbol(c,base+40*ctx,4,level);
        }
        store8(p,level);
        if level==3 {
            let cdf=br+40*av1e_br_context(p+100,pos,x,y);
            let remaining=mag-3;
            while remaining>=0 && level<15 {
                let v=vid_min(remaining,3);
                av1e_symbol(c,cdf,4,v);
                level=level+v;remaining=remaining-3;
            }
        }
        store8(p+100,level);
        i=i-1;
    }
    return 1;
}
fn av1e_sign(v) {
    if v&64 {return -1;}
    return (v>>7)&1;
}
fn av1e_signs(c,d,t,ptype,scan,top,left) {
    let i=0;
    while i<load64(t) {
        let coeff=load64(t+64+8*load8(scan+i));
        if coeff {
            if i {av1e_bit(c,coeff<0);}
            else {
                let sum=av1e_sign(top)+av1e_sign(left);
                let ctx=(sum<0)+2*(sum>0);
                av1e_symbol(c,d+AV1T_DC_SIGN+24*(3*ptype+ctx),2,coeff<0);
            }
            let v=av1e_abs(coeff)-14;
            if v>0 {av1e_literal(c,v,2*word_high_bit(v)+1);}
        }
        i=i+1;
    }
    return 1;
}
fn av1e_zero_ctx(kind,ptype,top,left) {
    if ptype {return 7+(top!=0)+(left!=0);}
    if kind {return 0;}
    top=top&63;left=left&63;
    if !top && !left {return 1;}
    if !top || !left {return 2+(top+left>3);}
    return 4+(top>3)+(left>3);
}
// One byte per 4x4 in each plane. A full-size transform has identical
// signs across each edge so a single sign from each is sufficient.
fn av1e_coeff(e,t,plane,x,y,inter) {
    let d=e+AV1E_CDF;let c=e+448;
    let ptype=plane!=0;let kind=!ptype && load64(e+80)!=0;
    let stride=load64(e+24)>>(2+ptype);
    let grid=load64(e+232);let rows=load64(e+32)>>2;
    if ptype {grid=grid+(3+plane)*stride*(rows>>1);}
    let location=grid+(y>>2)*stride+(x>>2);
    let top=0;let left=0;
    if y>(load64(e+200)>>ptype) {top=load8(location-stride);}
    if x>(load64(e+192)>>ptype) {left=load8(location-1);}
    let z=av1e_zero_ctx(kind,ptype,top,left);
    let eob=load64(t);
    av1e_symbol(c,d+AV1T_TXB_SKIP+24*(13*kind+z),2,!eob);
    if !eob {return 1;}
    if kind {
        // With the reduced transform set DCT_DCT is symbol 1 in both
        // the two-way inter and five-way intra sets.
        if inter {av1e_symbol(c,d+AV1T_INTER_TX_TYPE_SET3+24,2,1);}
        else {av1e_symbol(c,d+AV1T_INTRA_TX_TYPE_SET2+13*48,5,1);}
    }
    let scan=av1t_scan(d,kind+2);
    av1e_eob(c,d,kind,ptype,eob);
    av1e_levels(c,d,t,kind,ptype,scan);
    av1e_signs(c,d,t,ptype,scan,top,left);
    let value=load64(t+8);store8(location,value);
    if kind {
        store8(location+1,value);store8(location+stride,value);
        store8(location+stride+1,value);
    }
    return 1;
}
