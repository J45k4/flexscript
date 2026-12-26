// H.265 7.3.8.6, 7.3.8.9 and 8.5.3. Main / Main 10, short-term references.
import "hevc_state.flex";
import "hevc_residual.flex";

// Local candidates keep the same signed MV components as the DPB motion
// record, but replace its low 32-bit POC with ref_idx + 1 (zero = unused).
// Equal POCs need not mean equal indices or equal prediction weights.
fn hevc_ip_pack(idx,x,y) {return (idx+1)|((x&65535)<<32)|(y<<48);}
fn hevc_ip_index(v) {return (v&0xffffffff)-1;}
fn hevc_ip_x(v) {return (v<<16)>>48;}
fn hevc_ip_y(v) {return v>>48;}
fn hevc_ip_poc(v) {return (v<<32)>>32;}
fn hevc_ip_field(b,list,v) {
    if !v {return 2147483647;}
    let poc=hevc_ref_poc(b,list,hevc_ip_index(v));
    return (v&0xffffffff00000000)|(poc&0xffffffff);
}
fn hevc_ip_available(p) {
    if p && (bytes_load32(p)!=2147483647 || bytes_load32(p+8)!=2147483647) {return p;}
    return 0;
}

// Scale a spatial or collocated vector by the ratio of POC distances.
// The signed rounding rule makes exact half-way components round toward zero.
fn hevc_ip_scale_component(v) {
    return hevc_clip((v+127+(v<0))>>8,-32768,32767);
}
fn hevc_ip_scale(v,idx,td,tb) {
    if td==tb {return (v&0xffffffff00000000)|(idx+1);}
    if !td {return 0;}
    td=hevc_clip(td,-128,127);tb=hevc_clip(tb,-128,127);
    let d=td;if d<0 {d=0-d;}
    let tx=(16384+(d>>1))/td;
    let scale=hevc_clip((tb*tx+32)>>6,-4096,4095);
    return hevc_ip_pack(idx,hevc_ip_scale_component(hevc_ip_x(v)*scale),
                           hevc_ip_scale_component(hevc_ip_y(v)*scale));
}
fn hevc_ip_no_backward(b) {
    let list=0;
    while list<2-hevc_slice_type(b) {
        let i=0;
        while i<hevc_refs(b,list) {
            if hevc_ref_poc(b,list,i)>hevc_poc(b) {return 0;}
            i=i+1;
        }
        list=list+1;
    }
    return 1;
}
fn hevc_ip_temporal(b,x,y,w,h,list,idx) {
    if !hevc_temporal(b) {return 0;}
    let cl=hevc_col_list(b);let ci=hevc_col_index(b);
    let ctb=hevc_ctb_log(b);let p=0;
    // C0 must still be in this CTB row. Both C0 and the fallback C1
    // address the collocated motion map on a 16-sample grid.
    if (y>>ctb)==((y+h)>>ctb) && x+w<hevc_width(b) && y+h<hevc_height(b) {
        p=hevc_ip_available(hevc_ref_mv(b,cl,ci,(x+w)&-16,(y+h)&-16));
    }
    if !p {
        p=hevc_ip_available(hevc_ref_mv(b,cl,ci,(x+(w>>1))&-16,(y+(h>>1))&-16));
    }
    if !p {return 0;}
    let v=load64(p);
    if hevc_ip_poc(v)==2147483647 {
        v=load64(p+8);
    }else if bytes_load32(p+8)!=2147483647 {
        let dir=1-cl;
        if hevc_ip_no_backward(b) {dir=list;}
        v=load64(p+8*dir);
    }
    return hevc_ip_scale(v,idx,hevc_ref_poc(b,cl,ci)-hevc_ip_poc(v),
                              hevc_poc(b)-hevc_ref_poc(b,list,idx));
}

