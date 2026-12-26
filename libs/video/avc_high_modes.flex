// Rate-distortion decisions for progressive High Profile. Each wavefront
// row adapts a private CABAC model for estimating bit costs. The winning
// syntax is coded once in raster order with uninterrupted slice contexts.
import "avc_high_syntax.flex";
import "avc_high_transform.flex";
import "avc_high_motion.flex";
import "avc_modes.flex";

// A 1024-byte record has the type biased by one, eight (dx,dy) pairs
// from offset 8 and 27*16 signed 16-bit levels from offset 136. Nonzero
// counts, intra directions and final motion fields live in the picture.
// PCM instead uses the existing 384-byte packed tile at offset 4.
fn avch_pack_levels(dst,p,n) {
    while n {
        store64(dst,(load64(p)&65535)|((load64(p+8)&65535)<<16)|
                    ((load64(p+16)&65535)<<32)|(load64(p+24)<<48));
        dst=dst+8;p=p+32;n=n-4;
    }
    return 0;
}
fn avch_unpack_levels(dst,p,n) {
    while n {
        let word=load64(p);
        store64(dst,(word<<48)>>48);store64(dst+8,(word<<32)>>48);
        store64(dst+16,(word<<16)>>48);store64(dst+24,word>>48);
        p=p+8;dst=dst+32;n=n-4;
    }
    return 0;
}
fn avch_record(record,t,diffs,coeff,cbp) {
    store8(record,t+1);
    if t<0 {return 1;}
    if t<23 {bytes_copy(record+8,diffs,128);}
    let p=record+136;
    if cbp&15 {avch_pack_levels(p,coeff,256);}
    if cbp&32 {avch_pack_levels(p+512,coeff+2048,128);}
    if t>=24 {avch_pack_levels(p+768,coeff+3072,16);}
    if cbp&48 {avch_pack_levels(p+800,coeff+3200,32);}
    return 1;
}
fn avch_load_levels(coeff,record,t,cbp) {
    let p=record+136;
    if cbp&15 {avch_unpack_levels(coeff,p,256);}
    if cbp&32 {avch_unpack_levels(coeff+2048,p+512,128);}
    if t>=24 {avch_unpack_levels(coeff+3072,p+768,16);}
    if cbp&48 {avch_unpack_levels(coeff+3200,p+800,32);}
    return 1;
}

