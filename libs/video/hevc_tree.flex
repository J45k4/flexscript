// QP prediction is local to the CTU. At a CTU boundary, substitute the
// last QP in coding order. WPP resets this value to SliceQpY on each row.
fn hevc_quant_group(b,x,y) {
    let mask=(1<<hevc_ctb_log(b))-1;
    let left=load64(b+752);let top=left;
    if x&mask {left=load8(hevc_meta(b,x-1,y)+3)-12;}
    if y&mask {top=load8(hevc_meta(b,x,y-1)+3)-12;}
    store64(b+752,(left+top+1)>>1);store64(b+760,0);
    return 1;
}
fn hevc_qp_delta(b) {
    let v=hevc_bin(b,9);
    if v {
        while v<5 && hevc_bin(b,10) {v=v+1;}
        if v==5 {
            let k=0;
            while hevc_bypass(b) {
                k=k+1;if k>4 {return hevc_fail(b);}
            }
            v=v+(1<<k)-1+hevc_bypass_n(b,k);
        }
        if hevc_bypass(b) {v=-v;}
    }
    let off=6*(hevc_depth(b)-8);
    if v< -26-off/2 || v>25+off/2 {return hevc_fail(b);}
    let qp=(load64(b+752)+v+52+2*off)%(52+off)-off;
    store64(b+752,qp);store64(b+760,1);
    return !hevc_error(b);
}
fn hevc_mark_tu(b,x,y,n,cbf) {
    let i=0;
    while i<n {
        let p=hevc_meta(b,x,y+i);let j=0;
        while j<n {
            let flags=(cbf<<5)|((i==0)<<3)|((j==0)<<2);
            store8(p+2,load8(p+2)|flags);store8(p+5,1);
            j=j+4;p=p+8;
        }
        i=i+4;
    }
    return 1;
}
fn hevc_transform_unit(b,x,y,lg,idx,intra,chroma,bypass,cb,cr,luma) {
    if (luma || cb || cr) && load64(b+344) && !load64(b+760) && !hevc_qp_delta(b) {return 0;}
    let qp=load64(b+752);let off=6*(hevc_depth(b)-8);
    let mode=0;
    if intra {
        mode=load8(hevc_meta(b,x,y)+4);
        hevc_predict(b,0,x,y,lg,mode);
    }
    if luma && !hevc_residual(b,0,x,y,lg,intra,mode,qp+off,bypass) {return 0;}
    hevc_mark_tu(b,x,y,1<<lg,luma);
    // Four 4x4 luma TUs share the single chroma TU of their 8x8 parent.
    if lg==2 {
        if idx!=3 {return !hevc_error(b);}
        x=x-4;y=y-4;
    }else {lg=lg-1;}
    x=x>>1;y=y>>1;
    let c=1;
    while c<=2 {
        if intra {hevc_predict(b,c,x,y,lg,chroma);}
        if (c==1 && cb) || (c==2 && cr) {
            let qpi=hevc_clip(qp+load64(b+584+8*c),-off,57);
            let qpc=hevc_chroma_qp(qpi)+off;
            if !hevc_residual(b,c,x,y,lg,intra,chroma,qpc,bypass) {return 0;}
        }
        c=c+1;
    }
    return !hevc_error(b);
}
fn hevc_transform_tree(b,x,y,lg,depth,idx,intra,chroma,bypass,force,max,cb,cr) {
    let split=lg>load64(b+96) || (!depth && force);
    if !split && lg>load64(b+88) && depth<max {split=hevc_bin(b,37+5-lg);}
    if lg>2 {
        if !depth || cb {cb=hevc_bin(b,42+depth);}
        if !depth || cr {cr=hevc_bin(b,42+depth);}
    }
    if hevc_error(b) {return 0;}
    if split {
        let half=1<<(lg-1);let i=0;
        while i<4 {
            let u=x+(i&1)*half;let v=y+(i>>1)*half;
            if !hevc_transform_tree(b,u,v,lg-1,depth+1,i,intra,chroma,bypass,0,max,cb,cr) {return 0;}
            i=i+1;
        }
        return 1;
    }
    let luma=1;
    if intra || depth || cb || cr {luma=hevc_bin(b,40+(depth==0));}
    return hevc_transform_unit(b,x,y,lg,idx,intra,chroma,bypass,cb,cr,luma);
}

