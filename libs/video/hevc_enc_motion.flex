// Single-reference P prediction. Motion vectors use the decoder's signed
// quarter-luma-sample representation, including for eighth-sample chroma.
// Search state (byte offsets within e+13504):
// 0 best cost, 8 vector, 16 SAD, 24 lambda, 32..71 merge candidates,
// 72..87 AMVP candidates, 88 source, 96 collocated reference samples,
// 104 byte stride, 112 size, 120/128 x/y, 136/144 last in-bounds origin,
// 256..2303 direct-mapped cache of full-pixel trials.
fn hevce_merge_index(m,v) {
    let i=0;
    while i<5 {
        if v==load64(m+32+8*i) {return i;}
        i=i+1;
    }
    return -1;
}
fn hevce_component_bits(d) {
    if !d {return 1;}
    return 3+2*word_high_bit(hevc_abs(d));
}
fn hevce_mvd_bits(v,pred) {
    return hevce_component_bits(hevc_ip_x(v)-hevc_ip_x(pred))+
           hevce_component_bits(hevc_ip_y(v)-hevc_ip_y(pred));
}
fn hevce_motion_bits(m,v) {
    let merge=hevce_merge_index(m,v);
    if merge>=0 {return vid_min(merge+1,4);}
    return 3+vid_min(hevce_mvd_bits(v,load64(m+72)),hevce_mvd_bits(v,load64(m+80)));
}
fn hevce_mvd(c,v) {
    if !v {return 1;}
    let a=hevc_abs(v);
    if a>=2 {
        // abs_mvd_minus2 is EG1. Its bias cancels the subtraction by two.
        let k=word_high_bit(a);
        hevce_bypass(c,(((1<<(k-1))-1)<<(k+1))|(a&((1<<k)-1)),2*k);
    }
    return hevce_bypass(c,v<0,1);
}
fn hevce_motion_syntax(c,m,v,merge,skip) {
    if !skip {hevce_bin(c,20,merge>=0);}
    if merge>=0 {
        hevce_bin(c,21,merge!=0);
        let i=1;
        while i<4 && i<=merge {
            hevce_bypass(c,i<merge,1);i=i+1;
        }
        return 1;
    }
    let a=load64(m+72);let d=load64(m+80);
    let flag=hevce_mvd_bits(v,d)<hevce_mvd_bits(v,a);
    if flag {a=d;}
    let dx=hevc_ip_x(v)-hevc_ip_x(a);let dy=hevc_ip_y(v)-hevc_ip_y(a);
    hevce_bin(c,31,dx!=0);hevce_bin(c,31,dy!=0);
    if dx {hevce_bin(c,33,hevc_abs(dx)>1);}
    if dy {hevce_bin(c,33,hevc_abs(dy)>1);}
    hevce_mvd(c,dx);hevce_mvd(c,dy);
    return hevce_bin(c,35,flag);
}
fn hevce_me_score(m,v,sad) {
    let cost=sad+load64(m+24)*hevce_motion_bits(m,v);
    if cost<load64(m) {
        store64(m,cost);store64(m+8,v);store64(m+16,sad);
    }
    return cost;
}
// Interior integer displacements are direct reads, with no interpolation
// buffer or copies. A cache collision simply causes another evaluation.
fn hevce_integer(m,dx,dy) {
    let x=load64(m+120)+dx;let y=load64(m+128)+dy;
    if x<0 || y<0 || x>load64(m+136) || y>load64(m+144) ||
       hevc_abs(dx)>64 || hevc_abs(dy)>64 {return 0;}
    let v=hevc_ip_pack(0,4*dx,4*dy);let slot=m+256+8*((dx+37*dy)&255);
    if load64(slot)==v {return 0;}
    store64(slot,v);
    let stride=load64(m+104);let ref=load64(m+96)+2*dx+stride*dy;
    let sad=hevce_sad(load64(m+88),ref,stride,load64(m+112));
    if sad<load64(m) {hevce_me_score(m,v,sad);}
    return 1;
}
// Fractional motion and spatial candidates outside the picture need the
// normative interpolation filters and edge extension used by the decoder.
fn hevce_trial(m,b,v) {
    let dx=hevc_ip_x(v);let dy=hevc_ip_y(v);
    let x=load64(m+120);let y=load64(m+128);let n=load64(m+112);
    if !((dx|dy)&3) && x+(dx>>2)>=0 && y+(dy>>2)>=0 &&
       x+(dx>>2)<=load64(m+136) && y+(dy>>2)<=load64(m+144) {
        return hevce_integer(m,dx>>2,dy>>2);
    }
    if v!=load64(m+8) && hevc_abs(dx)<=256 && hevc_abs(dy)<=256 {
        hevc_ip_predict(b,0,x,y,n,n,v,0);
        let sad=hevce_sad(load64(m+88),hevc_dst(b,0,x,y),load64(m+104),n);
        hevce_me_score(m,v,sad);
    }
    return 1;
}
fn hevce_diamond(m) {
    // Check nearby offsets from the original predictor before allowing
    // a coarse step to move the centre onto another edge or texture.
    let start=load64(m+8);let x=(hevc_ip_x(start)+2)>>2;let y=(hevc_ip_y(start)+2)>>2;
    let step=1;
    while step<=4 {
        hevce_integer(m,x-step,y);hevce_integer(m,x+step,y);
        hevce_integer(m,x,y-step);hevce_integer(m,x,y+step);
        step=2*step;
    }
    let rounds=0;
    while step && rounds<16 {
        let v=load64(m+8);let dx=(hevc_ip_x(v)+2)>>2;let dy=(hevc_ip_y(v)+2)>>2;
        hevce_integer(m,dx-step,dy);hevce_integer(m,dx+step,dy);
        hevce_integer(m,dx,dy-step);hevce_integer(m,dx,dy+step);
        if v==load64(m+8) {step=step>>1;}
        rounds=rounds+1;
    }
    return 1;
}
fn hevce_refine(m,b,step) {
    let v=load64(m+8);let dx=hevc_ip_x(v);let dy=hevc_ip_y(v);
    hevce_trial(m,b,hevc_ip_pack(0,dx-step,dy));
    hevce_trial(m,b,hevc_ip_pack(0,dx+step,dy));
    dx=hevc_ip_x(load64(m+8));
    hevce_trial(m,b,hevc_ip_pack(0,dx,dy-step));
    hevce_trial(m,b,hevc_ip_pack(0,dx,dy+step));
    return 1;
}
fn hevce_search(m,b,x,y,lg,lambda) {
    let n=1<<lg;let stride=2*hevc_width(b);
    store64(m,0x7fffffff);store64(m+8,0);store64(m+24,lambda);
    store64(m+88,hevce_src(b,0,x,y));store64(m+96,hevc_ref_dst(b,0,0,0,x,y));
    store64(m+104,stride);store64(m+112,n);
    store64(m+120,x);store64(m+128,y);
    store64(m+136,hevc_width(b)-n);store64(m+144,hevc_height(b)-n);
    bytes_fill(m+256,0,2048);
    let i=0;
    while i<5 {
        let cand=hevc_ip_merge(b,x,y,n,n,lg,0,0,i);
        store64(m+32+8*i,load64(cand));i=i+1;
    }
    store64(m+72,hevc_ip_amvp(b,x,y,n,n,0,0,0)|1);
    store64(m+80,hevc_ip_amvp(b,x,y,n,n,0,0,1)|1);
    hevce_integer(m,0,0);
    if load64(m)<=lambda {return load64(m);}
    i=0;
    while i<5 {
        let v=load64(m+32+8*i);
        if v!=1 {hevce_trial(m,b,v);}
        i=i+1;
    }
    // A collocated vector is a search hint only. The final candidate is
    // always expressible by spatial merge or an explicit coded difference.
    let p=hevc_ip_available(hevc_ref_mv(b,0,0,x+(n>>1),y+(n>>1)));
    if p {hevce_trial(m,b,(load64(p)&0xffffffff00000000)|1);}
    let threshold=n*n*lambda/2;
    if load64(m+16)>threshold {hevce_diamond(m);}
    if load64(m+16)>threshold {
        hevce_refine(m,b,2);hevce_refine(m,b,1);
    }
    return load64(m);
}
fn hevce_motion_predict(b,x,y,n,v) {
    hevc_ip_predict(b,0,x,y,n,n,v,0);
    hevc_ip_predict(b,1,x>>1,y>>1,n>>1,n>>1,v,0);
    hevc_ip_predict(b,2,x>>1,y>>1,n>>1,n>>1,v,0);
    return 1;
}
