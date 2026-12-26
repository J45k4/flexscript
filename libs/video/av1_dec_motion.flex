// Subpel_Filters from AV1 section 7.11.3.4. The last seven phases are
// mirrors of phases 7..1. Rows 4 and 5 are the four-tap small-block kernels.
fn av1d_filter_row(p,a,b,c,d,e,f,g,h) {
    store64(p,a);store64(p+8,b);store64(p+16,c);store64(p+24,d);
    store64(p+32,e);store64(p+40,f);store64(p+48,g);store64(p+56,h);return 1;
}
fn av1d_motion_init(d) {
    let p=d+221184;
    av1d_filter_row(p+0,0,0,0,128,0,0,0,0);
    av1d_filter_row(p+64,0,2,-6,126,8,-2,0,0);
    av1d_filter_row(p+128,0,2,-10,122,18,-4,0,0);
    av1d_filter_row(p+192,0,2,-12,116,28,-8,2,0);
    av1d_filter_row(p+256,0,2,-14,110,38,-10,2,0);
    av1d_filter_row(p+320,0,2,-14,102,48,-12,2,0);
    av1d_filter_row(p+384,0,2,-16,94,58,-12,2,0);
    av1d_filter_row(p+448,0,2,-14,84,66,-12,2,0);
    av1d_filter_row(p+512,0,2,-14,76,76,-14,2,0);
    av1d_filter_row(p+1024,0,0,0,128,0,0,0,0);
    av1d_filter_row(p+1088,0,2,28,62,34,2,0,0);
    av1d_filter_row(p+1152,0,0,26,62,36,4,0,0);
    av1d_filter_row(p+1216,0,0,22,62,40,4,0,0);
    av1d_filter_row(p+1280,0,0,20,60,42,6,0,0);
    av1d_filter_row(p+1344,0,0,18,58,44,8,0,0);
    av1d_filter_row(p+1408,0,0,16,56,46,10,0,0);
    av1d_filter_row(p+1472,0,-2,16,54,48,12,0,0);
    av1d_filter_row(p+1536,0,-2,14,52,52,14,-2,0);
    av1d_filter_row(p+2048,0,0,0,128,0,0,0,0);
    av1d_filter_row(p+2112,-2,2,-6,126,8,-2,2,0);
    av1d_filter_row(p+2176,-2,6,-12,124,16,-6,4,-2);
    av1d_filter_row(p+2240,-2,8,-18,120,26,-10,6,-2);
    av1d_filter_row(p+2304,-4,10,-22,116,38,-14,6,-2);
    av1d_filter_row(p+2368,-4,10,-22,108,48,-18,8,-2);
    av1d_filter_row(p+2432,-4,10,-24,100,60,-20,8,-2);
    av1d_filter_row(p+2496,-4,10,-24,90,70,-22,10,-2);
    av1d_filter_row(p+2560,-4,12,-24,80,80,-24,12,-4);
    av1d_filter_row(p+3072,0,0,0,128,0,0,0,0);
    av1d_filter_row(p+3136,0,0,0,120,8,0,0,0);
    av1d_filter_row(p+3200,0,0,0,112,16,0,0,0);
    av1d_filter_row(p+3264,0,0,0,104,24,0,0,0);
    av1d_filter_row(p+3328,0,0,0,96,32,0,0,0);
    av1d_filter_row(p+3392,0,0,0,88,40,0,0,0);
    av1d_filter_row(p+3456,0,0,0,80,48,0,0,0);
    av1d_filter_row(p+3520,0,0,0,72,56,0,0,0);
    av1d_filter_row(p+3584,0,0,0,64,64,0,0,0);
    av1d_filter_row(p+4096,0,0,0,128,0,0,0,0);
    av1d_filter_row(p+4160,0,0,-4,126,8,-2,0,0);
    av1d_filter_row(p+4224,0,0,-8,122,18,-4,0,0);
    av1d_filter_row(p+4288,0,0,-10,116,28,-6,0,0);
    av1d_filter_row(p+4352,0,0,-12,110,38,-8,0,0);
    av1d_filter_row(p+4416,0,0,-12,102,48,-10,0,0);
    av1d_filter_row(p+4480,0,0,-14,94,58,-10,0,0);
    av1d_filter_row(p+4544,0,0,-12,84,66,-10,0,0);
    av1d_filter_row(p+4608,0,0,-12,76,76,-12,0,0);
    av1d_filter_row(p+5120,0,0,0,128,0,0,0,0);
    av1d_filter_row(p+5184,0,0,30,62,34,2,0,0);
    av1d_filter_row(p+5248,0,0,26,62,36,4,0,0);
    av1d_filter_row(p+5312,0,0,22,62,40,4,0,0);
    av1d_filter_row(p+5376,0,0,20,60,42,6,0,0);
    av1d_filter_row(p+5440,0,0,18,58,44,8,0,0);
    av1d_filter_row(p+5504,0,0,16,56,46,10,0,0);
    av1d_filter_row(p+5568,0,0,14,54,48,12,0,0);
    av1d_filter_row(p+5632,0,0,12,52,52,12,0,0);
    let f=0;
    while f<6 {
        let i=9;
        while i<16 {
            let j=0;
            while j<8 {
                store64(p+64*i+8*j,load64(p+64*(16-i)+8*(7-j)));j=j+1;
            }
            i=i+1;
        }
        f=f+1;p=p+1024;
    }
    return 1;
}
fn av1d_kernel(d,filter,size,phase) {
    if size<=4 && filter!=3 {
        if filter==1 {filter=5;}else {filter=4;}
    }
    return d+221184+1024*filter+64*phase;
}
fn av1d_motion_copy(dst,src,stride,w,h,sx,sy,width,height) {
    let y=0;
    while y<h {
        let row=src+av1d_clip(sy+y,0,height-1)*stride;
        if sx>=0 && sx+w<=width {bytes_copy(dst,row+sx,w);}
        else {
            let x=0;
            while x<w {store8(dst+x,load8(row+av1d_clip(sx+x,0,width-1)));x=x+1;}
        }
        dst=dst+stride;y=y+1;
    }
    return 1;
}
// Fast half-sample bilinear path, including chroma at odd pixel offsets.
fn av1d_motion_half(dst,src,stride,w,h,dx,dy) {
    let y=0;
    while y<h {
        let x=0;
        while x<w {
            let sum=load8(src+x)+load8(src+x+dx)+load8(src+x+dy)+load8(src+x+dx+dy);
            store8(dst+x,(sum+2)>>2);x=x+1;
        }
        src=src+stride;dst=dst+stride;y=y+1;
    }
    return 1;
}
// Extend a border row once for all output samples. The 135 bytes after
// the eight-row ring hold a 128-pixel block plus the seven outside taps.
fn av1d_motion_row(temp,row,sx,w,width,fx,pad) {
    let x=0;
    if load64(fx+24)==128 {
        if sx>=0 && sx+w<=width {
            while x<w {store64(temp+x*8,load8(row+sx+x)<<4);x=x+1;}
        }else {
            while x<w {store64(temp+x*8,load8(row+av1d_clip(sx+x,0,width-1))<<4);x=x+1;}
        }
        return 1;
    }
    if sx<3 || sx+w+4>width {
        while x<w+7 {store8(pad+x,load8(row+av1d_clip(sx+x-3,0,width-1)));x=x+1;}
        row=pad;x=0;
    }else {row=row+sx-3;}
    while x<w {
        let p=row+x;
        let sum=load64(fx)*load8(p)+load64(fx+8)*load8(p+1)+
                load64(fx+16)*load8(p+2)+load64(fx+24)*load8(p+3)+
                load64(fx+32)*load8(p+4)+load64(fx+40)*load8(p+5)+
                load64(fx+48)*load8(p+6)+load64(fx+56)*load8(p+7);
        store64(temp+x*8,(sum+4)>>3);x=x+1;
    }
    return 1;
}
// Unscaled 8-tap separable interpolation. Round by 3 then 11 bits
// (7 for compound). Eight intermediate rows suffice for any block height.
fn av1d_motion_filter(d,dst,src,stride,w,h,sx,sy,width,height,fx,fy,pair) {
    let ring=d+43008;let r=0;
    let rows=7;if load64(fy+24)==128 {rows=0;}
    while r<h+rows {
        let row=src+av1d_clip(sy+r-(rows>>1),0,height-1)*stride;
        let temp=ring+(r&7)*1024;
        av1d_motion_row(temp,row,sx,w,width,fx,ring+8192);
        if r>=rows {
            let x=0;
            let a=ring+((r-7)&7)*1024;let b=ring+((r-6)&7)*1024;
            let c=ring+((r-5)&7)*1024;let e=ring+((r-4)&7)*1024;
            let f=ring+((r-3)&7)*1024;let g=ring+((r-2)&7)*1024;
            let k=ring+((r-1)&7)*1024;
            while x<w {
                let i=x*8;let sum=0;
                if rows {
                    sum=load64(fy)*load64(a+i)+load64(fy+8)*load64(b+i)+
                        load64(fy+16)*load64(c+i)+load64(fy+24)*load64(e+i)+
                        load64(fy+32)*load64(f+i)+load64(fy+40)*load64(g+i)+
                        load64(fy+48)*load64(k+i)+load64(fy+56)*load64(temp+i);
                }else {
                    sum=load64(temp+i)<<7;
                }
                if pair {store64(dst+x*8,(sum+64)>>7);}
                else {store8(dst+x,av1d_sat((sum+1024)>>11));}
                x=x+1;
            }
            if pair {dst=dst+8*w;}else {dst=dst+stride;}
        }
        r=r+1;
    }
    return 1;
}
fn av1d_motion(d,m,c,x,y,w,h) {
    let ref=load8(m+4);if !ref {return 0;}
    let sub=c!=0;let stride=av1d_stride(d,c);let mv=bytes_load32(m+12);
    let src=0;let dst=av1d_dst(d,c,x,y);
    let width=av1d_width(d)>>sub;let height=av1d_height(d)>>sub;
    if av1d_intrabc(d) {
        src=av1d_dst(d,c,0,0);width=av1d_cols(d)>>sub;height=av1d_rows(d)>>sub;
    }else {
        let slot=av1d_slot(d,ref);if !slot {return 0;}
        src=av1d_sample(d,av1d_pic(d,slot),c,0,0);
    }
    if m==d+2080 && w>=8 && h>=8 {
        if load8(m+22)==2 {return av1d_warp(d,d+2848,dst,src,stride,sub,x,y,w,h,width,height,0);}
        if load8(m+5)==2 && !load8(d+515) && (load8(d+538)&(1<<ref)) {
            return av1d_warp(d,av1d_global(d,ref),dst,src,stride,sub,x,y,w,h,width,height,0);
        }
    }
    let dx=av1d_mvx(mv)<<(1-sub);let dy=av1d_mvy(mv)<<(1-sub);
    let sx=x+(dx>>4);let sy=y+(dy>>4);let px=dx&15;let py=dy&15;
    if !(px|py) {return av1d_motion_copy(dst,src,stride,w,h,sx,sy,width,height);}
    let xf=load8(m+10);let yf=load8(m+9);
    if xf==3 && yf==3 && !((px|py)&7) && sx>=0 && sy>=0 &&
       sx+w+(px!=0)<=width && sy+h+(py!=0)<=height {
        return av1d_motion_half(dst,src+sy*stride+sx,stride,w,h,px!=0,stride*(py!=0));
    }
    let fx=av1d_kernel(d,xf,w,px);let fy=av1d_kernel(d,yf,h,py);
    return av1d_motion_filter(d,dst,src,stride,w,h,sx,sy,width,height,fx,fy,0);
}
fn av1d_inter_predict(d,b,x,y,w,h) {
    if av1d_second(b) {
        let c=0;
        while c<3 {if !av1d_pair_plane(d,b,c,x,y,w,h) {return 0;}c=c+1;}
        return 1;
    }
    if load8(b+22)==2 && !av1d_estimate_warp(d,b,x,y,w,h) {store8(b+22,0);}
    if !av1d_motion(d,b,0,x,y,w,h) {return 0;}
    if !load8(b+17) {return 1;}
    let sx=x&(-8);let sy=y&(-8);let bw=av1d_max(w,8);let bh=av1d_max(h,8);
    let whole=av1d_intrabc(d) || (w>=8 && h>=8);
    if !whole {
        let j=0;
        while j<bh {
            let i=0;
            while i<bw {
                if !load8(av1d_mi(d,sx+i,sy+j)+4) {whole=1;}
                i=i+4;
            }
            j=j+4;
        }
    }
    if whole {
        if !av1d_motion(d,b,1,sx/2,sy/2,bw/2,bh/2) ||
           !av1d_motion(d,b,2,sx/2,sy/2,bw/2,bh/2) {return 0;}
        if load8(b+23) {
            let c=0;
            while c<3 {
                if !av1d_blend_intra(d,b,c,x,y,w,h) {return 0;}c=c+1;
            }
        }else if load8(b+22)==1 {
            let c=0;
            while c<3 {
                if !av1d_obmc(d,c,x,y,w,h) {return 0;}c=c+1;
            }
        }
        return 1;
    }
    let j=0;
    while j<bh {
        let i=0;
        while i<bw {
            let m=av1d_mi(d,sx+i,sy+j);
            if !av1d_motion(d,m,1,(sx+i)/2,(sy+j)/2,w/2,h/2) ||
               !av1d_motion(d,m,2,(sx+i)/2,(sy+j)/2,w/2,h/2) {return 0;}
            i=i+w;
        }
        j=j+h;
    }
    return 1;
}
// Overlapped block motion compensation (7.11.3.9). Blend the row above
// before the column on the left. Each pass uses the neighbour's first MV.
fn av1d_obmc_weight(n,i) {
    let v="45 64";
    if n==4 {v="39 50 59 64";}
    else if n==8 {v="36 42 48 53 57 61 64 64";}
    else if n==16 {v="34 37 40 43 46 49 52 54 56 58 60 61 64 64 64 64";}
    else if n==32 {v="33 35 36 38 40 41 43 44 45 47 48 50 51 52 53 55 56 57 58 59 60 60 61 62 64 64 64 64 64 64 64 64";}
    return av1d_weight_byte(v,i);
}
fn av1d_obmc_blend(d,m,c,x,y,w,h,pass) {
    let dst=av1d_dst(d,c,x,y);let pitch=av1d_stride(d,c);let saved=d+8192;let j=0;
    while j<h {bytes_copy(saved+j*w,dst+j*pitch,w);j=j+1;}
    if !av1d_motion(d,m,c,x,y,w,h) {return 0;}
    j=0;
    while j<h {
        let i=0;let weight=0;
        if !pass {weight=av1d_obmc_weight(h,j);}
        while i<w {
            if pass {weight=av1d_obmc_weight(w,i);}
            let v=weight*load8(saved+i)+(64-weight)*load8(dst+i);
            store8(dst+i,(v+32)>>6);i=i+1;
        }
        dst=dst+pitch;saved=saved+w;j=j+1;
    }
    return 1;
}
fn av1d_obmc(d,c,x,y,w,h) {
    let uv=c!=0;let pass=0;
    while pass<2 {
        let count=0;let i=0;let span=w;let depth=h;let limit=av1d_cols(d)-x;
        if pass {span=h;depth=w;limit=av1d_rows(d)-y;}
        let maxcount=vid_min(4,word_high_bit(span)-2);
        if !pass && (y<=av1d_y0(d) || av1d_size_index(w>>uv,h>>uv)<3) {maxcount=0;}
        if pass && x<=av1d_x0(d) {maxcount=0;}
        while count<maxcount && i<span && i<limit {
            let m=0;
            if pass {m=av1d_left(d,x,(y+i)|4);}else {m=av1d_above(d,(x+i)|4,y);}
            let step=av1d_clip(load8(m+pass),8,64);
            if load8(m+4) {
                let along=vid_min(span-i,step)>>uv;let across=vid_min(depth>>1,32)>>uv;
                if !pass {
                    if !av1d_obmc_blend(d,m,c,(x+i)>>uv,y>>uv,along,across,0) {return 0;}
                }else if !av1d_obmc_blend(d,m,c,x>>uv,(y+i)>>uv,across,along,1) {return 0;}
                count=count+1;
            }
            i=i+step;
        }
        pass=pass+1;
    }
    return 1;
}
