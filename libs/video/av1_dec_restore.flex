// Loop restoration. Store unit sizes as log2 of the luma footprint,
// including for U and V. Every footprint is at least one superblock.
fn av1d_lr_count(size,bits) {return av1d_max(1,(size+(1<<(bits-1)))>>bits);}
fn av1d_lr_params(d) {
    if !load8(d+270) || av1d_no_filters(d) {return 1;}
    let c=0;
    while c<3 {
        let type=load8("0312"+av1d_bits(d,2))-48;
        store8(d+985+c,type);if type {store8(d+984,1);}c=c+1;
    }
    if load8(d+984) {
        let bits=6+av1d_bit(d);
        if av1d_sb(d)==128 {bits=bits+1;}else if bits==7 {bits=bits+av1d_bit(d);}
        store8(d+988,bits);
        if load8(d+986) || load8(d+987) {bits=bits+1-av1d_bit(d);}
        store8(d+989,bits);store8(d+990,bits);
    }
    return !av1d_error(d);
}
// Each tile starts with independent coefficient predictors. Values
// stored in bytes are biased by 128 to preserve the signed coefficients.
fn av1d_lr_reset(d) {
    let p=d+3008;let c=0;
    while c<3 {
        store8(p,131);store8(p+1,121);store8(p+2,143);
        bytes_copy(p+3,p,3);store8(p+6,96);store8(p+7,159);
        c=c+1;p=p+8;
    }
    return 1;
}
fn av1d_lr_subexp(d,count,k) {
    let start=0;let first=1;
    while count>start+(3<<k) {
        if !av1d_bool(d,16384) {return start+av1d_literal(d,k);}
        start=start+(1<<k);k=k+(!first);first=0;
    }
    return start+av1d_range_ns(d,count-start);
}
fn av1d_lr_coeff(d,p,lo,count,k) {
    let r=load8(p)-128-lo;let v=av1d_lr_subexp(d,count,k);
    if 2*r<=count {v=av1d_recenter(r,v);}
    else {v=count-1-av1d_recenter(count-1-r,v);}
    store8(p,v+lo+128);return v+lo;
}
fn av1d_lr_unit(d,c,p) {
    let type=load8(d+985+c);let ref=d+3008+8*c;
    if type==3 {type=av1d_symbol(d,AV1D_LR_TYPE,3);}
    else if !av1d_symbol(d,AV1D_LR_WIENER+24*(type-1),2) {type=0;}
    store8(p,type);
    if type==1 {
        let i=0;
        while i<2 {
            if c {store8(ref,128);}else {av1d_lr_coeff(d,ref,-5,16,1);}
            av1d_lr_coeff(d,ref+1,-23,32,2);av1d_lr_coeff(d,ref+2,-17,64,3);
            bytes_copy(p+1+3*i,ref,3);i=i+1;ref=ref+3;
        }
    }else if type==2 {
        let set=av1d_literal(d,4);store8(p+1,set);
        if set>=10 && set<=13 {store8(ref+6,128);}
        else {av1d_lr_coeff(d,ref+6,-96,128,4);}
        if set>=14 {store8(ref+7,128+av1d_clip(256-load8(ref+6),-32,95));}
        else {av1d_lr_coeff(d,ref+7,-32,128,4);}
        store8(p+2,load8(ref+6));store8(p+3,load8(ref+7));
    }
    return !av1d_error(d);
}
fn av1d_lr_grid(d,c) {return load64(d+352)+c*load64(d+360);}
fn av1d_lr_read(d,x,y) {
    let c=0;
    while c<3 {
        let bits=load8(d+988+c);
        if load8(d+985+c) && !((x|y)&((1<<bits)-1)) {
            let cols=av1d_lr_count(av1d_width(d),bits);let rows=av1d_lr_count(av1d_height(d),bits);
            let col=x>>bits;let row=y>>bits;
            if col<cols && row<rows &&
               !av1d_lr_unit(d,c,av1d_lr_grid(d,c)+8*(row*cols+col)) {return 0;}
        }
        c=c+1;
    }
    return 1;
}