// 8.5.3.2.7. Within each neighbour prefer the requested list. Search all
// neighbours for an exact reference match before allowing distance scaling.
fn hevc_ip_match(p,list,idx,poc) {
    if !p {return 0;}
    let v=load64(p+8*list);
    if hevc_ip_poc(v)!=poc {v=load64(p+8*(1-list));}
    if hevc_ip_poc(v)!=poc {return 0;}
    return (v&0xffffffff00000000)|(idx+1);
}
fn hevc_ip_scaled(b,p,list,idx,poc) {
    if !p {return 0;}
    let v=load64(p+8*list);
    if hevc_ip_poc(v)==2147483647 {v=load64(p+8*(1-list));}
    return hevc_ip_scale(v,idx,hevc_poc(b)-hevc_ip_poc(v),hevc_poc(b)-poc);
}
fn hevc_ip_amvp(b,x,y,w,h,list,idx,which) {
    // The map is written in decoding order. Intra blocks and future PUs
    // (including the lower-left PU when processing NxN's second PU) are empty.
    let a0=hevc_ip_available(hevc_mv(b,x-1,y+h));
    let a1=hevc_ip_available(hevc_mv(b,x-1,y+h-1));
    let poc=hevc_ref_poc(b,list,idx);
    let a=hevc_ip_match(a0,list,idx,poc);
    if !a {a=hevc_ip_match(a1,list,idx,poc);}
    if !a && a0 {a=hevc_ip_scaled(b,a0,list,idx,poc);}
    if !a && a1 {a=hevc_ip_scaled(b,a1,list,idx,poc);}
    if a && !which {return a;}
    let b0=hevc_ip_available(hevc_mv(b,x+w,y-1));
    let b1=hevc_ip_available(hevc_mv(b,x+w-1,y-1));
    let b2=hevc_ip_available(hevc_mv(b,x-1,y-1));
    let top=hevc_ip_match(b0,list,idx,poc);
    if !top {top=hevc_ip_match(b1,list,idx,poc);}
    if !top {top=hevc_ip_match(b2,list,idx,poc);}
    if !a0 && !a1 {
        // Without any inter neighbour to the left, the upper neighbours
        // supply both the exact and the distance-scaled candidates.
        a=top;
        if !b0 {b0=b1;}if !b0 {b0=b2;}
        top=hevc_ip_scaled(b,b0,list,idx,poc);
    }
    if !a {a=top;top=0;}
    if a && !which {return a;}
    if a && top && a!=top {return top;}
    if which==(a!=0) {return hevc_ip_temporal(b,x,y,w,h,list,idx);}
    return 0;
}

// 8.5.3.2.3. Within a parallel merge region spatial candidates are disabled.
fn hevc_ip_neighbor(b,q,x,y,u,v) {
    let k=hevc_merge_log(b);
    if (x>>k)==(u>>k) && (y>>k)==(v>>k) {return 0;}
    let p=hevc_ip_available(hevc_mv(b,u,v));if !p {return 0;}
    let m=hevc_meta(b,u,v);
    let a=load8(m+6);let d=load8(m+7);
    if a {a=a|(load64(p)&0xffffffff00000000);}
    if d {d=d|(load64(p+8)&0xffffffff00000000);}
    store64(q,a);store64(q+8,d);
    return q;
}
fn hevc_ip_same(p,q) {
    return q && load64(p)==load64(q) && load64(p+8)==load64(q+8);
}
fn hevc_ip_add(s,n,p,a,d) {
    if !p || hevc_ip_same(p,a) || hevc_ip_same(p,d) {return n;}
    store64(s+16*n,load64(p));store64(s+16*n+8,load64(p+8));
    return n+1;
}
fn hevc_ip_merge(b,x,y,w,h,lg,part,k,idx) {
    let s=hevc_inter_scratch(b);
    if hevc_merge_log(b)>2 && lg==3 {
        x=x&-8;y=y&-8;w=8;h=8;k=0;
    }
    // Keep the unpruned A1 and B1: later comparisons use availability,
    // even when an identical candidate was omitted from the list.
    let a1=0;let b1=0;let q=s+112;
    if k!=1 || (part!=2 && part!=6 && part!=7) {
        a1=hevc_ip_neighbor(b,s+80,x,y,x-1,y+h-1);
    }
    let n=hevc_ip_add(s,0,a1,0,0);
    if idx<n {return s;}
    if k!=1 || (part!=1 && part!=4 && part!=5) {
        b1=hevc_ip_neighbor(b,s+96,x,y,x+w-1,y-1);
    }
    n=hevc_ip_add(s,n,b1,a1,0);
    n=hevc_ip_add(s,n,hevc_ip_neighbor(b,q,x,y,x+w,y-1),b1,0);
    n=hevc_ip_add(s,n,hevc_ip_neighbor(b,q,x,y,x-1,y+h),a1,0);
    if n<4 {n=hevc_ip_add(s,n,hevc_ip_neighbor(b,q,x,y,x-1,y-1),a1,b1);}
    if idx<n {return s+16*idx;}
    let bi=hevc_slice_type(b)==0;
    if hevc_temporal(b) {
        let a=hevc_ip_temporal(b,x,y,w,h,0,0);let d=0;
        if bi {d=hevc_ip_temporal(b,x,y,w,h,1,0);}
        if a || d {
            store64(s+16*n,a);store64(s+16*n+8,d);n=n+1;
            if idx<n {return s+16*idx;}
        }
    }
    // Table 8-7 pairs only original candidates. Identical predictions
    // across L0 and L1 are tested by POC, not by their list positions.
    let refs=hevc_refs(b,0);
    if bi {
        let order0="010212031323";let order1="102021303132";
        let i=0;let limit=n*(n-1);
        while i<limit {
            let a=load64(s+16*(load8(order0+i)-48));
            let d=load64(s+16*(load8(order1+i)-48)+8);
            if a && d && hevc_ip_field(b,0,a)!=hevc_ip_field(b,1,d) {
                if n==idx {store64(q,a);store64(q+8,d);return q;}
                n=n+1;
            }
            i=i+1;
        }
        if hevc_refs(b,1)<refs {refs=hevc_refs(b,1);}
    }
    let zero=idx-n;if zero>=refs {zero=0;}
    store64(q,zero+1);store64(q+8,(zero+1)*bi);
    return q;
}

