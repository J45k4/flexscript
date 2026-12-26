// AV1 7.11.3.5 Warped_Filters. Phases 97..191 mirror 95..1.
fn av1d_warp_init(d) {
    let p=d+245760;
    av1d_filter_row(p+0,0,0,127,1,0,0,0,0);
    av1d_filter_row(p+64,0,-1,127,2,0,0,0,0);
    av1d_filter_row(p+128,1,-3,127,4,-1,0,0,0);
    av1d_filter_row(p+192,1,-4,126,6,-2,1,0,0);
    av1d_filter_row(p+256,1,-5,126,8,-3,1,0,0);
    av1d_filter_row(p+320,1,-6,125,11,-4,1,0,0);
    av1d_filter_row(p+384,1,-7,124,13,-4,1,0,0);
    av1d_filter_row(p+448,2,-8,123,15,-5,1,0,0);
    av1d_filter_row(p+512,2,-9,122,18,-6,1,0,0);
    av1d_filter_row(p+576,2,-10,121,20,-6,1,0,0);
    av1d_filter_row(p+640,2,-11,120,22,-7,2,0,0);
    av1d_filter_row(p+704,2,-12,119,25,-8,2,0,0);
    av1d_filter_row(p+768,3,-13,117,27,-8,2,0,0);
    av1d_filter_row(p+832,3,-13,116,29,-9,2,0,0);
    av1d_filter_row(p+896,3,-14,114,32,-10,3,0,0);
    av1d_filter_row(p+960,3,-15,113,35,-10,2,0,0);
    av1d_filter_row(p+1024,3,-15,111,37,-11,3,0,0);
    av1d_filter_row(p+1088,3,-16,109,40,-11,3,0,0);
    av1d_filter_row(p+1152,3,-16,108,42,-12,3,0,0);
    av1d_filter_row(p+1216,4,-17,106,45,-13,3,0,0);
    av1d_filter_row(p+1280,4,-17,104,47,-13,3,0,0);
    av1d_filter_row(p+1344,4,-17,102,50,-14,3,0,0);
    av1d_filter_row(p+1408,4,-17,100,52,-14,3,0,0);
    av1d_filter_row(p+1472,4,-18,98,55,-15,4,0,0);
    av1d_filter_row(p+1536,4,-18,96,58,-15,3,0,0);
    av1d_filter_row(p+1600,4,-18,94,60,-16,4,0,0);
    av1d_filter_row(p+1664,4,-18,91,63,-16,4,0,0);
    av1d_filter_row(p+1728,4,-18,89,65,-16,4,0,0);
    av1d_filter_row(p+1792,4,-18,87,68,-17,4,0,0);
    av1d_filter_row(p+1856,4,-18,85,70,-17,4,0,0);
    av1d_filter_row(p+1920,4,-18,82,73,-17,4,0,0);
    av1d_filter_row(p+1984,4,-18,80,75,-17,4,0,0);
    av1d_filter_row(p+2048,4,-18,78,78,-18,4,0,0);
    av1d_filter_row(p+2112,4,-17,75,80,-18,4,0,0);
    av1d_filter_row(p+2176,4,-17,73,82,-18,4,0,0);
    av1d_filter_row(p+2240,4,-17,70,85,-18,4,0,0);
    av1d_filter_row(p+2304,4,-17,68,87,-18,4,0,0);
    av1d_filter_row(p+2368,4,-16,65,89,-18,4,0,0);
    av1d_filter_row(p+2432,4,-16,63,91,-18,4,0,0);
    av1d_filter_row(p+2496,4,-16,60,94,-18,4,0,0);
    av1d_filter_row(p+2560,3,-15,58,96,-18,4,0,0);
    av1d_filter_row(p+2624,4,-15,55,98,-18,4,0,0);
    av1d_filter_row(p+2688,3,-14,52,100,-17,4,0,0);
    av1d_filter_row(p+2752,3,-14,50,102,-17,4,0,0);
    av1d_filter_row(p+2816,3,-13,47,104,-17,4,0,0);
    av1d_filter_row(p+2880,3,-13,45,106,-17,4,0,0);
    av1d_filter_row(p+2944,3,-12,42,108,-16,3,0,0);
    av1d_filter_row(p+3008,3,-11,40,109,-16,3,0,0);
    av1d_filter_row(p+3072,3,-11,37,111,-15,3,0,0);
    av1d_filter_row(p+3136,2,-10,35,113,-15,3,0,0);
    av1d_filter_row(p+3200,3,-10,32,114,-14,3,0,0);
    av1d_filter_row(p+3264,2,-9,29,116,-13,3,0,0);
    av1d_filter_row(p+3328,2,-8,27,117,-13,3,0,0);
    av1d_filter_row(p+3392,2,-8,25,119,-12,2,0,0);
    av1d_filter_row(p+3456,2,-7,22,120,-11,2,0,0);
    av1d_filter_row(p+3520,1,-6,20,121,-10,2,0,0);
    av1d_filter_row(p+3584,1,-6,18,122,-9,2,0,0);
    av1d_filter_row(p+3648,1,-5,15,123,-8,2,0,0);
    av1d_filter_row(p+3712,1,-4,13,124,-7,1,0,0);
    av1d_filter_row(p+3776,1,-4,11,125,-6,1,0,0);
    av1d_filter_row(p+3840,1,-3,8,126,-5,1,0,0);
    av1d_filter_row(p+3904,1,-2,6,126,-4,1,0,0);
    av1d_filter_row(p+3968,0,-1,4,127,-3,1,0,0);
    av1d_filter_row(p+4032,0,0,2,127,-1,0,0,0);
    av1d_filter_row(p+4096,0,0,0,127,1,0,0,0);
    av1d_filter_row(p+4160,0,0,-1,127,2,0,0,0);
    av1d_filter_row(p+4224,0,1,-3,127,4,-2,1,0);
    av1d_filter_row(p+4288,0,1,-5,127,6,-2,1,0);
    av1d_filter_row(p+4352,0,2,-6,126,8,-3,1,0);
    av1d_filter_row(p+4416,-1,2,-7,126,11,-4,2,-1);
    av1d_filter_row(p+4480,-1,3,-8,125,13,-5,2,-1);
    av1d_filter_row(p+4544,-1,3,-10,124,16,-6,3,-1);
    av1d_filter_row(p+4608,-1,4,-11,123,18,-7,3,-1);
    av1d_filter_row(p+4672,-1,4,-12,122,20,-7,3,-1);
    av1d_filter_row(p+4736,-1,4,-13,121,23,-8,3,-1);
    av1d_filter_row(p+4800,-2,5,-14,120,25,-9,4,-1);
    av1d_filter_row(p+4864,-1,5,-15,119,27,-10,4,-1);
    av1d_filter_row(p+4928,-1,5,-16,118,30,-11,4,-1);
    av1d_filter_row(p+4992,-2,6,-17,116,33,-12,5,-1);
    av1d_filter_row(p+5056,-2,6,-17,114,35,-12,5,-1);
    av1d_filter_row(p+5120,-2,6,-18,113,38,-13,5,-1);
    av1d_filter_row(p+5184,-2,7,-19,111,41,-14,6,-2);
    av1d_filter_row(p+5248,-2,7,-19,110,43,-15,6,-2);
    av1d_filter_row(p+5312,-2,7,-20,108,46,-15,6,-2);
    av1d_filter_row(p+5376,-2,7,-20,106,49,-16,6,-2);
    av1d_filter_row(p+5440,-2,7,-21,104,51,-16,7,-2);
    av1d_filter_row(p+5504,-2,7,-21,102,54,-17,7,-2);
    av1d_filter_row(p+5568,-2,8,-21,100,56,-18,7,-2);
    av1d_filter_row(p+5632,-2,8,-22,98,59,-18,7,-2);
    av1d_filter_row(p+5696,-2,8,-22,96,62,-19,7,-2);
    av1d_filter_row(p+5760,-2,8,-22,94,64,-19,7,-2);
    av1d_filter_row(p+5824,-2,8,-22,91,67,-20,8,-2);
    av1d_filter_row(p+5888,-2,8,-22,89,69,-20,8,-2);
    av1d_filter_row(p+5952,-2,8,-22,87,72,-21,8,-2);
    av1d_filter_row(p+6016,-2,8,-21,84,74,-21,8,-2);
    av1d_filter_row(p+6080,-2,8,-22,82,77,-21,8,-2);
    av1d_filter_row(p+6144,-2,8,-21,79,79,-21,8,-2);
    let i=97;
    while i<192 {
        let j=0;
        while j<8 {
            store64(p+64*i+8*j,load64(p+64*(192-i)+8*(7-j)));j=j+1;
        }
        i=i+1;
    }
    bytes_copy(p+64*192,p+64*191,64);return 1;
}
// Scan the directly adjacent blocks as specified in section 7.10.4.
// Keep the first outlier as a fallback until a closer sample replaces it.
fn av1d_warp_sample(d,b,s,x,y) {
    if load64(s)>=8 || !av1d_inside(d,x,y) {return 1;}
    let m=av1d_mi(d,x,y);
    if load8(m+4)!=load8(b+4) || load8(m+3) {return 1;}
    let mv=bytes_load32(m+12);let cur=bytes_load32(b+12);
    let dx=av1d_mvx(mv)-av1d_mvx(cur);let dy=av1d_mvy(mv)-av1d_mvy(cur);
    let valid=av1d_abs(dx)+av1d_abs(dy)<=av1d_clip(av1d_max(load8(b),load8(b+1)),16,112);
    store64(s,load64(s)+1);if !valid && load64(s)>1 {return 1;}
    let w=load8(m);let h=load8(m+1);let q=s+16+32*load64(s+8);
    store64(q,(x&(-w))+w/2-1);store64(q+8,(y&(-h))+h/2-1);
    store64(q+16,dx);store64(q+24,dy);
    if valid {store64(s+8,load64(s+8)+1);}
    return 1;
}
fn av1d_warp_samples(d,b,x,y) {
    let s=d+2560;store64(s,0);store64(s+8,0);
    let w=load8(b);let h=load8(b+1);let tl=1;let tr=1;
    if y>av1d_y0(d) {
        let span=load8(av1d_above(d,x,y));let i=0;
        if w<=span {
            let start=x&(span-1);
            if start {tl=0;}if span-start>w {tr=0;}
        }
        while i<w && x+i<av1d_cols(d) && load64(s)<8 {
            let step=load8(av1d_above(d,x+i,y));if !step {return av1d_fail(d);}
            av1d_warp_sample(d,b,s,x+i,y-4);i=i+step;
        }
    }
    if x>av1d_x0(d) {
        let span=load8(av1d_left(d,x,y)+1);let i=0;
        if h<=span && (y&(span-1)) {tl=0;}
        while i<h && y+i<av1d_rows(d) && load64(s)<8 {
            let step=load8(av1d_left(d,x,y+i)+1);if !step {return av1d_fail(d);}
            av1d_warp_sample(d,b,s,x-4,y+i);i=i+step;
        }
    }
    if tl {av1d_warp_sample(d,b,s,x-4,y-4);}
    if tr && av1d_max(w,h)<=64 {av1d_warp_sample(d,b,s,x+w,y-4);}
    if load64(s) && !load64(s+8) {store64(s+8,1);}
    return load64(s+8);
}