// H.265 table 9-45. Partitions are numbered 2Nx2N, 2NxN, Nx2N,
// NxN, 2NxnU, 2NxnD, nLx2N, nRx2N.
fn hevc_part_mode(b,lg,intra) {
    let min=lg==load64(b+80);
    if (intra && !min) || hevc_bin(b,13) {return 0;}
    if intra {return 3;}
    let horizontal=hevc_bin(b,14);
    if !min && load64(b+120) && !hevc_bin(b,16) {
        return 6-2*horizontal+hevc_bypass(b);
    }
    if horizontal {return 1;}
    if min && lg>3 && !hevc_bin(b,15) {return 3;}
    return 2;
}
fn hevc_mark_cu(b,x,y,n,depth,skip,bypass,empty) {
    let qp=load64(b+752)+12;
    let i=0;
    while i<n {
        let p=hevc_meta(b,x,y+i);let j=0;
        while j<n {
            let flags=load8(p+2)|(bypass<<6);
            if empty {flags=flags|((i==0)<<3)|((j==0)<<2);}
            store8(p,depth);store8(p+1,skip);store8(p+2,flags);
            store8(p+3,qp);store8(p+5,1);
            j=j+4;p=p+8;
        }
        i=i+4;
    }
    return !hevc_error(b);
}
fn hevc_coding_unit(b,x,y,lg,depth) {
    let bypass=load64(b+392) && hevc_bin(b,5);
    let skip=0;let intra=hevc_slice_type(b)==2;
    if !intra {
        let left=x && load8(hevc_meta(b,x-1,y)+1);
        let top=y && load8(hevc_meta(b,x,y-1)+1);
        skip=hevc_bin(b,6+left+top);
        if !skip {intra=hevc_bin(b,12);}
    }
    let part=0;let chroma=0;let root=1;
    if !skip {part=hevc_part_mode(b,lg,intra);}
    if intra {chroma=hevc_intra_modes(b,x,y,lg,part!=0);}
    else {
        let merge=hevc_inter(b,x,y,lg,part,skip);if !merge {return 0;}
        root=!skip && (merge==2 || hevc_bin(b,36));
    }
    if root {
        let max=load64(b+104+8*intra)+(intra && part);
        let force=part && (intra || !max);
        if !hevc_transform_tree(b,x,y,lg,0,0,intra,chroma,bypass,force,max,0,0) {return 0;}
    }
    return hevc_mark_cu(b,x,y,1<<lg,depth,skip,bypass,!root);
}
fn hevc_quadtree(b,x,y,lg,depth) {
    let size=1<<lg;
    let split=x+size>hevc_width(b) || y+size>hevc_height(b);
    if !split && lg>load64(b+80) {
        let left=x && load8(hevc_meta(b,x-1,y))>depth;
        let top=y && load8(hevc_meta(b,x,y-1))>depth;
        split=hevc_bin(b,2+left+top);
    }
    if hevc_error(b) {return 0;}
    let qg=load64(b+344);
    if qg && (lg==qg || (!split && lg>qg)) {hevc_quant_group(b,x,y);}
    if !split {return hevc_coding_unit(b,x,y,lg,depth);}
    if lg<=load64(b+80) {return 0;}
    let half=size>>1;let i=0;
    while i<4 {
        let u=x+(i&1)*half;let v=y+(i>>1)*half;
        if u<hevc_width(b) && v<hevc_height(b) &&
           !hevc_quadtree(b,u,v,lg-1,depth+1) {return 0;}
        i=i+1;
    }
    return 1;
}
fn hevc_ctu(b,x,y,lg,last) {
    return hevc_sao_read(b,x,y) && hevc_quadtree(b,x,y,lg,0) &&
           hevc_terminate(b)==last && !hevc_error(b);
}
fn hevc_slice_data(b,p) {
    let wpp=load64(b+400);let cols=load64(b+536);let rows=load64(b+544);
    let lg=hevc_ctb_log(b);let row=0;
    while row<rows {
        if !row || wpp {
            let bytes=load64(b+26624+8*row);
            if !row || cols==1 {
                if !hevc_cabac_init(b,load64(b+728),load64(b+584)) {return 0;}
            }else if !hevc_cabac_restore(b) {return 0;}
            if !hevc_cabac_start(b,p,bytes) {return 0;}
            p=p+bytes;store64(b+752,load64(b+584));
        }
        let col=0;
        while col<cols {
            let last=col==cols-1 && row==rows-1;
            if !hevc_ctu(b,col<<lg,row<<lg,lg,last) {return 0;}
            if wpp && col==1 {hevc_cabac_save(b);}
            col=col+1;
        }
        if wpp && row<rows-1 {
            if !hevc_terminate(b) || !load8(p-1) || !hevc_cabac_end(b) {return 0;}
        }
        row=row+1;
    }
    return hevc_cabac_end(b);
}
