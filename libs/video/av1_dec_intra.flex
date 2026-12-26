fn av1d_intra_context(mode) {return load8("0123444430120"+mode)-48;}
fn av1d_angle_delta(d,b,mode) {
    if load8(b+21)>=3 && mode>=1 && mode<=8 {return av1d_symbol(d,AV1T_ANGLE_DELTA+64*(mode-1),7);}
    return 3;
}
fn av1d_cfl_alpha(d,sign,other) {
    if !sign {return 0;}
    let v=1+av1d_symbol(d,AV1D_CFL_ALPHA+136*((sign-1)*3+other),16);
    if sign==1 {return -v;}return v;
}
fn av1d_intra_mode(d,b,above,left) {
    let mode=0;let w=load8(b);let h=load8(b+1);
    if av1d_intra(d) {
        let ctx=av1d_intra_context(load8(above+3))*5+av1d_intra_context(load8(left+3));
        mode=av1d_symbol(d,AV1T_INTRA_FRAME_Y_MODE+112*ctx,13);
    }else {mode=av1d_symbol(d,AV1T_Y_MODE+112*av1d_size_group(b),13);}
    store8(b+3,mode);store8(b+19,av1d_angle_delta(d,b,mode));
    let uv=0;
    if load8(b+17) {
        let cfl=av1d_max(w,h)<=32;if av1d_block_lossless(d) {cfl=av1d_max(w,h)<=8;}
        if cfl {uv=av1d_symbol(d,AV1T_UV_MODE_CFL_ALLOWED+120*mode,14);}
        else {uv=av1d_symbol(d,AV1T_UV_MODE_CFL_NOT_ALLOWED+112*mode,13);}
        if uv==13 {
            let pair=1+av1d_symbol(d,AV1D_CFL_SIGN,8);
            store64(b+24,av1d_cfl_alpha(d,pair/3,pair%3));
            store64(b+32,av1d_cfl_alpha(d,pair%3,pair/3));
        }
        store8(b+16,uv);store8(b+20,av1d_angle_delta(d,b,uv));
    }
    if load8(d+514) && load8(b+21)>=3 && w<=64 && h<=64 &&
       !av1d_palette_mode(d,b,w,h) {return 0;}
    if load8(d+258) && !mode && !load8(b+72) && w<=32 && h<=32 &&
       av1d_symbol(d,AV1T_FILTER_INTRA+24*load8(b+21),2) {
        store8(b+18,1+av1d_symbol(d,AV1T_FILTER_INTRA_MODE,5));
    }
    return !av1d_error(d);
}
fn av1d_abs(n) {if n<0 {return -n;}return n;}
fn av1d_signed_round(n,k) {
    let r=1<<(k-1);if n<0 {return -((r-n)>>k);}return (n+r)>>k;
}
fn av1d_dc(dst,stride,w,h,top,side,nx,ny) {
    let sum=0;let count=0;let i=0;
    if top {
        while i<w {sum=sum+load8(dst-stride+vid_min(i,nx-1));i=i+1;}
        count=w;
    }
    if side {
        i=0;while i<h {sum=sum+load8(dst-1+stride*vid_min(i,ny-1));i=i+1;}
        count=count+h;
    }
    if !count {return 128;}return (sum+(count>>1))/count;
}
fn av1d_cfl(d,b,c,x,y,w,h,dst,stride,dc) {
    let l=d+43008;let avg=0;let j=0;let srcstride=av1d_stride(d,0);
    while j<h {
        let sy=vid_min(2*(y+j),load64(b+64)-2);let i=0;
        while i<w {
            let sx=vid_min(2*(x+i),load64(b+56)-2);
            let p=av1d_dst(d,0,sx,sy);
            let v=2*(load8(p)+load8(p+1)+load8(p+srcstride)+load8(p+srcstride+1));
            store64(l+8*(j*w+i),v);avg=avg+v;i=i+1;
        }
        j=j+1;
    }
    avg=(avg+w*h/2)/(w*h);let alpha=load64(b+16+8*c);j=0;
    while j<h {
        let i=0;
        while i<w {
            let v=av1d_signed_round(alpha*(load64(l)-avg),6);
            store8(dst+i,av1d_sat(dc+v));l=l+8;i=i+1;
        }
        dst=dst+stride;j=j+1;
    }
    return 1;
}
fn av1d_weight(n,i) {
    let a="255 149 085 064";
    if n==8 {a="255 197 146 105 073 050 037 032";}
    else if n==16 {a="255 225 196 170 145 123 102 084 068 054 043 033 026 020 017 016";}
    else if n==32 {a="255 240 225 210 196 182 169 157 145 133 122 111 101 092 083 074 066 059 052 045 039 034 029 025 021 017 014 012 010 009 008 008";}
    else if n==64 {a="255 248 240 233 225 218 210 203 196 189 182 176 169 163 156 150 144 138 133 127 121 116 111 106 101 096 091 086 082 077 073 069 065 061 057 054 050 047 044 041 038 035 032 029 027 025 022 020 018 016 015 013 012 010 009 008 007 006 006 005 005 004 004 004";}
    a=a+4*i;return 100*load8(a)+10*load8(a+1)+load8(a+2)-5328;
}
fn av1d_paeth(a,l,corner) {
    let dl=av1d_abs(a-corner);let da=av1d_abs(l-corner);let dc=av1d_abs(a+l-2*corner);
    if dl<=da && dl<=dc {return l;}if da<=dc {return a;}return corner;
}
fn av1d_smooth(dst,stride,w,h,mode,a,l) {
    let j=0;
    while j<h {
        let wy=av1d_weight(h,j);let i=0;
        while i<w {
            let v=0;
            if mode==12 {v=av1d_paeth(load8(a+i),load8(l+j),load8(a-1));}
            else {
                let wx=av1d_weight(w,i);
                let vert=wy*load8(a+i)+(256-wy)*load8(l+h-1);
                let hor=wx*load8(l+j)+(256-wx)*load8(a+w-1);
                v=(hor+vert+256)>>9;
                if mode==10 {v=(vert+128)>>8;}else if mode==11 {v=(hor+128)>>8;}
            }
            store8(dst+i,v);i=i+1;
        }
        j=j+1;dst=dst+stride;
    }
    return 1;
}
fn av1d_predict(d,b,c,x,y,w,h) {
    let uv=c!=0;let mode=load8(b+3);if uv {mode=load8(b+16);}
    let dst=av1d_dst(d,c,x,y);let stride=av1d_stride(d,c);
    if load8(b+72+uv) {return av1d_palette_predict(d,b,c,x,y,w,h,dst,stride);}
    let top=y>(av1d_y0(d)>>uv);let side=x>(av1d_x0(d)>>uv);
    let nx=(av1d_x1(d)>>uv)-x;let ny=(av1d_y1(d)>>uv)-y;
    let filtered=!uv && load8(b+18);
    if (!mode && !filtered) || mode==13 {
        let dc=av1d_dc(dst,stride,w,h,top,side,nx,ny);
        if mode==13 {return av1d_cfl(d,b,c,x,y,w,h,dst,stride,dc);}
        let j=0;while j<h {bytes_fill(dst,dc,w);dst=dst+stride;j=j+1;}
        return 1;
    }
    let a=d+53248;let l=d+53760;let corner=128;
    if top && side {corner=load8(dst-stride-1);}
    else if top {corner=load8(dst-stride);}
    else if side {corner=load8(dst-1);}
    store8(a-1,corner);store8(l-1,corner);
    let i=0;
    while i<w {
        let v=127;
        if top {v=load8(dst-stride+vid_min(i,nx-1));}else if side {v=corner;}
        store8(a+i,v);i=i+1;
    }
    i=0;
    while i<h {
        let v=129;
        if side {v=load8(dst-1+stride*vid_min(i,ny-1));}else if top {v=corner;}
        store8(l+i,v);i=i+1;
    }
    if filtered {return av1d_filter_pred(d,dst,stride,w,h,a,l,load8(b+18));}
    if mode>=9 {return av1d_smooth(dst,stride,w,h,mode,a,l);}
    if mode>2 || load8(b+19+uv)!=3 {
        return av1d_direction(d,b,c,x,y,w,h,mode,a,l,dst,stride,top,side,nx,ny);
    }
    i=0;
    while i<h {
        if mode==1 {bytes_copy(dst,a,w);}else {bytes_fill(dst,load8(l+i),w);}
        dst=dst+stride;i=i+1;
    }
    return 1;
}