// Truncated unary merge_idx (one coded bin) and ref_idx (two coded bins).
fn hevc_ip_unary(b,count,ctx,coded) {
    let i=0;
    while i+1<count {
        if i<coded {
            if !hevc_bin(b,ctx+i) {return i;}
        }else if !hevc_bypass(b) {return i;}
        i=i+1;
    }
    return i;
}
fn hevc_ip_difference(b,level) {
    if !level {return 0;}
    if level==2 {
        // abs_mvd_minus2 is EG1. Adding two cancels its codeword bias.
        let k=1;
        while hevc_bypass(b) {
            if k>=15 {return hevc_fail(b);}
            k=k+1;
        }
        level=(1<<k)+hevc_bypass_n(b,k);
    }
    if hevc_bypass(b) {level=0-level;}
    if level< -32768 || level>32767 {return hevc_fail(b);}
    return level;
}
fn hevc_ip_explicit(b,x,y,w,h,list,bi) {
    let idx=hevc_ip_unary(b,hevc_refs(b,list),27+2*list,2);
    let dx=0;let dy=0;
    if !list || !bi || !hevc_l1_zero(b) {
        // Flags for both components precede either component's suffix.
        dx=hevc_bin(b,31);dy=hevc_bin(b,31);
        if dx {dx=dx+hevc_bin(b,33);}
        if dy {dy=dy+hevc_bin(b,33);}
        dx=hevc_ip_difference(b,dx);dy=hevc_ip_difference(b,dy);
    }
    let flag=hevc_bin(b,35);
    if hevc_error(b) {return 0;}
    let pred=hevc_ip_amvp(b,x,y,w,h,list,idx,flag);
    // Packing wraps each final component modulo 2^16 independently.
    return hevc_ip_pack(idx,hevc_ip_x(pred)+dx,hevc_ip_y(pred)+dy);
}

// 8.5.3.3.3. Expand a reference row into signed words. In the interior
// read four 16-bit lanes at a time without reading past the right edge.
fn hevc_ip_unpack(out,row,x,width,n,shift) {
    if x<0 || x+n>width {
        while n {
            let p=row+2*hevc_clip(x,0,width-1);
            store64(out,hevc_get16(p)<<shift);
            out=out+8;x=x+1;n=n-1;
        }
        return 0;
    }
    row=row+2*x;
    while n>=4 {
        let v=load64(row);
        store64(out,(v&65535)<<shift);
        store64(out+8,((v>>16)&65535)<<shift);
        store64(out+16,((v>>32)&65535)<<shift);
        store64(out+24,((v>>48)&65535)<<shift);
        out=out+32;row=row+8;n=n-4;
    }
    while n {
        store64(out,hevc_get16(row)<<shift);
        out=out+8;row=row+2;n=n-1;
    }
    return 0;
}