// A 16x16 output block needs a three-sample halo. Within the stripe
// take CDEF output. Outside it, use up to two rows of deblocked samples.
fn av1d_lr_source(d,pre,src,stride,width,height,start,end,x,y,w,h) {
    let out=d+8192;let j=-3;
    while j<h+3 {
        let sy=av1d_clip(y+j,0,height-1);let base=src;
        if sy<start || sy>=end {base=pre;sy=av1d_clip(sy,start-2,end+1);}
        let row=base+sy*stride;let i=-3;
        while i<w+3 {store8(out+i+3,load8(row+av1d_clip(x+i,0,width-1)));i=i+1;}
        out=out+24;j=j+1;
    }
    return 1;
}
fn av1d_lr_wiener(d,p,dst,stride,w,h) {
    let a=load8(p+4)-128;let b=load8(p+5)-128;let c=load8(p+6)-128;let mid=128-2*(a+b+c);
    let src=d+8192;let t=d+12288;let j=0;
    while j<h+6 {
        let i=0;
        while i<w {
            let q=src+i;
            let v=a*(load8(q)+load8(q+6))+b*(load8(q+1)+load8(q+5))+
                  c*(load8(q+2)+load8(q+4))+mid*load8(q+3);
            store64(t+8*i,av1d_clip((v+4)>>3,-2048,6143));i=i+1;
        }
        t=t+128;src=src+24;j=j+1;
    }
    a=load8(p+1)-128;b=load8(p+2)-128;c=load8(p+3)-128;mid=128-2*(a+b+c);
    t=d+12288;j=0;
    while j<h {
        let i=0;
        while i<w {
            let q=t+8*i;
            let v=a*(load64(q)+load64(q+768))+b*(load64(q+128)+load64(q+640))+
                  c*(load64(q+256)+load64(q+512))+mid*load64(q+384);
            store8(dst+i,av1d_sat((v+1024)>>11));i=i+1;
        }
        t=t+128;dst=dst+stride;j=j+1;
    }
    return 1;
}
// The two self-guided coefficients A and B can be accumulated together
// in one word. Even after the weighted sum B uses fewer than 22 bits.
fn av1d_lr_ab(q,r,n,scale,recip) {
    let a=0;let b=0;let j=-r;
    while j<=r {
        let i=-r;
        while i<=r {
            let v=load8(q+24*j+i);a=a+v*v;b=b+v;i=i+1;
        }
        j=j+1;
    }
    let z=((a*n-b*b)*scale+524288)>>20;let alpha=1;
    if z>=255 {alpha=256;}else if z {alpha=(256*z+(z>>1))/(z+1);}
    let beta=((256-alpha)*b*recip+2048)>>12;
    return (alpha<<32)|beta;
}
fn av1d_lr_weight(q,outer,center) {
    return outer*(load64(q-8)+load64(q+8))+center*load64(q);
}
fn av1d_lr_box(d,w,h,pass,eps) {
    let r=2-pass;let n=(2*r+1)*(2*r+1);let den=n*n*eps;
    let scale=(1048576+den/2)/den;let recip=(4096+n/2)/n;
    let ab=d+9216+19*8;let src=d+8192+3*24+3;let j=-1;
    while j<=h {
        let i=-1;
        while i<=w {
            store64(ab+8*(18*j+i),av1d_lr_ab(src+24*j+i,r,n,scale,recip));i=i+1;
        }
        j=j+2-pass;
    }
    let out=d+12288+2048*pass;j=0;
    while j<h {
        let i=0;
        while i<w {
            let q=ab+8*i;let sum=0;let shift=9;
            if pass {
                sum=av1d_lr_weight(q-144,3,4)+av1d_lr_weight(q,4,4)+av1d_lr_weight(q+144,3,4);
            }else if j&1 {sum=av1d_lr_weight(q,5,6);shift=8;}
            else {sum=av1d_lr_weight(q-144,5,6)+av1d_lr_weight(q+144,5,6);}
            let v=(sum>>32)*load8(src+i)+(sum&4294967295);
            store64(out+8*i,(v+(1<<(shift-1)))>>shift);i=i+1;
        }
        src=src+24;ab=ab+144;out=out+128;j=j+1;
    }
    return 1;
}
fn av1d_lr_sgr(d,p,dst,stride,w,h) {
    let set=load8(p+1);let w0=load8(p+2)-128;let w2=128-w0-(load8(p+3)-128);
    let params="1204 1506 1808 2109 2410 2911 3612 4513 5614 6815 0005 0008 0011 0014 3000 7500";
    let eps=av1t_qvalue(params,set);
    if eps/100 {av1d_lr_box(d,w,h,0,eps/100);}else {w0=0;}
    if eps%100 {av1d_lr_box(d,w,h,1,eps%100);}else {w2=0;}
    let src=d+8192+3*24+3;let f=d+12288;let j=0;
    while j<h {
        let i=0;
        while i<w {
            let u=load8(src+i)<<4;let v=u*(128-w0-w2);
            if w0 {v=v+w0*load64(f+8*i);}if w2 {v=v+w2*load64(f+2048+8*i);}
            store8(dst+i,av1d_sat((v+1024)>>11));i=i+1;
        }
        dst=dst+stride;f=f+128;src=src+24;j=j+1;
    }
    return 1;
}

// The MI map is dead after deblocking, CDEF and motion-field storage.
// Reuse that space for one plane of restored output at a time.
fn av1d_restore_plane(d,c) {
    let uv=c!=0;let width=av1d_width(d)>>uv;let height=av1d_height(d)>>uv;
    let pitch=av1d_stride(d,c);let size=load64(d+208)>>(2*uv);
    let bits=load8(d+988+c)-uv;let rows=av1d_lr_count(height,bits);let cols=av1d_lr_count(width,bits);
    let grid=av1d_lr_grid(d,c);let src=av1d_dst(d,c,0,0);let pre=src;
    if load8(d+946) {pre=av1d_sample(d,load64(d+232),c,0,0);}
    let out=load64(d+240);bytes_copy(out,src,size);
    let offset=8>>uv;let start=-offset;
    while start<height {
        let end=start+(64>>uv);let row=vid_min(rows-1,(start+offset)>>bits);
        let y=av1d_max(0,start);
        while y<end && y<height {
            let h=vid_min(16,vid_min(end,height)-y);let x=0;
            while x<width {
                let col=vid_min(cols-1,x>>bits);let p=grid+8*(row*cols+col);
                if load8(p) {
                    let w=vid_min(16,width-x);let dst=out+y*pitch+x;
                    av1d_lr_source(d,pre,src,pitch,width,height,start,end,x,y,w,h);
                    if load8(p)==1 {av1d_lr_wiener(d,p,dst,pitch,w,h);}
                    else {av1d_lr_sgr(d,p,dst,pitch,w,h);}
                }
                x=x+16;
            }
            y=y+16;
        }
        start=end;
    }
    bytes_copy(src,out,size);return 1;
}
fn av1d_restore(d) {
    let c=0;
    while c<3 {
        if load8(d+985+c) {av1d_restore_plane(d,c);}c=c+1;
    }
    return 1;
}
