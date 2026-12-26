import "avc_refs.flex";
import "avc_motion.flex";

fn avc_mc_edge(i,n) {if i<0 {return 0;}if i>=n {return n-1;}return i;}
fn avc_mc_clip(v) {if v<0 {return 0;}if v>255 {return 255;}return v;}

// Edge extension is only needed if a filter footprint crosses a picture
// boundary. Copy the replicated border once for the whole block.
fn avc_mc_extend(dst,src,w,h,x,y,n) {
    let r=0;
    while r<n {
        let p=src+w*avc_mc_edge(y+r,h);let c=0;
        while c<n {
            store8(dst+c,load8(p+avc_mc_edge(x+c,w)));c=c+1;
        }
        dst=dst+n;r=r+1;
    }
    return 1;
}
fn avc_mc_tap(p,s) {
    return load8(p-2*s)+load8(p+3*s)-5*(load8(p-s)+load8(p+2*s))+20*(load8(p)+load8(p+s));
}
fn avc_mc_half(p,s) {return avc_mc_clip((avc_mc_tap(p,s)+16)>>5);}

// Diagonal half samples use unrounded horizontal sums for the second
// pass. Nine rows of four sums supply all sixteen overlapping filters.
fn avc_mc_diag(dst,p,s,fx,fy) {
    let tmp=dst+144;let q=p-2*s;let i=0;
    while i<36 {
        store64(tmp+8*i,avc_mc_tap(q,1));
        q=q+1;i=i+1;if !(i&3) {q=q+s-4;}
    }
    i=0;
    while i<16 {
        let a=tmp+8*i;
        let v=load64(a)+load64(a+160)-5*(load64(a+32)+load64(a+128))+20*(load64(a+64)+load64(a+96));
        v=avc_mc_clip((v+512)>>10);
        if fx!=2 {
            v=(v+avc_mc_half(p+(fx>>1),s)+1)>>1;
        }else if fy!=2 {
            let other=avc_mc_clip((load64(a+64+32*(fy>>1))+16)>>5);
            v=(v+other+1)>>1;
        }
        store8(dst+i,v);p=p+1;i=i+1;if !(i&3) {p=p+s-4;}
    }
    return 1;
}
fn avc_mc_luma_block(dst,src,w,h,qx,qy) {
    let x=qx>>2;let y=qy>>2;let fx=qx&3;let fy=qy&3;let i=0;
    let p=src+y*w+x;let s=w;
    if !fx && !fy {
        if x<0 || y<0 || x+4>w || y+4>h {return avc_mc_extend(dst,src,w,h,x,y,4);}
        while i<4 {bytes_store32(dst+i*4,bytes_load32(p));p=p+w;i=i+1;}
        return 1;
    }
    if x<2 || y<2 || x+6>=w || y+6>=h {
        avc_mc_extend(dst+48,src,w,h,x-2,y-2,9);
        p=dst+48+20;s=9;
    }
    if fx && fy {
        if fx==2 || fy==2 {return avc_mc_diag(dst,p,s,fx,fy);}
        let a=p+(fy>>1)*s;let d=p+(fx>>1);
        while i<16 {
            store8(dst+i,(avc_mc_half(a,1)+avc_mc_half(d,s)+1)>>1);
            a=a+1;d=d+1;i=i+1;
            if !(i&3) {a=a+s-4;d=d+s-4;}
        }
        return 1;
    }
    let step=1;if fy {step=s;}
    let phase=fx+fy;let off=(phase>>1)*step;
    while i<16 {
        let v=avc_mc_half(p,step);
        if phase!=2 {v=(v+load8(p+off)+1)>>1;}
        store8(dst+i,v);p=p+1;i=i+1;if !(i&3) {p=p+s-4;}
    }
    return 1;
}
fn avc_mc_chroma_block(dst,src,w,h,qx,qy) {
    let x=qx>>3;let y=qy>>3;let fx=qx&7;let fy=qy&7;
    let p=src+y*w+x;let s=w;
    if !fx && !fy && x>=0 && y>=0 && x+2<=w && y+2<=h {
        store8(dst,load8(p));store8(dst+1,load8(p+1));
        store8(dst+2,load8(p+w));store8(dst+3,load8(p+w+1));
        return 1;
    }
    if x<0 || y<0 || x+2>=w || y+2>=h {
        avc_mc_extend(dst+48,src,w,h,x,y,3);
        p=dst+48;s=3;
    }
    let i=0;
    while i<2 {
        let a=p+i;let top=(8-fx)*load8(a)+fx*load8(a+1);
        let mid=(8-fx)*load8(a+s)+fx*load8(a+s+1);
        let bot=(8-fx)*load8(a+2*s)+fx*load8(a+2*s+1);
        store8(dst+i,((8-fy)*top+fy*mid+32)>>6);
        store8(dst+i+2,((8-fy)*mid+fy*bot+32)>>6);i=i+1;
    }
    return 1;
}