// Per-worker state: 1152 incoming contexts and range, 1632 best model,
// 2112 trial arithmetic state, 3160 best score, 3168 output record,
// 3176..3256 current macroblock addresses and coordinates,
// 3264 P-skip vector, 3280 prediction backup, 3536 initial CABAC model,
// 4608 inverse scratch,
// 8064 MVDs, 8192 search scratch, 16384 best mode and reconstructed tile.
fn avch_trial(e,t,cbp,tr8) {
    let m=load64(e+3176);let p=load64(e+3184);let kind=load64(e+48);
    let b=load64(e+8);let col=load64(e+3232);let row=load64(e+3240);let cols=load64(e+3248);
    store8(m+3,tr8);store8(m+28,cbp);store8(m+29,0);
    store8(m+30,(t<0)+2*(kind==3 && t<=0)+4*(t>=24));
    let c=e+2112;bytes_copy(c,e+1152,472);store64(c+472,0);
    if !avch_syntax(c,b,m,p,col,row,cols,kind,t,e+8064,b+256) {return 0;}
    avch_continue(c);
    // Fractional bit estimate from the initial and final interval widths.
    // The full renormalization count is exact for this model.
    let units=(load64(c+472)<<8)+load64(e+1152+464)-load64(c+464);
    let score=(units*load64(e+104))>>8;
    if score>=load64(e+3160) {return 1;}
    let y=load64(e+3200);let u=load64(e+3208);let v=load64(e+3216);
    score=score+(avce_distortion(y,u,v,cols*16,load64(e+3224))<<8);
    if score<load64(e+3160) {
        store64(e+3160,score);bytes_copy(e+1632,c,472);
        let best=e+16384;
        bytes_copy(best,m,32);bytes_copy(best+32,p,16);bytes_copy(best+48,load64(e+3192),384);
        avce_pack(best+432,y,u,v,cols*16);
        avch_record(load64(e+3168),t,e+8064,b+256,cbp);
    }
    return 1;
}
fn avch_intra(e,b,m,p,col,row,cols,y,u,v,delta) {
    let s=cols*16;let lambda=load64(e+96);let work=e+4608;
    avc_mv_intra(load64(b+200),col,row,cols);store8(m+2,1);bytes_fill(p,2,16);
    let chroma=avce_pred8(u+delta,u,v,s>>1,col,row);
    store8(m+31,(load8(m+1)<<2)|chroma);
    let cc=avce_chroma(b,work,e+448,m,u+delta,u,v,s,1);
    let type=24+avce_pred16(y+delta,y,s,col,row);
    let cbp=avce_luma(b,work,e+384,m,y+delta,y,s,1);
    if !avch_trial(e,type,cbp|cc,0) {return 0;}
    if load64(e+3160)<=10*load64(e+104) {return 1;}
    // Each smaller luma prediction reconstructs its blocks in syntax
    // order. The chroma prediction and levels stay valid across trials.
    cbp=avch_luma8(b,work,e+512,m,p,y,delta,col,row,cols,lambda,1);
    if !avch_trial(e,23,cbp|cc,1) {return 0;}
    if load64(e+3160)<=16*load64(e+104) {return 1;}
    cbp=avce_intra4(b,work,e+384,m,p,y+delta,y,col,row,cols,lambda);
    return avch_trial(e,23,cbp|cc,0);
}
fn avch_restore_luma(y,s,src) {
    let i=0;
    while i<16 {
        store64(y,load64(src));store64(y+8,load64(src+8));
        src=src+16;y=y+s;i=i+1;
    }
    return 0;
}
fn avch_predictor_trial(e,t,skip) {
    bytes_fill(load64(e+3176)+4,0,24);
    if !skip {return avch_trial(e,t,0,0);}
    if load64(e+48)==3 {return avch_trial(e,-1,0,0);}
    // P-skip has no coded MVD. Keep the ordinary predictor's difference
    // intact for a competing residual trial at the same displacement.
    let cell=load64(e+3192);let mv=load64(cell);
    avc_mv_fill(cell,0,4,4,mv&0xffffffffffff);
    let ok=avch_trial(e,-1,0,0);
    avc_mv_fill(cell,0,4,4,mv);return ok;
}
// Return zero for a skip, positive SAD+1 for a coded candidate and
// negative for failure. The 4x4 and 8x8 trials use identical predictions.
fn avch_inter(e,t) {
    let b=load64(e+8);let col=load64(e+3232);let row=load64(e+3240);let cols=load64(e+3248);
    let m=load64(e+3176);let y=load64(e+3200);let u=load64(e+3208);let v=load64(e+3216);
    let s=16*cols;let delta=load64(e+3224);let work=e+4608;let kind=load64(e+48);
    if !avc_inter(b,col,row,cols,load64(e+3256),y,u,v) {return -1;}
    let sad=avce_me_sad(y,y+delta,s,s,16,16,65536);
    let chroma=avce_me_sad(u,u+delta,s>>1,s>>1,8,8,16384)+
               avce_me_sad(v,v+delta,s>>1,s>>1,8,8,16384);
    let mv=load64(load64(e+3192));
    let skip=!t && (kind==3 || !((mv^load64(e+3264))&0xffffffff0000));
    // A small residual can cost more to signal than the distortion it
    // removes. Compare against keeping the unmodified prediction.
    let plain=sad+chroma<256*load64(e+96);
    if plain {
        if !avch_predictor_trial(e,t,skip) {return -1;}
        if !sad && !chroma {return !skip;}
    }
    let cc=0;let cbp=0;
    if chroma {cc=avce_chroma(b,work,e+448,m,u+delta,u,v,s,0);}
    else {bytes_fill(m+20,0,8);}
    if sad {
        avc_crop(e+3280,y,s,16,16);
        cbp=avce_luma(b,work,e+384,m,y+delta,y,s,0);
    }else {bytes_fill(m+4,0,16);}
    if !(cbp|cc) {
        if !plain && !avch_predictor_trial(e,t,skip) {return -1;}
        if skip {return 0;}
    }else if !avch_trial(e,t,cbp|cc,0) {
        return -1;
    }
    if sad {
        if cbp {avch_restore_luma(y,s,e+3280);}
        cbp=avch_luma8(b,work,e+512,m,0,y,delta,col,row,cols,0,0);
        if cbp && !avch_trial(e,t,cbp|cc,1) {return -1;}
    }
    return sad+chroma+1;
}