// p points to the integer sample, d advances one tap. Reverse the taps
// beyond half phase. There is no rounding or clipping between passes.
fn hevc_ip_filter(out,p,n,d,c,f,shift) {
    if c {
        if f>4 {f=8-f;p=p+d;d=0-d;}
        let a=-2;let b=58;let e=10;let g=-2;
        if f==2 {a=-4;b=54;e=16;}
        if f==3 {a=-6;b=46;e=28;g=-4;}
        if f==4 {a=-4;b=36;e=36;g=-4;}
        while n {
            let v=a*load64(p-d)+b*load64(p)+e*load64(p+d)+g*load64(p+2*d);
            store64(out,v>>shift);p=p+8;out=out+8;n=n-1;
        }
    }else if f==2 {
        while n {
            let v=40*(load64(p)+load64(p+d))-11*(load64(p-d)+load64(p+2*d))+
                   4*(load64(p-2*d)+load64(p+3*d))-load64(p-3*d)-load64(p+4*d);
            store64(out,v>>shift);p=p+8;out=out+8;n=n-1;
        }
    }else {
        if f==3 {p=p+d;d=0-d;}
        while n {
            let v=58*load64(p)+17*load64(p+d)-10*load64(p-d)-5*load64(p+2*d)+
                  4*load64(p-2*d)+load64(p+3*d)-load64(p-3*d);
            store64(out,v>>shift);p=p+8;out=out+8;n=n-1;
        }
    }
    return 0;
}
fn hevc_ip_interpolate(b,out,tmp,src,c,x,y,w,h,v) {
    let k=2+(c!=0);let mask=(1<<k)-1;
    let dx=hevc_ip_x(v);let dy=hevc_ip_y(v);
    x=x+(dx>>k);y=y+(dy>>k);
    let fx=dx&mask;let fy=dy&mask;
    let width=hevc_width(b)>>(c!=0);let height=hevc_height(b)>>(c!=0);
    let stride=2*hevc_stride(b,c);let shift=hevc_depth(b)-8;
    let pad=3;if c {pad=1;}
    let rows=h;let dst=out;
    if fy {rows=h+2*pad+1;y=y-pad;dst=tmp;}
    let line=tmp+64*71*8;
    while rows {
        let row=src+stride*hevc_clip(y,0,height-1);
        if fx {
            hevc_ip_unpack(line,row,x-pad,width,w+2*pad+1,0);
            hevc_ip_filter(dst,line+8*pad,w,8,c,fx,shift);
        }else {
            hevc_ip_unpack(dst,row,x,width,w,6-shift);
        }
        dst=dst+8*w;rows=rows-1;y=y+1;
    }
    if fy {hevc_ip_filter(out,tmp+8*w*pad,w*h,8*w,c,fy,6);}
    return 0;
}