// Produce one packed 4x4 Y and two 2x2 C predictions before weighting.
// The same vector specifies quarter-luma and eighth-chroma positions.
fn avc_mc_predict(dst,src,w,h,qx,qy) {
    avc_mc_luma_block(dst,src,w,h,qx,qy);
    let u=src+w*h;let v=u+(w*h)/4;
    avc_mc_chroma_block(dst+16,u,w>>1,h>>1,qx,qy);
    avc_mc_chroma_block(dst+20,v,w>>1,h>>1,qx,qy);
    return 1;
}

fn avc_mc_average(x,y) {
    // Rounded average of eight byte pairs without carrying across
    // adjacent lanes. Mask out inter-byte and sign-extension bits.
    return (x|y)-(((x^y)>>1)&0x7f7f7f7f7f7f7f7f);
}
fn avc_mc_weighted(x,y,weight) {
    // Four 16-bit lanes hold the products and rounding term. This is
    // exact for the nonnegative implicit weights summing to 64.
    let mask=0x00ff00ff00ff00ff;let round=0x0020002000200020;
    let a=(x&mask)*(64-weight)+(y&mask)*weight+round;
    let b=((x>>8)&mask)*(64-weight)+((y>>8)&mask)*weight+round;
    return ((a>>6)&mask)|(((b>>6)&mask)<<8);
}
fn avc_mc_implicit(b,poc0,poc1) {
    if load64(b+4008)==2 && poc0!=poc1 {
        let v=avc_mv_scale(load64(b+3904),poc0,poc1)>>2;
        if v>= -64 && v<=128 {return v;}
    }
    return 32;
}
fn avc_mc_rows(dst,a,d,s,n,weight) {
    let i=0;
    while i<n {
        if !weight {
            store64(dst,load64(a));
            if n==16 {store64(dst+8,load64(a+8));}
        }else if weight==32 {
            store64(dst,avc_mc_average(load64(a),load64(d)));
            if n==16 {store64(dst+8,avc_mc_average(load64(a+8),load64(d+8)));}
        }else {
            store64(dst,avc_mc_weighted(load64(a),load64(d),weight));
            if n==16 {store64(dst+8,avc_mc_weighted(load64(a+8),load64(d+8),weight));}
        }
        dst=dst+s;a=a+s;d=d+s;i=i+1;
    }
    return 1;
}

// A uniform prediction with integral chroma displacement needs no
// interpolation. Copy or blend complete rows directly from the DPB.
fn avc_mc_whole(b,cell,w,h,col,row,y,u,v) {
    let x=load64(cell);let z=load64(cell+12);
    if (x|z)&0x000700070000 {return 0;}
    let other=cell+24;
    while other<cell+384 {
        if ((x^load64(other))|(z^load64(other+12)))&0xffffffff003f {return 0;}
        other=other+24;
    }
    let ref=(x&63)-1;let second=(z&63)-1;
    if ref>=load64(b+3728) || second>=load64(b+3912) {return 0;}
    let list=0;
    if ref<0 {
        if second<0 {return 0;}
        list=1;ref=second;second=-1;x=z;
    }
    if load64(b+4008)==1 {
        if second>=0 {return 0;}
        let rec=avc_weight_record(b,list,ref);let c=1<<load64(b+4024);
        if load64(rec)!=(1<<load64(b+4016)) || load64(rec+8) ||
           load64(rec+16)!=c || load64(rec+24) || load64(rec+32)!=c || load64(rec+40) {return 0;}
    }
    let entry=b+6144+list*1024+ref*32;let frame=load64(entry);
    let ax=col*16+(avc_mv_dx(x)>>2);let ay=row*16+(avc_mv_dy(x)>>2);
    if ax<0 || ay<0 || ax+16>w || ay+16>h {return 0;}
    let lum=frame+ay*w+ax;let chrom=frame+w*h+(ay>>1)*(w>>1)+(ax>>1);
    let lum1=0;let chrom1=0;let weight=0;
    if second>=0 {
        let dx=col*16+(avc_mv_dx(z)>>2);let dy=row*16+(avc_mv_dy(z)>>2);
        if dx<0 || dy<0 || dx+16>w || dy+16>h {return 0;}
        let e=b+7168+second*32;let f=load64(e);
        weight=avc_mc_implicit(b,load64(entry+24),load64(e+24));
        if weight<0 || weight>64 {return 0;}
        lum1=f+dy*w+dx;chrom1=f+w*h+(dy>>1)*(w>>1)+(dx>>1);
    }
    avc_mc_rows(y,lum,lum1,w,16,weight);
    avc_mc_rows(u,chrom,chrom1,w>>1,8,weight);
    return avc_mc_rows(v,chrom+w*h/4,chrom1+w*h/4,w>>1,8,weight);
}