fn avch_p_modes(e,b,cell,col,row,cols,rows) {
    let skip=avc_mv_predict(b,cols,4*col,4*row,4,4,0,1,1);
    store64(e+3264,skip);
    let t=0;let best=999999;let seed=skip;
    while t<=3 {
        let w=4-2*(t>=2);let h=4-2*(t&1);
        bytes_fill(cell,0,384);let i=0;
        while i<16/(w*h) {
            let x=(i*w)&3;let y=((i*w)>>2)*h;
            let v=avch_search(e,b,cols,rows,4*col+x,4*row+y,w,h,0,i,seed);
            avc_mv_fill(cell+24*x+96*y,0,w,h,v);i=i+1;
        }
        let sad=avch_inter(e,t);
        if sad<=0 {return sad;}
        best=vid_min(sad,best);
        if !t {
            if sad<=256+96*load64(e+96) {return sad;}
            seed=load64(cell);
        }
        t=t+1;
    }
    return best;
}
fn avch_b_modes(e,b,cell,col,row,cols,rows) {
    // Temporal direct projects the future P's colocated motion onto
    // both reference pictures. It is also the predictor for B-skip.
    if !avc_mv_direct(b,4*col,4*row,cols,15) {return -1;}
    let best=avch_inter(e,0);if best<=0 {return best;}
    let a=avch_search(e,b,cols,rows,4*col,4*row,4,4,0,0,load64(cell));
    let d=avch_search(e,b,cols,rows,4*col,4*row,4,4,1,0,load64(cell+12));
    // Each list has a separately searched quarter-sample vector. Try
    // their POC-weighted combination and each single direction to cover
    // newly visible or occluded areas.
    avc_mv_fill(cell,0,4,4,a);avc_mv_fill(cell,1,4,4,d);
    best=vid_min(best,avch_inter(e,3));
    avc_mv_fill(cell,1,4,4,64);best=vid_min(best,avch_inter(e,1));
    avc_mv_fill(cell,0,4,4,64);avc_mv_fill(cell,1,4,4,d);
    best=vid_min(best,avch_inter(e,2));
    let lambda=load64(e+96);
    if best>256+96*lambda {
        // First test independent quadrants. Only refine the two longer
        // partition shapes when the split meaningfully reduces SAD.
        let whole=best;let shape=3;
        while shape>=1 {
            let w=4-2*(shape>=2);let h=4-2*(shape&1);
            let t=avch_b_split(e,b,cell,col,row,cols,rows,w,h,a,d);
            best=vid_min(best,avch_inter(e,t));
            if best<0 {return -1;}
            if shape==3 && best+24*lambda>=whole {return best;}
            shape=shape-1;
        }
    }
    return best;
}
fn avch_mb(e,b,index,cols,rows,record) {
    let col=index%cols;let row=index/cols;let s=16*cols;let area=s*16*rows;
    let frame=load64(b+176);let delta=load64(b+184)-frame;
    let y=frame+16*(row*s+col);let u=frame+area+8*(row*(s>>1)+col);let v=u+area/4;
    let m=load64(b+192)+32*index;let p=load64(b+208)+16*index;
    let cell=load64(b+200)+384*index;let kind=load64(e+48);
    let pcm=3090*load64(e+104);
    store64(e+3160,pcm);store64(e+3168,record);store64(e+3176,m);store64(e+3184,p);
    store64(e+3192,cell);store64(e+3200,y);store64(e+3208,u);store64(e+3216,v);
    store64(e+3224,delta);store64(e+3232,col);store64(e+3240,row);
    store64(e+3248,cols);store64(e+3256,rows);
    store8(m,load64(e+16));store8(m+1,load64(e+496));store8(m+31,load64(e+496)<<2);
    let sad=0;
    if kind==2 {sad=avch_p_modes(e,b,cell,col,row,cols,rows);}
    if kind==3 {sad=avch_b_modes(e,b,cell,col,row,cols,rows);}
    if sad<0 {return 0;}
    if kind==1 || sad>640+128*load64(e+96) {
        if !avch_intra(e,b,m,p,col,row,cols,y,u,v,delta) {return 0;}
    }
    if load64(e+3160)==pcm {
        // Bound very dense regions by coding the source tile verbatim.
        let c=e+2112;bytes_copy(c,e+1152,472);store64(c+472,0);
        avch_type(c,kind,m,col,row,cols,48,0);bytes_copy(e+1152,c,460);
        store64(e+1152+464,508);
        avce_pcm(b,record,m,p,col,row,cols,y,u,v,delta);store8(record,49);
        return 1;
    }
    bytes_copy(e+1152,e+1632,472);
    return avce_restore(e+16384,m,p,cell,y,u,v,s);
}