// The 257 normative Div_Lut entries are exactly round(2^22 / (256+f)).
fn av1d_warp_reciprocal(v,n) {
    let e=av1d_abs(v)-(1<<n);let f=0;
    if n>8 {f=(e+(1<<(n-9)))>>(n-8);}else {f=e<<(8-n);}
    let factor=(4194304+((256+f)>>1))/(256+f);
    if v<0 {return -factor;}return factor;
}
fn av1d_shear_value(v) {return av1d_signed_round(av1d_clamp16(v),6)*64;}
fn av1d_shear(p) {
    let xx=load64(p+16);let xy=load64(p+24);let yx=load64(p+32);let yy=load64(p+40);
    let n=word_high_bit(xx);let r=av1d_warp_reciprocal(xx,n);
    let a=av1d_shear_value(xx-65536);let b=av1d_shear_value(xy);
    let c=av1d_shear_value(av1d_signed_round((yx<<16)*r,n+14));
    let e=av1d_shear_value(yy-av1d_signed_round(xy*yx*r,n+14)-65536);
    if 4*av1d_abs(a)+7*av1d_abs(b)>=65536 || 4*(av1d_abs(c)+av1d_abs(e))>=65536 {return 0;}
    store64(p+48,a);store64(p+56,b);store64(p+64,c);store64(p+72,e);return 1;
}
fn av1d_ls_product(a,b) {return ((a*b)>>2)+a+b;}
fn av1d_ls_value(v,r,n,center) {
    let result=v*r;
    if n>0 {result=av1d_signed_round(result,n);}else {result=result<<(-n);}
    return av1d_clip(result,center-8191,center+8191);
}
// Solve the regularized 2x2 least squares system about the block center.
// Singular or out-of-range models fall back to ordinary interpolation.
fn av1d_estimate_warp(d,b,x,y,w,h) {
    let mx=x+w/2-1;let my=y+h/2-1;
    let a=0;let cross=0;let c=0;let bx=0;let by=0;let cx=0;let cy=0;
    let q=d+2576;let end=q+32*load64(d+2568);
    while q<end {
        let dx=load64(q+16);let dy=load64(q+24);
        if av1d_abs(dx)<256 && av1d_abs(dy)<256 {
            let sx=(load64(q)-mx)*8;let sy=(load64(q+8)-my)*8;dx=dx+sx;dy=dy+sy;
            a=a+av1d_ls_product(sx,sx)+8;cross=cross+av1d_ls_product(sx,sy)+4;
            c=c+av1d_ls_product(sy,sy)+8;
            bx=bx+av1d_ls_product(sx,dx)+8;by=by+av1d_ls_product(sy,dx)+4;
            cx=cx+av1d_ls_product(sx,dy)+4;cy=cy+av1d_ls_product(sy,dy)+8;
        }
        q=q+32;
    }
    let det=a*c-cross*cross;if !det {return 0;}
    let n=word_high_bit(av1d_abs(det));let r=av1d_warp_reciprocal(det,n);n=n-2;
    let xx=av1d_ls_value(c*bx-cross*by,r,n,65536);
    let xy=av1d_ls_value(a*by-cross*bx,r,n,0);
    let yx=av1d_ls_value(c*cx-cross*cy,r,n,0);
    let yy=av1d_ls_value(a*cy-cross*cx,r,n,65536);
    let mv=bytes_load32(b+12);let p=d+2848;
    let vx=av1d_mvx(mv)*8192-mx*(xx-65536)-my*xy;
    let vy=av1d_mvy(mv)*8192-mx*yx-my*(yy-65536);
    store64(p,av1d_clip(vx,-8388608,8388607));store64(p+8,av1d_clip(vy,-8388608,8388607));
    store64(p+16,xx);store64(p+24,xy);store64(p+32,yx);store64(p+40,yy);
    return av1d_shear(p);
}
fn av1d_warp_tile(d,p,dst,src,stride,uv,x,y,width,height,pair) {
    let cx=(x+4)<<uv;let cy=(y+4)<<uv;
    let dx=(load64(p+16)*cx+load64(p+24)*cy+load64(p))>>uv;
    let dy=(load64(p+32)*cx+load64(p+40)*cy+load64(p+8))>>uv;
    let ix=dx>>16;let iy=dy>>16;let sx=dx&65535;let sy=dy&65535;
    let a=load64(p+48);let b=load64(p+56);let g=load64(p+64);let e=load64(p+72);
    let temp=d+43008;let j=-7;
    while j<8 {
        let row=src+stride*av1d_clip(iy+j,0,height-1);let i=-4;
        while i<4 {
            let phase=((sx+a*i+b*j+512)>>10)+64;
            let f=d+245760+phase*64;let sum=0;let k=0;
            while k<8 {
                sum=sum+load64(f+8*k)*load8(row+av1d_clip(ix+i-3+k,0,width-1));k=k+1;
            }
            store64(temp,(sum+4)>>3);temp=temp+8;i=i+1;
        }
        j=j+1;
    }
    temp=d+43008;j=-4;
    while j<4 {
        let i=-4;
        while i<4 {
            let phase=((sy+g*i+e*j+512)>>10)+64;
            let f=d+245760+phase*64;let sum=0;let k=0;
            while k<8 {sum=sum+load64(f+8*k)*load64(temp+64*k);k=k+1;}
            if pair {store64(dst+8*(i+4),(sum+64)>>7);}
            else {store8(dst+i+4,av1d_sat((sum+1024)>>11));}
            temp=temp+8;i=i+1;
        }
        j=j+1;if pair {dst=dst+8*pair;}else {dst=dst+stride;}
    }
    return 1;
}
// A compound prediction keeps four fractional bits in a packed array
// of words. A single prediction writes directly into the destination.
fn av1d_warp(d,p,dst,src,stride,uv,x,y,w,h,width,height,pair) {
    let j=0;
    while j<h {
        let i=0;
        while i<w {
            let out=dst+j*stride+i;if pair {out=dst+8*(j*pair+i);}
            av1d_warp_tile(d,p,out,src,stride,uv,x+i,y+j,width,height,pair);i=i+8;
        }
        j=j+8;
    }
    return 1;
}