// Each prediction is already interpolated and clipped. Combine before
// the residual is added, rounding only once for a pair of predictors.
fn avc_mc_blend(p,n,a,d,shift,offset) {
    let i=0;let bias=(offset<<shift)+((1<<shift)>>1);
    if n==24 && shift==6 && !offset && a+d==64 && d>=0 && d<=64 {
        while i<n {
            let x=load64(p+i);let y=load64(p+24+i);
            if d==32 {store64(p+i,avc_mc_average(x,y));}
            else {store64(p+i,avc_mc_weighted(x,y,d));}
            i=i+8;
        }
        return 1;
    }
    if !d {
        if !offset && a==(1<<shift) {return 1;}
        while i<n {
            store8(p+i,avc_mc_clip((a*load8(p+i)+bias)>>shift));i=i+1;
        }
    }else {
        while i<n {
            store8(p+i,avc_mc_clip((a*load8(p+i)+d*load8(p+24+i)+bias)>>shift));i=i+1;
        }
    }
    return 1;
}
fn avc_mc_explicit(b,p,list,ref,second) {
    let q=avc_weight_record(b,list,ref);let r=avc_weight_record(b,1,second);
    let len=16;let denom=load64(b+4016);let i=0;
    while i<3 {
        let a=load64(q);let d=0;let offset=load64(q+8);
        if second>=0 {
            d=load64(r);offset=(offset+load64(r+8)+1)>>1;denom=denom+1;
        }
        avc_mc_blend(p,len,a,d,denom,offset);
        p=p+len;len=4;denom=load64(b+4024);q=q+16;r=r+16;i=i+1;
    }
    return 1;
}
fn avc_mc_block(b,p,cell,w,h,qx,qy) {
    let x=avc_mv_word(cell,0);let z=avc_mv_word(cell,1);
    let ref=(x&63)-1;let second=(z&63)-1;
    if ref>=load64(b+3728) || second>=load64(b+3912) {return avc_fail(b);}
    let list=0;
    if ref<0 {
        if second<0 {return avc_fail(b);}
        list=1;ref=second;second=-1;x=z;
    }
    let a=b+6144+list*1024+ref*32;
    avc_mc_predict(p,load64(a),w,h,qx+avc_mv_dx(x),qy+avc_mv_dy(x));
    let mode=load64(b+4008);
    if second>=0 {
        let d=b+7168+second*32;
        avc_mc_predict(p+24,load64(d),w,h,qx+avc_mv_dx(z),qy+avc_mv_dy(z));
        if mode!=1 {
            let weight=avc_mc_implicit(b,load64(a+24),load64(d+24));
            return avc_mc_blend(p,24,64-weight,weight,6,0);
        }
    }
    if mode==1 {return avc_mc_explicit(b,p,list,ref,second);}
    return 1;
}
fn avc_inter(b,col,row,cols,rows,y,u,v) {
    let cell=load64(b+200)+384*(row*cols+col);let w=cols*16;let h=rows*16;
    if avc_mc_whole(b,cell,w,h,col,row,y,u,v) {return 1;}
    let i=0;let p=b+15360;
    while i<16 {
        let x=4*(i&3);let r=4*(i>>2);
        if !avc_mc_block(b,p,cell,w,h,4*(col*16+x),4*(row*16+r)) {return 0;}
        let dst=y+r*w+x;
        bytes_store32(dst,bytes_load32(p));bytes_store32(dst+w,bytes_load32(p+4));
        bytes_store32(dst+2*w,bytes_load32(p+8));bytes_store32(dst+3*w,bytes_load32(p+12));
        let j=(r>>1)*(w>>1)+(x>>1);
        store8(u+j,load8(p+16));store8(u+j+1,load8(p+17));
        store8(v+j,load8(p+20));store8(v+j+1,load8(p+21));
        j=j+(w>>1);
        store8(u+j,load8(p+18));store8(u+j+1,load8(p+19));
        store8(v+j,load8(p+22));store8(v+j+1,load8(p+23));
        cell=cell+24;i=i+1;
    }
    return 1;
}
