// The per-block record starts with an MI entry. Following it are UV
// mode, chroma presence, filter-intra mode + 1, Y/UV angle delta + 3,
// block-size index, two CFL alphas, origin, reconstructed luma bounds,
// palette sizes and palette values.
fn av1d_size_index(w,h) {
    let k=word_high_bit(vid_min(w,h))-2;
    if w==h {return k*3;}
    if w==4*h || h==4*w {return 16+2*k+(w>h);}
    return 3*k+1+(w>h);
}
fn av1d_size_group(b) {return vid_min(3,word_high_bit(vid_min(load8(b),load8(b+1)))-2);}
fn av1d_block_mode(d,b,x,y) {
    let above=av1d_above(d,x,y);let left=av1d_left(d,x,y);
    let pre=load8(d+3844);
    if pre && !av1d_segment_block(d,b,x,y) {return 0;}
    let f=av1d_feature(d);
    let forced=pre && (load8(f+12) || load8(f+13) || load8(f+14));
    if !forced && load8(d+530) && load8(b)>=8 && load8(b+1)>=8 {
        let modes=(load8(above+11)&1)*(load8(above+4)>0)+(load8(left+11)&1)*(load8(left+4)>0);
        if av1d_symbol(d,AV1T_SKIP_MODE+24*modes,2) {
            store8(b+102,1);store8(b+2,1);
        }
    }
    let ctx=load8(above+2)+load8(left+2);
    if pre && load8(f+13) {store8(b+2,1);}
    else if !load8(b+102) {store8(b+2,av1d_symbol(d,AV1T_SKIP+24*ctx,2));}
    if !pre && load8(d+3840) && !av1d_segment_block(d,b,x,y) {return 0;}
    if !av1d_read_cdef(d,b,x,y) || !av1d_block_quant(d,b,x,y) {return 0;}
    if av1d_intrabc(d) && av1d_symbol(d,AV1D_INTRABC,2) {return av1d_copy_mode(d,b,x,y);}
    if !av1d_intra(d) {
        let a=!load8(above+4);let l=!load8(left+4);
        ctx=0;
        if x>av1d_x0(d) && y>av1d_y0(d) {ctx=(a||l)+2*(a&&l);}
        else if x>av1d_x0(d) {ctx=2*l;}
        else if y>av1d_y0(d) {ctx=2*a;}
        let inter=load8(b+102);
        if pre && load8(f+12) {inter=load8(f+12)>1;}
        else if pre && load8(f+14) {inter=1;}
        else if !inter {inter=av1d_symbol(d,AV1T_IS_INTER+24*ctx,2);}
        if inter {
            return av1d_inter_mode(d,b,above,left);
        }
    }
    return av1d_intra_mode(d,b,above,left);
}
fn av1d_store_block(d,b,x,y) {
    let end=y+load8(b+1);let w=load8(b);let other=av1d_second(b);
    while y<end {
        let m=av1d_mi(d,x,y);let i=0;
        while i<w {
            if other {bytes_store32(av1d_second_mv(d,m),bytes_load32(b+104));}
            store64(m,load64(b));store64(m+8,load64(b+8));m=m+16;i=i+4;
        }
        y=y+4;
    }
    return 1;
}
fn av1d_tx_neighbour(m,vertical,depth) {
    if !load8(m) {return 64*(!depth);}
    if load8(m+4) && (depth || load8(m+2)) {return load8(m+vertical);}
    return load8(m+6+vertical);
}
fn av1d_var_tx(d,b,x,y,w,h,depth) {
    if x>=av1d_cols(d) || y>=av1d_rows(d) {return 1;}
    let split=0;
    if (w>4 || h>4) && depth<2 {
        let size=vid_min(64,av1d_max(load8(b),load8(b+1)));
        let ctx=(size!=av1d_max(w,h))*3+(6-word_high_bit(size))*6;
        ctx=ctx+(av1d_tx_neighbour(av1d_above(d,x,y),0,0)<w);
        ctx=ctx+(av1d_tx_neighbour(av1d_left(d,x,y),1,0)<h);
        split=av1d_symbol(d,AV1T_TXFM_SPLIT+24*ctx,2);
    }
    if split {
        let sw=w>>(w>=h);let sh=h>>(h>=w);let j=0;
        while j<h {
            let i=0;
            while i<w {
                if !av1d_var_tx(d,b,x+i,y+j,sw,sh,depth+1) {return 0;}
                i=i+sw;
            }
            j=j+sh;
        }
    }else {
        let j=0;
        while j<h {
            let m=av1d_mi(d,x,y+j);let i=0;
            while i<w {store8(m+6,w);store8(m+7,h);m=m+16;i=i+4;}
            j=j+4;
        }
    }
    return !av1d_error(d);
}
fn av1d_transforms(d,b,x,y,w,h) {
    let tw=vid_min(64,w);let th=vid_min(64,h);
    let select=load8(d+522) && (tw>4 || th>4);
    if av1d_block_lossless(d) {tw=4;th=4;}
    else if select && !load8(b+4) {
        let above=av1d_tx_neighbour(av1d_above(d,x,y),0,1);
        let side=av1d_tx_neighbour(av1d_left(d,x,y),1,1);
        let ctx=(above>=tw)+(side>=th);let size=av1d_max(tw,th);let depth=0;
        if size==8 {depth=av1d_symbol(d,AV1T_TX_8X8+24*ctx,2);}
        else {depth=av1d_symbol(d,AV1T_TX_16X16+96*(word_high_bit(size)-4)+32*ctx,3);}
        while depth {
            let sw=tw>>(tw>=th);th=th>>(th>=tw);tw=sw;depth=depth-1;
        }
    }
    store8(b+6,tw);store8(b+7,th);
    if load8(b+4) {store8(b+11,112|load8(b+11));}
    else {store8(b+11,load8(b+16));}
    av1d_store_block(d,b,x,y);
    if select && load8(b+4) && !load8(b+2) && !av1d_block_lossless(d) {
        let j=0;
        while j<h {
            let i=0;
            while i<w {
                if !av1d_var_tx(d,b,x+i,y+j,tw,th,0) {return 0;}
                i=i+tw;
            }
            j=j+th;
        }
    }
    return !av1d_error(d);
}
fn av1d_inter_tree(d,b,x,y,w,h) {
    if x>=av1d_cols(d) || y>=av1d_rows(d) {return 1;}
    let m=av1d_mi(d,x,y);
    if w<=load8(m+6) && h<=load8(m+7) {return av1d_coefficients(d,b,0,x,y,w,h);}
    if w<=4 && h<=4 {return 0;}
    let sw=w>>(w>=h);let sh=h>>(h>=w);let j=0;
    while j<h {
        let i=0;
        while i<w {
            if !av1d_inter_tree(d,b,x+i,y+j,sw,sh) {return 0;}i=i+sw;
        }
        j=j+sh;
    }
    return 1;
}
fn av1d_plane(d,b,c,x,y,bw,bh) {
    let uv=c!=0;let inter=load8(b+4);let skip=load8(b+2);
    if uv {x=(x>>1)&(-4);y=(y>>1)&(-4);bw=av1d_max(4,bw>>1);bh=av1d_max(4,bh>>1);}
    if skip {
        bytes_fill(av1d_above_ctx(d,c,x),0,bw>>2);bytes_fill(av1d_left_ctx(d,c,y),0,bh>>2);
        if inter {return 1;}
    }
    if inter && !uv && !av1d_block_lossless(d) {return av1d_inter_tree(d,b,x,y,bw,bh);}
    let w=load8(b+6);let h=load8(b+7);
    if uv && !av1d_block_lossless(d) {w=vid_min(32,bw);h=vid_min(32,bh);}
    let ex=vid_min(x+bw,av1d_cols(d)>>uv);let ey=vid_min(y+bh,av1d_rows(d)>>uv);
    let j=y;
    while j<ey {
        let i=x;
        while i<ex {
            if !inter {
                if !av1d_predict(d,b,c,i,j,w,h) {return 0;}
                if !c {store64(b+56,i+w);store64(b+64,j+h);}
            }
            if !skip && !av1d_coefficients(d,b,c,i,j,w,h) {return 0;}
            if !inter {av1d_mark_recon(d,c,i,j,w,h);}
            i=i+w;
        }
        j=j+h;
    }
    return 1;
}
fn av1d_block(d,x,y,w,h) {
    if x>=av1d_x1(d) || y>=av1d_y1(d) {return 1;}
    let b=d+2080;bytes_fill(b,0,112);
    store8(b,w);store8(b+1,h);store64(b+40,x);store64(b+48,y);
    store8(b+17,(w>4 || (x&4)) && (h>4 || (y&4)));
    store8(b+21,av1d_size_index(w,h));
    if !av1d_block_mode(d,b,x,y) || av1d_error(d) {return 0;}
    if load8(d+514) && !av1d_palette_tokens(d,b,x,y,w,h) {return 0;}
    if !av1d_transforms(d,b,x,y,w,h) {return 0;}
    if load8(b+4) && !av1d_inter_predict(d,b,x,y,w,h) {return 0;}
    let j=0;
    while j<h {
        let i=0;
        while i<w {
            let c=0;
            while c<1+2*load8(b+17) {
                if !av1d_plane(d,b,c,x+i,y+j,vid_min(64,w),vid_min(64,h)) {return 0;}
                c=c+1;
            }
            i=i+64;
        }
        j=j+64;
    }
    return 1;
}
// Near an edge only a split or a half-block fits. The binary probability
// is the sum of masses of all outcomes mapping to a split (section 8.3.2).
fn av1d_edge_mass(p,cols,n) {
    let prob=0;
    if cols {
        prob=load64(p+32)-load64(p+8)+load64(p+56)-load64(p+40);
        if n!=128 {prob=prob+load64(p+72)-load64(p+64);}
    }else {
        prob=load64(p+8)-load64(p)+load64(p+48)-load64(p+16);
        if n!=128 {prob=prob+load64(p+64)-load64(p+56);}
    }
    return prob;
}
fn av1d_partition_code(d,x,y,n) {
    let cols=x+n/2<av1d_x1(d);let rows=y+n/2<av1d_y1(d);
    if !rows && !cols {return 3;}
    let ctx=(y>av1d_y0(d) && load8(av1d_above(d,x,y))<n);
    ctx=ctx+2*(x>av1d_x0(d) && load8(av1d_left(d,x,y)+1)<n);
    if n==8 {return av1d_symbol(d,AV1T_PARTITION_W8+40*ctx,4);}
    let off=AV1T_PARTITION_W16+352*(word_high_bit(n)-4)+88*ctx;let count=10;
    if n==128 {off=AV1D_PARTITION_W128+72*ctx;count=8;}
    if cols && rows {return av1d_symbol(d,off,count);}
    if av1d_bool(d,av1d_edge_mass(av1d_cdf(d)+off,cols,n)) {return 3;}
    if cols {return 1;}return 2;
}
fn av1d_partition(d,x,y,n) {
    if x>=av1d_x1(d) || y>=av1d_y1(d) {return 1;}
    let code=0;if n>=8 {code=av1d_partition_code(d,x,y,n);}
    if av1d_error(d) {return 0;}
    let half=n>>1;let r=x+half;let bot=y+half;
    if !code {return av1d_block(d,x,y,n,n);}
    if code==1 {return av1d_block(d,x,y,n,half) && av1d_block(d,x,bot,n,half);}
    if code==2 {return av1d_block(d,x,y,half,n) && av1d_block(d,r,y,half,n);}
    if code==3 {
        return av1d_partition(d,x,y,half) && av1d_partition(d,r,y,half) &&
               av1d_partition(d,x,bot,half) && av1d_partition(d,r,bot,half);
    }
    if code==4 {
        return av1d_block(d,x,y,half,half) && av1d_block(d,r,y,half,half) && av1d_block(d,x,bot,n,half);
    }
    if code==5 {
        return av1d_block(d,x,y,n,half) && av1d_block(d,x,bot,half,half) && av1d_block(d,r,bot,half,half);
    }
    if code==6 {
        return av1d_block(d,x,y,half,half) && av1d_block(d,x,bot,half,half) && av1d_block(d,r,y,half,n);
    }
    if code==7 {
        return av1d_block(d,x,y,half,n) && av1d_block(d,r,y,half,half) && av1d_block(d,r,bot,half,half);
    }
    let i=0;
    while i<n {
        if code==8 {if !av1d_block(d,x,y+i,n,n/4) {return 0;}}
        else if !av1d_block(d,x+i,y,n/4,n) {return 0;}
        i=i+n/4;
    }
    return 1;
}