// 8.5.3.3.4. Use the same blend for default and explicit weights.
// The two 64x64 predictors and a 64x71 intermediate plus one extended
// source row occupy less than 101 KiB, after the 256-byte candidate area.
fn hevc_ip_predict(b,c,x,y,w,h,a,d) {
    let list=0;
    if !a {list=1;a=d;d=0;}
    let ia=hevc_ip_index(a);let id=hevc_ip_index(d);
    let src=hevc_ref_dst(b,list,ia,c,0,0);
    let dst=hevc_dst(b,c,x,y);let stride=2*hevc_stride(b,c);
    let denom=0;let wa=1;let wd=1;let offset=0;
    if hevc_weighted(b) {
        denom=hevc_denom(b,c);wa=hevc_weight(b,list,ia,c);
        offset=hevc_offset(b,list,ia,c);
        if d {
            wd=hevc_weight(b,1,id,c);
            offset=offset+hevc_offset(b,1,id,c);
        }
    }
    if !d && !offset && wa==(1<<denom) {
        let k=2+(c!=0);let dx=hevc_ip_x(a);let dy=hevc_ip_y(a);
        let sx=x+(dx>>k);let sy=y+(dy>>k);
        if !((dx|dy)&((1<<k)-1)) && sx>=0 && sy>=0 &&
           sx+w<=(hevc_width(b)>>(c!=0)) && sy+h<=(hevc_height(b)>>(c!=0)) {
            src=src+stride*sy+2*sx;
            while h {
                bytes_copy(dst,src,2*w);
                src=src+stride;dst=dst+stride;h=h-1;
            }
            return 0;
        }
    }
    let first=hevc_inter_scratch(b)+256;let second=first+32768;let tmp=second+32768;
    hevc_ip_interpolate(b,first,tmp,src,c,x,y,w,h,a);
    let shift=14-hevc_depth(b)+denom;let limit=(1<<hevc_depth(b))-1;
    if d {
        hevc_ip_interpolate(b,second,tmp,hevc_ref_dst(b,1,id,c,0,0),c,x,y,w,h,d);
        offset=(offset+1)<<shift;shift=shift+1;
    }else {
        offset=(offset<<shift)+(1<<(shift-1));
    }
    while h {
        let i=0;
        while i<w {
            let value=wa*load64(first)+offset;
            if d {value=value+wd*load64(second);second=second+8;}
            hevc_put16(dst+2*i,hevc_clip(value>>shift,0,limit));
            first=first+8;i=i+1;
        }
        dst=dst+stride;h=h-1;
    }
    return 0;
}

fn hevc_ip_store(b,x,y,w,h,a,d) {
    let m0=hevc_ip_field(b,0,a);let m1=hevc_ip_field(b,1,d);
    let j=0;
    while j<h {
        let p=hevc_mv(b,x,y+j);let m=hevc_meta(b,x,y+j);
        let i=0;
        while i<w {
            store64(p,m0);store64(p+8,m1);
            store8(m+2,load8(m+2)|(i==0)|((j==0)<<1));
            store8(m+6,a);store8(m+7,d);
            i=i+4;p=p+16;m=m+8;
        }
        j=j+4;
    }
    return 0;
}
// Intra prediction can read a previously decoded inter block before the
// picture-wide motion pass. Save up to 4x32 residuals in the idle 256-byte
// merge-candidate area, then reuse the CPU interpolator and blend.
fn hevc_ip_border_plane(b,c,x,y,w,h,a,d,skip) {
    if skip {return hevc_ip_predict(b,c,x,y,w,h,a,d);}
    if hevc_transforms(b) {hevc_res_border(b,c,x,y,w,h);}
    let tmp=hevc_inter_scratch(b);
    let dst=hevc_dst(b,c,x,y);let stride=2*hevc_stride(b,c);
    let i=0;
    while i<h {bytes_copy(tmp+2*w*i,dst+stride*i,2*w);i=i+1;}
    hevc_ip_predict(b,c,x,y,w,h,a,d);
    let limit=(1<<hevc_depth(b))-1;
    i=0;
    while i<h {
        let j=0;
        while j<2*w {
            let delta=(hevc_get16(tmp+j)<<48)>>48;
            if delta {hevc_put16(dst+j,hevc_clip(hevc_get16(dst+j)+delta,0,limit));}
            j=j+2;
        }
        tmp=tmp+2*w;dst=dst+stride;i=i+1;
    }
    return 1;
}
// Follow the intra reference line upwards (negative span) or rightwards.
// Coalesce only available blocks with identical indices and both vectors.
fn hevc_ip_border_block(b,m,x,y,span) {
    let a=load8(m+6);let d=load8(m+7);
    if (!a && !d) || a>hevc_refs(b,0) || d>hevc_refs(b,1) {return hevc_fail(b);}
    x=x&-4;y=y&-4;
    let p=hevc_mv(b,x,y);
    let w=4;let h=4;let step=8;let up=span<0;
    if up {step=0-2*hevc_width(b);span=0-span;}
    let refs=hevc_get16(m+6);let skip=load8(m+1);
    let v=p;let next=m;let len=4;
    while len<span && len<32 {
        next=next+step;v=v+2*step;
        if (up && y<4) || (!up && x+w>=hevc_width(b)) ||
           load8(next+5)!=1 || hevc_get16(next+6)!=refs ||
           load64(v)!=load64(p) || load64(v+8)!=load64(p+8) {span=0;}
        else {
            store8(next+5,2);skip=skip&load8(next+1);
            if up {y=y-4;h=h+4;}else {w=w+4;}
        }
        len=len+4;
    }
    if a {a=a|(load64(p)&0xffffffff00000000);}
    if d {d=d|(load64(p+8)&0xffffffff00000000);}
    hevc_ip_border_plane(b,0,x,y,w,h,a,d,skip);
    hevc_ip_border_plane(b,1,x>>1,y>>1,w>>1,h>>1,a,d,skip);
    hevc_ip_border_plane(b,2,x>>1,y>>1,w>>1,h>>1,a,d,skip);
    store8(m+5,2);
    return 1;
}
fn hevc_ip_pu(b,x,y,w,h,lg,part,k,skip) {
    let merge=skip || hevc_bin(b,20);
    let a=0;let d=0;
    if merge {
        let idx=hevc_ip_unary(b,hevc_max_merge(b),21,1);
        if hevc_error(b) {return 0;}
        let cand=hevc_ip_merge(b,x,y,w,h,lg,part,k,idx);
        a=load64(cand);d=load64(cand+8);
        if w+h==12 && a {d=0;}
    }else {
        let dir=1;
        if !hevc_slice_type(b) {
            if w+h!=12 && hevc_bin(b,22+hevc_ctb_log(b)-lg) {
                dir=3;
            }else {dir=1+hevc_bin(b,26);}
        }
        if dir&1 {a=hevc_ip_explicit(b,x,y,w,h,0,dir==3);}
        if dir&2 {d=hevc_ip_explicit(b,x,y,w,h,1,dir==3);}
    }
    if hevc_error(b) || (!a && !d) || hevc_ip_index(a)>=hevc_refs(b,0) ||
       (d && (hevc_slice_type(b) || hevc_ip_index(d)>=hevc_refs(b,1))) {return hevc_fail(b);}
    if !hevc_deferred(b) {
        hevc_ip_predict(b,0,x,y,w,h,a,d);
        hevc_ip_predict(b,1,x>>1,y>>1,w>>1,h>>1,a,d);
        hevc_ip_predict(b,2,x>>1,y>>1,w>>1,h>>1,a,d);
    }
    hevc_ip_store(b,x,y,w,h,a,d);
    return 1+(merge && !part);
}

