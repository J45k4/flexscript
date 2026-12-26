// The coding tree uses 32x32 CTUs, minimum 8x8 CUs, and a single TU
// for each full-size prediction. The 4:2:0 chroma TUs are half-size.
import "hevc_enc_input.flex";
import "hevc_enc_transform.flex";
import "hevc_enc_residual.flex";
import "hevc_enc_intra.flex";
import "hevc_enc_motion.flex";
import "hevc_enc_decide.flex";

fn hevce_q(e,c) {
    if !c {return e+1024;}
    return e+9344+2080*(c-1);
}
fn hevce_blocks(e,b,x,y,lg,intra) {
    let yflag=hevce_transform(b,hevce_q(e,0),0,x,y,lg,intra);
    let u=hevce_transform(b,hevce_q(e,1),1,x>>1,y>>1,lg-1,intra);
    let v=hevce_transform(b,hevce_q(e,2),2,x>>1,y>>1,lg-1,intra);
    return yflag+2*u+4*v;
}
fn hevce_tu(e,b,c,lg,intra,luma,chroma,cbf) {
    hevce_bin(c,42,(cbf>>1)&1);hevce_bin(c,42,cbf>>2);
    if intra || cbf&6 {hevce_bin(c,41,cbf&1);}
    let p=hevc_res_scratch(b);
    if cbf&1 {hevce_coeffs(c,p,hevce_q(e,0),lg,0,hevce_scan(lg,0,intra,luma));}
    let dir=hevce_scan(lg-1,1,intra,chroma);
    if cbf&2 {hevce_coeffs(c,p,hevce_q(e,1),lg-1,1,dir);}
    if cbf&4 {hevce_coeffs(c,p,hevce_q(e,2),lg-1,1,dir);}
    return !load64(c+56);
}
fn hevce_inter_syntax(e,b,c,m,v,merge,skipctx,lg,cbf) {
    let skip=merge>=0 && !cbf;
    hevce_bin(c,skipctx,skip);
    if !skip {hevce_bin(c,12,0);hevce_bin(c,13,1);}
    hevce_motion_syntax(c,m,v,merge,skip);
    if merge<0 {hevce_bin(c,36,cbf!=0);}
    if cbf {return hevce_tu(e,b,c,lg,0,0,0,cbf);}
    return !load64(c+56);
}
fn hevce_inter_cu(e,b,c,x,y,lg,skipctx) {
    let m=e+13504;let n=1<<lg;let v=load64(m+8);
    let merge=hevce_merge_index(m,v);
    hevce_motion_predict(b,x,y,n,v);
    let lambda=load64(e+104);let error=0x7fffffff;
    if load64(m+16)<=2*n*n*load64(e+96) {error=hevce_distortion(b,x,y,n);}
    let cbf=0;
    if error {cbf=hevce_blocks(e,b,x,y,lg,0);}
    if cbf && 8*error<=lambda*n*n {
        // A few barely significant coefficients can cost more than the
        // reduction in error. Compare the actual CABAC payloads, using
        // space past the decoder's motion interpolation buffers.
        let t=hevc_inter_scratch(b)+110592;
        let coded=hevce_branch(c,t,10240);let empty=hevce_branch(c,t+10240,2048);
        if !hevce_inter_syntax(e,b,coded,m,v,merge,skipctx,lg,cbf) ||
           !hevce_inter_syntax(e,b,empty,m,v,merge,skipctx,lg,0) {return 0;}
        let extra=hevce_bits_used(c,coded)-hevce_bits_used(c,empty);
        if lambda*extra>=16*(error-hevce_distortion(b,x,y,n)) {
            coded=empty;cbf=0;hevce_motion_predict(b,x,y,n,v);
        }
        if !hevce_commit_branch(c,coded) {return 0;}
    }else if !hevce_inter_syntax(e,b,c,m,v,merge,skipctx,lg,cbf) {return 0;}
    hevc_ip_store(b,x,y,n,n,v,0);
    if cbf {hevc_mark_tu(b,x,y,n,cbf&1);}
    return hevc_mark_cu(b,x,y,n,5-lg,merge>=0 && !cbf,0,!cbf);
}
fn hevce_cu(e,b,c,x,y,lg) {
    let n=1<<lg;let lambda=load64(e+96);
    let skipctx=0;let inter=0x7fffffff;
    if hevc_slice_type(b)!=2 {
        let left=x && load8(hevc_meta(b,x-1,y)+1);
        let top=y && load8(hevc_meta(b,x,y-1)+1);
        skipctx=6+left+top;
        inter=hevce_search(e+13504,b,x,y,lg,lambda);
        if inter<=n*n*lambda {return hevce_inter_cu(e,b,c,x,y,lg,skipctx);}
    }
    let mpm=hevce_mpm(b,x,y);
    let best=hevce_intra_search(b,x,y,lg,mpm,lambda);
    if inter<=(best>>8)+4*lambda {return hevce_inter_cu(e,b,c,x,y,lg,skipctx);}
    let luma=best&255;
    let chroma=hevce_chroma_search(b,x>>1,y>>1,lg-1,luma,lambda)&255;
    if skipctx {hevce_bin(c,skipctx,0);hevce_bin(c,12,1);}
    if lg==3 {hevce_bin(c,13,1);}
    hevce_luma_mode(c,mpm,luma);hevce_chroma_mode(c,luma,chroma);
    hevc_predict(b,0,x,y,lg,luma);
    hevc_predict(b,1,x>>1,y>>1,lg-1,chroma);
    hevc_predict(b,2,x>>1,y>>1,lg-1,chroma);
    let cbf=hevce_blocks(e,b,x,y,lg,1);
    if !hevce_tu(e,b,c,lg,1,luma,chroma,cbf) {return 0;}
    hevce_mark_intra(b,x,y,n,luma);hevc_mark_tu(b,x,y,n,cbf&1);
    return hevc_mark_cu(b,x,y,n,5-lg,0,0,0);
}
fn hevce_children(e,b,c,x,y,lg) {
    let d=1<<(lg-1);let i=0;
    while i<4 {
        let u=x+(i&1)*d;let v=y+(i>>1)*d;
        if u<hevc_width(b) && v<hevc_height(b) && !hevce_tree(e,b,c,u,v,lg-1) {return 0;}
        i=i+1;
    }
    return 1;
}
fn hevce_tree(e,b,c,x,y,lg) {
    if lg==3 {return hevce_cu(e,b,c,x,y,lg);}
    let size=1<<lg;let depth=5-lg;
    if x+size>hevc_width(b) || y+size>hevc_height(b) {
        return hevce_children(e,b,c,x,y,lg);
    }
    let left=x && load8(hevc_meta(b,x-1,y))>depth;
    let top=y && load8(hevc_meta(b,x,y-1))>depth;
    let ctx=2+left+top;let scratch=e+16384;
    if lg==4 {scratch=e+40960;}
    let bytes=1024+8*size*size;
    let leaf=hevce_branch(c,scratch,bytes);
    hevce_bin(leaf,ctx,0);
    if !hevce_cu(e,b,leaf,x,y,lg) {return 0;}
    // A skip or almost empty transform rarely benefits from four new
    // prediction units. Keep this fast path for stationary backgrounds.
    let bits=hevce_bits_used(c,leaf);
    if bits<=16 {return hevce_commit_branch(c,leaf);}
    let lambda=load64(e+104);
    let cost=16*hevce_distortion(b,x,y,size)+lambda*bits;
    let saved=scratch+2*bytes;
    hevce_save_cu(b,saved,x,y,size,0);
    let split=hevce_branch(c,scratch+bytes,bytes);
    hevce_bin(split,ctx,1);
    if !hevce_children(e,b,split,x,y,lg) {return 0;}
    let rate=lambda*hevce_bits_used(c,split);
    if rate<cost && rate+16*hevce_distortion(b,x,y,size)<cost {
        return hevce_commit_branch(c,split);
    }
    hevce_save_cu(b,saved,x,y,size,1);
    return hevce_commit_branch(c,leaf);
}
fn hevce_picture(e,b,c) {
    let y=0;
    while y<hevc_height(b) {
        let x=0;
        while x<hevc_width(b) {
            if !hevce_tree(e,b,c,x,y,5) {return 0;}
            let last=x+32>=hevc_width(b) && y+32>=hevc_height(b);
            let len=hevce_terminate(c,last);
            if last || !len {return len;}
            x=x+32;
        }
        y=y+32;
    }
    return 0;
}
