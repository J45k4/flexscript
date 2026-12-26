// HEVC intra direction prediction and signaling for one 2Nx2N PU.
// Pack the three most probable modes in prediction order. A neighbour
// above the CTU row is unavailable for mode prediction even though its
// reconstructed samples are available to the directional predictor.
fn hevce_mpm(b,x,y) {
    let a=hevc_mpm_neighbor(b,x-1,y);let d=1;
    if y&((1<<hevc_ctb_log(b))-1) {d=hevc_mpm_neighbor(b,x,y-1);}
    let f=26;
    if a==d {
        if a<2 {a=0;d=1;}
        else {d=2+((a+29)&31);f=2+((a-1)&31);}
    }else if a && d {f=0;}
    else if a!=1 && d!=1 {f=1;}
    return a|(d<<8)|(f<<16);
}
fn hevce_mode_bits(mpm,mode) {
    if mode==(mpm&255) {return 2;}
    if mode==((mpm>>8)&255) || mode==(mpm>>16) {return 3;}
    return 6;
}
fn hevce_luma_mode(c,mpm,mode) {
    let a=mpm&255;let d=(mpm>>8)&255;let f=mpm>>16;
    let prev=mode==a || mode==d || mode==f;
    hevce_bin(c,17,prev);
    if !prev {return hevce_bypass(c,mode-(mode>a)-(mode>d)-(mode>f),5);}
    if mode==a {return hevce_bypass(c,0,1);}
    return hevce_bypass(c,2+(mode==f),2);
}
fn hevce_chroma_mode(c,luma,mode) {
    hevce_bin(c,18,luma!=mode);
    if mode==luma {return 1;}
    if mode==34 {mode=luma;}
    return hevce_bypass(c,(mode==26)+2*(mode==10)+3*(mode==1),2);
}
fn hevce_prediction(b,dst,stride,lg,mode,p,smooth,luma) {
    let n=1<<lg;let filter=luma && n<32;
    if luma && mode!=1 {
        let threshold=0;
        if lg==3 {threshold=7;}else if lg==4 {threshold=1;}
        if vid_min(hevc_abs(mode-10),hevc_abs(mode-26))>threshold {p=smooth;}
    }
    if !mode {return hevc_planar(dst,stride,p,n,lg);}
    if mode==1 {return hevc_dc(dst,stride,p,n,lg,filter);}
    return hevc_angular(b,dst,stride,p,n,mode,filter);
}
fn hevce_intra_cost(b,src,dst,stride,lg,mode,mpm,lambda) {
    hevce_prediction(b,dst,stride,lg,mode,b+35328,b+38912,1);
    let sad=hevce_sad(src,dst,stride,1<<lg);
    return ((sad+lambda*hevce_mode_bits(mpm,mode))<<8)|mode;
}
// Search planar, DC and every fourth angular direction. Include the
// predicted modes and refine the best angular direction at half steps.
// Return the rate-adjusted luma SAD above the low mode byte.
fn hevce_intra_search(b,x,y,lg,mpm,lambda) {
    let n=1<<lg;let src=hevce_src(b,0,x,y);let dst=hevc_dst(b,0,x,y);
    let stride=2*hevc_width(b);let p=b+35328;let smooth=b+38912;
    hevc_border(b,0,x,y,n,p);
    bytes_copy(smooth-16*n,p-16*n,32*n+8);hevc_smooth(b,smooth,n,0);
    let best=hevce_intra_cost(b,src,dst,stride,lg,0,mpm,lambda);
    if (!x && !y) || (best>>8)<=2*lambda {return best;}
    best=vid_min(best,hevce_intra_cost(b,src,dst,stride,lg,1,mpm,lambda));
    let mode=2;let angular=0x7fffffff;
    while mode<=34 {
        angular=vid_min(angular,hevce_intra_cost(b,src,dst,stride,lg,mode,mpm,lambda));
        mode=mode+4;
    }
    let i=0;
    while i<3 {
        mode=(mpm>>(8*i))&255;
        if mode>=2 && (mode&3)!=2 {
            angular=vid_min(angular,hevce_intra_cost(b,src,dst,stride,lg,mode,mpm,lambda));
        }
        i=i+1;
    }
    let step=2;
    while step {
        let center=angular&255;
        if center-step>=2 {
            angular=vid_min(angular,hevce_intra_cost(b,src,dst,stride,lg,center-step,mpm,lambda));
        }
        if center+step<=34 {
            angular=vid_min(angular,hevce_intra_cost(b,src,dst,stride,lg,center+step,mpm,lambda));
        }
        step=step>>1;
    }
    return vid_min(best,angular);
}
// Chroma has a shared direction for Cb and Cr. Evaluate derived mode,
// then the four explicit codes, including the mode-34 substitution.
fn hevce_chroma_search(b,x,y,lg,luma,lambda) {
    let n=1<<lg;let stride=hevc_width(b);
    let u=hevce_src(b,1,x,y);let v=hevce_src(b,2,x,y);
    let du=hevc_dst(b,1,x,y);let dv=hevc_dst(b,2,x,y);
    let pu=hevc_border(b,1,x,y,n,b+35328);
    let pv=hevc_border(b,2,x,y,n,b+38912);
    let best=0x7fffffff;let i=0;
    while i<5 {
        let mode=luma;
        if i {
            mode=26*(i==2)+10*(i==3)+(i==4);
            if mode==luma {mode=34;}
        }
        hevce_prediction(b,du,stride,lg,mode,pu,0,0);
        hevce_prediction(b,dv,stride,lg,mode,pv,0,0);
        let sad=hevce_sad(u,du,stride,n)+hevce_sad(v,dv,stride,n);
        best=vid_min(best,((sad+lambda*2*(i!=0))<<8)|mode);
        if !i && (!sad || (!x && !y)) {return best;}
        i=i+1;
    }
    return best;
}
fn hevce_mark_intra(b,x,y,n,mode) {
    let i=0;
    while i<n {
        let m=hevc_meta(b,x,y+i);let j=0;
        while j<n {
            store8(m+2,16|(j==0)|((i==0)<<1));store8(m+4,mode);
            m=m+8;j=j+4;
        }
        i=i+4;
    }
    return 1;
}
