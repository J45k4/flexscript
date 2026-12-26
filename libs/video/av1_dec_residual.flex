// Scan entries pack (row, column) in two bytes of a word. Width and
// height are capped at 32 because the upper frequencies of 64-point
// transforms are omitted. Class 1 is column-major, class 2 row-major.
fn av1d_scan_slot(d,w,h,cls) {
    return d+131072+8*(16*cls+4*(word_high_bit(h)-2)+word_high_bit(w)-2);
}
fn av1d_scan_init(d,p,w,h) {
    let count=w*h;let k=0;
    store64(av1d_scan_slot(d,w,h,0),p);
    store64(av1d_scan_slot(d,w,h,1),p+count*8);
    store64(av1d_scan_slot(d,w,h,2),p+count*16);
    let sum=0;
    while sum<w+h-1 {
        let lo=av1d_max(0,sum-w+1);let hi=vid_min(sum,h-1);let j=lo;
        while j<=hi {
            let y=j;
            if w>h || (w==h && !(sum&1)) {y=lo+hi-j;}
            store64(p+8*k,256*y+sum-y);
            store64(p+8*(count+k),256*(k%h)+k/h);
            store64(p+8*(2*count+k),256*(k/w)+k%w);
            k=k+1;j=j+1;
        }
        sum=sum+1;
    }
    return p+24*count;
}
fn av1d_scans(d) {
    let p=d+131584;let h=4;
    while h<=32 {
        let w=4;
        while w<=32 {p=av1d_scan_init(d,p,w,h);w=w*2;}
        h=h*2;
    }
    return av1d_transform_init(d);
}
fn av1d_luma_type(d,b,small,large) {
    let q=load64(d+560);
    if load8(d+3840) {q=q+load64(av1d_feature(d));}
    if q<=0 || large>32 {return 0;}
    let sq=word_high_bit(small)-2;let reduced=load8(d+523);
    if load8(b+4) {
        if reduced || large==32 {return 9*(1-av1d_symbol(d,AV1T_INTER_TX_TYPE_SET3+24*sq,2));}
        if small==16 {
            let i=av1d_symbol(d,AV1T_INTER_TX_TYPE_SET2,12);
            return (0x876354210ba9>>(4*i))&15;
        }
        let i=av1d_symbol(d,AV1T_INTER_TX_TYPE_SET1+136*sq,16);
        return (0x876354210fedcba9>>(4*i))&15;
    }
    if large==32 {return 0;}
    let mode=load8(b+3);
    if load8(b+18) {mode=load8("01260"+load8(b+18)-1)-48;}
    if reduced || small==16 {
        let i=av1d_symbol(d,AV1T_INTRA_TX_TYPE_SET2+48*(sq*13+mode),5);
        return (0x21309>>(4*i))&15;
    }
    let i=av1d_symbol(d,AV1T_INTRA_TX_TYPE_SET1+64*(sq*13+mode),7);
    return (0x213ba09>>(4*i))&15;
}
fn av1d_tx_type(d,b,c,x,y,w,h) {
    let large=av1d_max(w,h);let small=vid_min(w,h);
    if av1d_block_lossless(d) || large>32 {return 0;}
    if !c {
        let type=av1d_luma_type(d,b,small,large);
        if type {
            let j=0;
            while j<h {
                let m=av1d_mi(d,x,y+j);let i=0;
                while i<w {store8(m+8,type);m=m+16;i=i+4;}
                j=j+4;
            }
        }
        return type;
    }
    if load8(b+4) {
        let mx=av1d_max(x*2,load64(b+40));let my=av1d_max(y*2,load64(b+48));
        let type=load8(av1d_mi(d,mx,my)+8);
        if load8(d+523) || large==32 {
            if type!=9 {return 0;}
        }else if small==16 && type>=12 {return 0;}
        return type;
    }
    if large==32 {return 0;}
    return load8("01203122131230"+load8(b+16))-48;
}
fn av1d_eob(d,size,ctx,ptype,cls) {
    let pos=AV1T_EOB_PT_16;let idx=ptype*2+(cls!=0);
    if size==1 {pos=AV1T_EOB_PT_32;}
    else if size==2 {pos=AV1T_EOB_PT_64;}
    else if size==3 {pos=AV1T_EOB_PT_128;}
    else if size==4 {pos=AV1T_EOB_PT_256;}
    else if size==5 {pos=AV1T_EOB_PT_512;idx=ptype;}
    else if size==6 {pos=AV1T_EOB_PT_1024;idx=ptype;}
    let pt=1+av1d_symbol(d,pos+8*idx*(size+6),size+5);
    if pt<=2 {return pt;}
    let n=pt-3;
    let extra=av1d_symbol(d,AV1T_EOB_EXTRA+24*((ctx*2+ptype)*9+n),2);
    return 1+(2<<n)+(extra<<n)+av1d_literal(d,n);
}
fn av1d_base_ctx(q,stride,x,y,w,h,cls) {
    if !cls && !(x|y) {return 0;}
    let mag=vid_min(3,load8(q+1))+vid_min(3,load8(q+stride));
    let offset=0;
    if !cls {
        mag=mag+vid_min(3,load8(q+stride+1))+vid_min(3,load8(q+2))+vid_min(3,load8(q+2*stride));
        if h>w && y<2 {offset=11;}
        else if w>h && x<2 {offset=16;}
        else if x+y==1 {offset=1;}
        else if x+y<4 {offset=6;}
        else {offset=21;}
    }else {
        let k=1;let i=x;if cls==2 {k=stride;i=y;}
        mag=mag+vid_min(3,load8(q+2*k))+vid_min(3,load8(q+3*k))+vid_min(3,load8(q+4*k));
        offset=26+5*vid_min(i,2);
    }
    return offset+vid_min(4,(mag+1)>>1);
}
fn av1d_br_ctx(q,stride,x,y,cls) {
    let third=stride+1;let near=x<2 && y<2;
    if cls==1 {third=2;near=!x;}else if cls==2 {third=2*stride;near=!y;}
    let mag=load8(q+1)+load8(q+stride)+load8(q+third);
    let ctx=vid_min(6,(mag+1)>>1);
    if !(x|y) {return ctx;}return ctx+7+7*(!near);
}
fn av1d_magnitudes(d,scan,eob,w,h,cls,ctx,ptype) {
    // The scan omits high frequencies on a 64-point axis, but
    // Coeff_Base_Ctx_Offset is indexed by the original transform shape.
    let tw=vid_min(32,w);let th=vid_min(32,h);
    let stride=tw+4;let levels=d+4096;
    bytes_fill(levels,0,stride*(th+4));
    let base=AV1T_COEFF_BASE+40*42*(2*ctx+ptype);
    let br=AV1T_COEFF_BR+40*21*(2*vid_min(ctx,3)+ptype);
    let i=eob-1;
    while i>=0 {
        let pos=load64(scan+8*i);let x=pos&255;let y=pos>>8;
        let q=levels+y*stride+x;let level=0;
        if i==eob-1 {
            let key=(i>0)+(i>tw*th/8)+(i>tw*th/4);
            level=1+av1d_symbol(d,AV1T_COEFF_BASE_EOB+32*((ctx*2+ptype)*4+key),3);
        }else {
            level=av1d_symbol(d,base+40*av1d_base_ctx(q,stride,x,y,w,h,cls),4);
        }
        if level==3 {
            let off=br+40*av1d_br_ctx(q,stride,x,y,cls);let more=3;
            while more==3 && level<15 {
                more=av1d_symbol(d,off,4);level=level+more;
            }
        }
        if av1d_error(d) {return 0;}
        store8(q,level);i=i-1;
    }
    return 1;
}
fn av1d_escape_level(d) {
    let k=0;
    while !av1d_bool(d,16384) {
        k=k+1;if k>=20 || av1d_error(d) {return av1d_fail(d);}
    }
    return 14+(1<<k)+av1d_literal(d,k);
}
// Return a packed edge context. Low 6 bits hold cumulative magnitude,
// the upper two bits distinguish negative DC, positive DC and zero.
fn av1d_dequant(d,c,scan,eob,w,h,signctx) {
    let p=d+8192;let stride=vid_min(w,32)+4;
    let shift=(w*h>256)+(w*h>1024);
    let dc=load64(d+704+c*16);let ac=load64(d+712+c*16);
    let total=0;let cat=0;let i=0;
    bytes_fill(p,0,w*h*8);
    while i<eob {
        let pos=load64(scan+8*i);let x=pos&255;let y=pos>>8;
        let level=load8(d+4096+y*stride+x);
        if level {
            let sign=0;let scale=ac;
            if i==0 {
                sign=av1d_symbol(d,AV1T_DC_SIGN+24*(3*(c!=0)+signctx),2);
                cat=128-64*sign;scale=dc;
            }else {sign=av1d_bool(d,16384);}
            if level==15 {level=av1d_escape_level(d)&1048575;}
            if av1d_error(d) {return 0;}
            total=total+level;
            let v=((level*scale)&16777215)>>shift;if sign {v=-v;}
            store64(p+8*(y*w+x),av1d_clamp16(v));
        }
        i=i+1;
    }
    return cat+vid_min(63,total);
}
fn av1d_skip_ctx(c,bw,bh,w,h,top,left) {
    if c {return 7+3*(bw*bh>w*h)+(top!=0)+(left!=0);}
    if bw==w && bh==h {return 0;}
    if !(top|left) {return 1;}
    if !top || !left {return 2+(av1d_max(top,left)>3);}
    return 4+(top>3)+(left>3);
}
fn av1d_coefficients(d,b,c,x,y,w,h) {
    let uv=c!=0;let above=av1d_above_ctx(d,c,x);let left=av1d_left_ctx(d,c,y);
    let bw=av1d_max(4,load8(b)>>uv);let bh=av1d_max(4,load8(b+1)>>uv);
    let top=0;let side=0;let sign=0;let i=0;
    let nx=vid_min(w,(av1d_cols(d)>>uv)-x)>>2;
    let ny=vid_min(h,(av1d_rows(d)>>uv)-y)>>2;
    while i<nx {
        let v=load8(above+i);sign=sign+(v>>7)-((v>>6)&1);
        top=av1d_max(top,v&63);i=i+1;
    }
    i=0;
    while i<ny {
        let v=load8(left+i);sign=sign+(v>>7)-((v>>6)&1);
        side=av1d_max(side,v&63);i=i+1;
    }
    let ctx=((word_high_bit(w)+word_high_bit(h)+1)>>1)-2;
    let zeroctx=av1d_skip_ctx(c,bw,bh,w,h,top,side);
    let edge=0;
    if !av1d_symbol(d,AV1T_TXB_SKIP+24*(ctx*13+zeroctx),2) {
        let type=av1d_tx_type(d,b,c,x,y,w,h);let cls=0;
        if type>=10 {cls=2-(type&1);}
        let tw=vid_min(32,w);let th=vid_min(32,h);let size=word_high_bit(tw*th)-4;
        let scan=load64(av1d_scan_slot(d,tw,th,cls));
        let eob=av1d_eob(d,size,ctx,uv,cls);
        if eob<=0 || eob>tw*th || av1d_error(d) ||
           !av1d_magnitudes(d,scan,eob,w,h,cls,ctx,uv) {return 0;}
        edge=av1d_dequant(d,c,scan,eob,w,h,(sign<0)+2*(sign>0));
        if av1d_error(d) || !av1d_inverse(d,av1d_dst(d,c,x,y),av1d_stride(d,c),w,h,type,eob) {return 0;}
    }
    bytes_fill(above,edge,w>>2);bytes_fill(left,edge,h>>2);
    return !av1d_error(d);
}