// Decode all prediction units of a CU. A return value of 2 identifies the
// full-size merged PU for which the caller does not parse rqt_root_cbf.
fn hevc_inter(b,x,y,lg,part,skip) {
    if hevc_error(b) || lg<3 || lg>6 || lg>hevc_ctb_log(b) ||
       part<0 || part>7 || (lg==3 && part>2) || (skip && part) ||
       hevc_slice_type(b)<0 || hevc_slice_type(b)>1 ||
       hevc_max_merge(b)<1 || hevc_max_merge(b)>5 ||
       hevc_refs(b,0)<1 || hevc_refs(b,0)>15 ||
       (!hevc_slice_type(b) && (hevc_refs(b,1)<1 || hevc_refs(b,1)>15)) {return hevc_fail(b);}
    let n=1<<lg;let half=n>>1;
    if x<0 || y<0 || x>hevc_width(b)-n || y>hevc_height(b)-n {return hevc_fail(b);}
    if !part {return hevc_ip_pu(b,x,y,n,n,lg,part,0,skip);}
    if part==3 {
        let k=0;
        while k<4 {
            if !hevc_ip_pu(b,x+(k&1)*half,y+(k>>1)*half,half,half,lg,part,k,0) {return 0;}
            k=k+1;
        }
        return 1;
    }
    let cut=half;
    if part==4 || part==6 {cut=n>>2;}
    if part==5 || part==7 {cut=n-(n>>2);}
    if part==1 || part==4 || part==5 {
        return hevc_ip_pu(b,x,y,n,cut,lg,part,0,0) &&
               hevc_ip_pu(b,x,y+cut,n,n-cut,lg,part,1,0);
    }
    return hevc_ip_pu(b,x,y,cut,n,lg,part,0,0) &&
           hevc_ip_pu(b,x+cut,y,n-cut,n,lg,part,1,0);
}
