// residual_coding for flat scaling matrices and explicit signs. Coefficients
// are signed words in raster order followed by one 16-bit significance mask
// per 4x4 group, also in raster order. Both scan levels use the decoder's
// maps, including the transposed last position for vertical scans.
import "hevc_enc_cabac.flex";

fn hevce_scan(lg,chroma,intra,mode) {
    if intra && lg+chroma<=3 {
        if mode>=6 && mode<=14 {return 2;}
        if mode>=22 && mode<=30 {return 1;}
    }
    return 0;
}
fn hevce_prefix(c,base,lg,chroma,coord) {
    let offset=3*(lg-2)+((lg-1)>>2);let shift=(lg+1)>>2;
    if chroma {offset=15;shift=lg-2;}
    let v=coord;
    if coord>=4 {
        let k=word_high_bit(coord);
        v=2*k+((coord>>(k-1))&1);
    }
    let i=0;
    while i<v {hevce_bin(c,base+offset+(i>>shift),1);i=i+1;}
    if i<2*lg-1 {hevce_bin(c,base+offset+(i>>shift),0);}
    return 0;
}
fn hevce_suffix(c,coord) {
    if coord<4 {return 1;}
    let n=word_high_bit(coord)-1;
    return hevce_bypass(c,coord&((1<<n)-1),n);
}
// Truncated Rice switches to EGk after three ones. The two forms share
// the same prefix-ones, separator-zero and low-bits layout.
fn hevce_remaining(c,v,rice) {
    let prefix=v>>rice;let bits=rice;
    if prefix>=3 {
        v=v-(2<<rice);bits=word_high_bit(v);prefix=bits-rice+3;
    }
    let code=(((1<<prefix)-1)<<(bits+1))|(v&((1<<bits)-1));
    return hevce_bypass(c,code,prefix+1+bits);
}
fn hevce_levels(c,levels,count,set,signs) {
    let first=-1;let ctx=1;let i=0;
    while i<count && i<8 {
        let gt=load64(levels+8*i)>1;
        hevce_bin(c,131+4*set+ctx,gt);
        if gt {
            if first<0 {first=i;}
            ctx=0;
        }else if ctx && ctx<3 {ctx=ctx+1;}
        i=i+1;
    }
    if first>=0 {hevce_bin(c,155+set,load64(levels+8*first)>2);}
    hevce_bypass(c,signs,count);
    let rice=0;i=0;
    while i<count {
        let v=load64(levels+8*i);let base=1;
        if i<8 {base=2+(i==first);}
        if v>=base {
            hevce_remaining(c,v-base,rice);
            if rice<4 && v>(3<<rice) {rice=rice+1;}
        }
        i=i+1;
    }
    return ctx;
}
fn hevce_group(c,scan,levels,q,mask,lg,chroma,directional,neighbors,group,last,start,prev) {
    let dc=89+27*chroma;let base=dc;
    let map="2110110010000000222211110000000021002100210021002222222222222222"+16*neighbors;
    if lg==2 {map="0145234566887788";}
    else if chroma {base=base+9+3*(lg>3);}
    else {
        base=base+21;
        if lg==3 {base=dc+9+6*directional;}
        if group {base=base+3;}
    }
    let signs=0;let count=0;let i=start;
    while i>=0 {
        let r=load8(scan+i);let present=(mask>>r)&1;
        // The last position and the sole remaining possible position of
        // a coded non-DC group have an inferred significance flag.
        if !(group==last && i==start) && !(group && !i && !count) {
            let ctx=base+load8(map+r)-48;
            if !group && !i {ctx=dc;}
            hevce_bin(c,ctx,present);
        }
        if present {
            let level=load64(q+8*(((r>>2)<<lg)+(r&3)));
            signs=2*signs+(level<0);
            store64(levels+8*count,hevc_abs(level));count=count+1;
        }
        i=i-1;
    }
    if !count {return prev;}
    let set=4*chroma+2*(!chroma && group!=0)+(prev==0);
    return hevce_levels(c,levels,count,set,signs);
}
// The caller signals a CBF only for nonempty blocks.
fn hevce_coeffs(c,p,q,lg,chroma,dir) {
    let side=1<<(lg-2);let masks=q+(8<<(2*lg));
    let groups=p+16896+384*(lg-2)+128*dir;
    let scan=p+16896+768+128*dir;
    let last=side*side-1;
    while last && !hevc_get16(masks+2*load8(groups+last)) {last=last-1;}
    let r=load8(groups+last);let mask=hevc_get16(masks+2*r);
    if !mask {return hevce_overflow(c);}
    let start=15;
    while !((mask>>load8(scan+start))&1) {start=start-1;}
    let pos=load8(scan+start);
    let x=4*(r&(side-1))+(pos&3);let y=4*(r>>(lg-2))+(pos>>2);
    if dir==2 {let swap=x;x=y;y=swap;}
    hevce_prefix(c,49,lg,chroma,x);hevce_prefix(c,67,lg,chroma,y);
    hevce_suffix(c,x);hevce_suffix(c,y);
    let ctx=1;let group=last;
    while group>=0 {
        r=load8(groups+group);
        let gx=r&(side-1);let gy=r>>(lg-2);
        let flags=masks+2*r;mask=hevc_get16(flags);
        let neighbors=0;
        if gx+1<side && hevc_get16(flags+2) {neighbors=1;}
        if gy+1<side && hevc_get16(flags+2*side) {neighbors=neighbors+2;}
        if group && group!=last {hevce_bin(c,85+2*chroma+(neighbors!=0),mask!=0);}
        if !group || mask {
            let block=q+32*((gy<<lg)+gx);
            ctx=hevce_group(c,scan,p+16448,block,mask,lg,chroma,dir!=0,neighbors,group,last,start,ctx);
        }
        group=group-1;start=15;
    }
    return !load64(c+56);
}
