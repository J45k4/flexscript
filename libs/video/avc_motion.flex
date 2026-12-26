// H.264 frame motion, sections 7.3.5, 8.4.1 and 9.3. Coordinates and
// partition sizes below are in 4x4 luma units. One MB has 16 raster cells.
import "avc_bits.flex";
import "avc_cabac.flex";

// Two 12-byte list records per cell. The first eight bytes of each hold
// ref_idx+1 (low 6 bits), ready (bit 6), direct (bit 7), picture ID,
// signed 16-bit x and y, then |mvd_x| and |mvd_y| saturated at 33.
// Reference syntax precedes MVD syntax. A parsed index can already supply
// a CABAC context while its vector is still unavailable for prediction.
fn avc_mv_cell(mvs,x,y,cols) {
    if x<0 || y<0 || x>=4*cols {return 0;}
    return mvs+384*((y>>2)*cols+(x>>2))+24*((y&3)*4+(x&3));
}
fn avc_mv_word(cell,l) {if cell {return load64(cell+12*l);}return 0;}
fn avc_mv_ref(cell,l) {return (avc_mv_word(cell,l)&63)-1;}
fn avc_mv_id(cell,l) {return (avc_mv_word(cell,l)>>8)&255;}
fn avc_mv_dx(v) {return (v<<32)>>48;}
fn avc_mv_dy(v) {return (v<<16)>>48;}
fn avc_mv_x(cell,l) {return avc_mv_dx(avc_mv_word(cell,l));}
fn avc_mv_y(cell,l) {return avc_mv_dy(avc_mv_word(cell,l));}
fn avc_mv_xy(x,y) {return ((x&65535)<<16)|((y&65535)<<32);}
fn avc_mv_fill(p,l,w,h,v) {
    p=p+12*l;
    while h {
        let i=0;
        while i<w {store64(p+24*i,v);i=i+1;}
        p=p+96;h=h-1;
    }
    return 1;
}
fn avc_mv_intra(mvs,mbx,mby,cols) {
    let p=mvs+384*(mby*cols+mbx);
    avc_mv_fill(p,0,4,4,64);
    return avc_mv_fill(p,1,4,4,64);
}
fn avc_mv_info(b,l,idx) {
    let id=load64(b+6144+1024*l+32*idx+16);
    if id<=0 || id>17 {return avc_fail(b);}
    return (idx+1)|(id<<8);
}
// Earlier slices are unavailable for both vector prediction and CABAC
// contexts, but their fields must survive for deblocking and later pictures.
fn avc_mv_neighbour(b,x,y,cols) {
    let mvs=load64(b+200);let p=avc_mv_cell(mvs,x,y,cols);
    if p<mvs+384*load64(b+4056) {return 0;}
    return p;
}
fn avc_mv_ready(b,x,y,cols,l) {
    let v=avc_mv_word(avc_mv_neighbour(b,x,y,cols),l);
    if v&64 {return v;}return 0;
}
fn avc_mv_median(a,b,c) {
    if a>b {let t=a;a=b;b=t;}
    if c<a {return a;}
    if c<b {return c;}
    return b;
}
fn avc_mv_zero(v) {
    return !v || ((v&63)==1 && !avc_mv_dx(v) && !avc_mv_dy(v));
}

// "ref" is biased by one. Zero asks for spatial direct's lowest available
// reference index. Return just the biased index and predicted components.
fn avc_mv_predict(b,cols,x,y,w,h,l,ref,skip) {
    let a=avc_mv_ready(b,x-1,y,cols,l);
    let top=avc_mv_ready(b,x,y-1,cols,l);
    if skip && (avc_mv_zero(a) || avc_mv_zero(top)) {return 1;}
    // Only unavailable C falls back to D. Intra and the unused list of
    // a unidirectional neighbour are available with index -1 and MV zero.
    let c=avc_mv_ready(b,x+w,y-1,cols,l);
    if !c {c=avc_mv_ready(b,x-1,y-1,cols,l);}
    if !top && !c {top=a;c=a;}
    let ra=a&63;let rt=top&63;let rc=c&63;
    if !ref {
        ref=ra;
        if rt && (!ref || rt<ref) {ref=rt;}
        if rc && (!ref || rc<ref) {ref=rc;}
        if !ref {return 0;}
    }
    let pick=0;
    if w==4 && h==2 {
        if y&2 {pick=a;}else {pick=top;}
    }
    if w==2 && h==4 {
        if x&2 {pick=c;}else {pick=a;}
    }
    if (pick&63)!=ref {
        pick=0;
        if (ra==ref)+(rt==ref)+(rc==ref)==1 {
            if ra==ref {pick=a;}else if rt==ref {pick=top;}else {pick=c;}
        }
    }
    if pick {return ref|avc_mv_xy(avc_mv_dx(pick),avc_mv_dy(pick));}
    let dx=avc_mv_median(avc_mv_dx(a),avc_mv_dx(top),avc_mv_dx(c));
    let dy=avc_mv_median(avc_mv_dy(a),avc_mv_dy(top),avc_mv_dy(c));
    return ref|avc_mv_xy(dx,dy);
}

fn avc_mv_clip_poc(x) {if x< -128 {return -128;}if x>127 {return 127;}return x;}
fn avc_mv_scale(poc,poc0,poc1) {
    let td=avc_mv_clip_poc(poc1-poc0);
    if !td {return 256;}
    let tb=avc_mv_clip_poc(poc-poc0);
    let half=td/2;if half<0 {half=0-half;}
    let tx=(16384+half)/td;
    let scale=(tb*tx+32)>>6;
    if scale< -1024 {return -1024;}if scale>1023 {return 1023;}
    return scale;
}
// A colocated index belongs to the other picture's list. Match its
// saved picture ID to the first occurrence in this picture's L0.
// Intra colocated blocks infer zero motion and index zero on both lists.
fn avc_mv_temporal(b,dst,co,w,flags) {
    let idx=0;let x=0;let y=0;let dx=0;let dy=0;
    if co&63 {
        let id=(co>>8)&255;let n=load64(b+3728);
        while idx<n && load64(b+6144+32*idx+16)!=id {idx=idx+1;}
        if idx==n {return avc_fail(b);}
        let s=avc_mv_scale(load64(b+3904),load64(b+6144+32*idx+24),load64(b+7168+24));
        x=avc_mv_dx(co);y=avc_mv_dy(co);
        dx=(s*x+128)>>8;dy=(s*y+128)>>8;
    }
    avc_mv_fill(dst,0,w,w,flags|avc_mv_info(b,0,idx)|avc_mv_xy(dx,dy));
    avc_mv_fill(dst,1,w,w,flags|avc_mv_info(b,1,0)|avc_mv_xy(dx-x,dy-y));
    return !avc_error(b);
}
fn avc_mv_direct(b,x,y,cols,mask) {
    let mvs=load64(b+200);let mb=avc_mv_cell(mvs,x,y,cols);
    let co=load64(b+7168+8);if co<=0 {return avc_fail(b);}
    co=co+(mb-mvs);
    let spatial=load64(b+3896);let w=1+load64(b+3888);
    // In a mixed B_8x8, each list becomes ready in decoding order.
    let flags=128;if mask==15 {flags=192;}
    let p=0;let q=0;
    if spatial {
        // All direct quadrants share the macroblock's spatial predictor.
        // Only the colocated zero test varies among the quadrants.
        p=avc_mv_predict(b,cols,x,y,4,4,0,0,0);
        q=avc_mv_predict(b,cols,x,y,4,4,1,0,0);
        if !p && !q {p=1;q=1;}
        if p {p=p|avc_mv_info(b,0,(p&63)-1);}
        if q {q=q|avc_mv_info(b,1,(q&63)-1);}
    }
    let r=0;
    while r<4 {
        let c=0;
        while c<4 {
            if mask&(1<<((r&2)+(c>>1))) {
                let dst=mb+24*(4*r+c);let src=co+24*(4*r+c);
                // Inference uses the four outside corners (4x4 block
                // indices 0,5,10,15 in quadrant scan order).
                if w==2 {src=co+24*(12*(r>>1)+3*(c>>1));}
                let col=avc_mv_word(src,0);
                if !(col&63) {col=avc_mv_word(src,1);}
                if spatial {
                    let a=p;let d=q;
                    let dx=avc_mv_dx(col);let dy=avc_mv_dy(col);
                    if (col&63)==1 && dx>= -1 && dx<=1 && dy>= -1 && dy<=1 {
                        if (a&63)==1 {a=a&65535;}
                        if (d&63)==1 {d=d&65535;}
                    }
                    avc_mv_fill(dst,0,w,w,flags|a);
                    avc_mv_fill(dst,1,w,w,flags|d);
                }else if !avc_mv_temporal(b,dst,col,w,flags) {return 0;}
            }
            c=c+w;
        }
        r=r+w;
    }
    return !avc_error(b);
}

// sub_mb_type binarizations for P and B (tables 9-37 and 9-38).
fn avc_mv_sub(b,kind) {
    if !load64(b+3880) {return avc_ue(b);}
    if kind==2 {
        if avc_cab_bin(b,21) {return 0;}
        if !avc_cab_bin(b,22) {return 1;}
        return 3-avc_cab_bin(b,23);
    }
    if !avc_cab_bin(b,36) {return 0;}
    if !avc_cab_bin(b,37) {return 1+avc_cab_bin(b,39);}
    let base=3;
    if avc_cab_bin(b,38) {
        if avc_cab_bin(b,39) {return 11+avc_cab_bin(b,39);}
        base=7;
    }
    let high=avc_cab_bin(b,39);
    return base+2*high+avc_cab_bin(b,39);
}
fn avc_mv_ref_ctx(p,l) {
    let v=avc_mv_word(p,l);
    return !(v&128) && (v&63)>1;
}
fn avc_mv_index(b,cols,x,y,l,n) {
    if n==1 {return 0;}
    if !load64(b+3880) {
        if n==2 {return 1-avc_bit(b);}
        return avc_ue(b);
    }
    let a=avc_mv_ref_ctx(avc_mv_neighbour(b,x-1,y,cols),l);
    let up=avc_mv_ref_ctx(avc_mv_neighbour(b,x,y-1,cols),l);
    let ctx=54+a+2*up;let idx=0;
    while avc_cab_bin(b,ctx) {
        idx=idx+1;if idx>=n || avc_error(b) {return avc_fail(b);}
        ctx=59;if idx==1 {ctx=58;}
    }
    return idx;
}
// UEG3. The first nine bins are regular, followed at magnitude nine
// by an order-three bypass suffix. Nonzero magnitudes have a bypass sign.
fn avc_mv_delta(b,base,sum) {
    if !load64(b+3880) {return avc_se(b);}
    let inc=(sum>=3)+(sum>32);
    if !avc_cab_bin(b,base+inc) {return 0;}
    let v=1;let ctx=base+3;
    while v<9 && avc_cab_bin(b,ctx) {
        v=v+1;if ctx<base+6 {ctx=ctx+1;}
    }
    if v==9 {
        let k=3;
        while avc_cab_bypass(b) {
            v=v+(1<<k);k=k+1;
            if k>14 || avc_error(b) {return avc_fail(b);}
        }
        while k {k=k-1;v=v+(avc_cab_bypass(b)<<k);}
    }
    if avc_cab_bypass(b) {return 0-v;}
    return v;
}
fn avc_mv_abs33(v) {if v<0 {v=0-v;}if v>33 {return 33;}return v;}
fn avc_mv_part(b,mvs,cols,x,y,w,h,l,info,skip) {
    let dx=0;let dy=0;
    if !skip {
        let a=avc_mv_word(avc_mv_neighbour(b,x-1,y,cols),l);
        let up=avc_mv_word(avc_mv_neighbour(b,x,y-1,cols),l);
        dx=avc_mv_delta(b,40,((a>>48)&255)+((up>>48)&255));
        dy=avc_mv_delta(b,47,((a>>56)&255)+((up>>56)&255));
        if avc_error(b) || dx< -32768 || dx>32767 || dy< -32768 || dy>32767 {return avc_fail(b);}
    }
    let pred=avc_mv_predict(b,cols,x,y,w,h,l,info&63,skip);
    let v=info|64|avc_mv_xy(avc_mv_dx(pred)+dx,avc_mv_dy(pred)+dy);
    v=v|(avc_mv_abs33(dx)<<48)|(avc_mv_abs33(dy)<<56);
    return avc_mv_fill(avc_mv_cell(mvs,x,y,cols),l,w,h,v);
}

// Visit subpartitions in raster order within this partition. Delay the
// ready bit on precomputed direct vectors until their turn on each list,
// so an earlier 4x4's above-right neighbour still falls back to D.
fn avc_mv_partition(b,mvs,cols,x,y,w,h,l,mode,shape) {
    let dst=avc_mv_cell(mvs,x,y,cols);
    if !mode {
        let j=0;
        while j<4 {
            let p=dst+12*l+24*(j&1)+96*(j>>1);
            store8(p,load8(p)|64);j=j+1;
        }
        return 1;
    }
    if !(mode&(1<<l)) {return avc_mv_fill(dst,l,w,h,64);}
    let info=avc_mv_word(dst,l);
    let sw=w-(shape>>1);let sh=h-(shape&1);
    let r=0;
    while r<h {
        let c=0;
        while c<w {
            if !avc_mv_part(b,mvs,cols,x+c,y+r,sw,sh,l,info,0) {return 0;}
            c=c+sw;
        }
        r=r+sh;
    }
    return 1;
}

// 0 failure, 1 decoded with a partition smaller than 8x8, 2 eligible
// for transform_size_8x8_flag (subject to the caller's CBP and PPS).
fn avc_motion(b,kind,t,col,row,cols) {
    let mvs=load64(b+200);let x=4*col;let y=4*row;
    let n=load64(b+3728);let m=load64(b+3912);
    if avc_error(b) || mvs<=0 || col<0 || col>=cols || row<0 || t< -1 ||
       (load64(b+56) && row>=load64(b+56)) || (load64(b+3888)&-2) ||
       n<1 || n>32 || (kind!=2 && kind!=3) || (kind==2 && t>4) ||
       (kind==3 && (t>22 || m<1 || m>32)) {return avc_fail(b);}
    if kind==2 && t<0 {
        let info=avc_mv_info(b,0,0);if !info {return 0;}
        avc_mv_part(b,mvs,cols,x,y,4,4,0,info,1);
        return 2;
    }
    if kind==3 && t<=0 {
        if !avc_mv_direct(b,x,y,cols,15) {return 0;}
        return 1+load64(b+3888);
    }
    // Two bits per partition for list use (L0=1, L1=2, Bi=3, Direct=0).
    // Shape bits reduce height and/or width of an 8x8 by one 4x4 unit.
    let modes=1;let shapes=0;let direct=0;let parts=1;let w=4;let h=4;
    let i=0;
    if (kind==2 && t>=3) || t==22 {
        modes=0;parts=4;w=2;h=2;
        while i<4 {
            let sub=avc_mv_sub(b,kind);
            if avc_error(b) || sub>12 || (kind==2 && sub>3) {return avc_fail(b);}
            let mode=1;let shape=sub;
            if kind==3 {
                if sub<=3 {mode=sub;shape=0;}
                else if sub<=9 {mode=(sub>>1)-1;shape=1+(sub&1);}
                else {mode=sub-9;shape=3;}
                if !mode {direct=direct|(1<<i);}
            }
            modes=modes|(mode<<(2*i));shapes=shapes|(shape<<(2*i));i=i+1;
        }
    }else if kind==2 {
        if t {parts=2;modes=5;if t==1 {h=2;}else {w=2;}}
    }else if t<=3 {modes=t;}
    else {
        // Table 7-14, successive 16x8 and 8x16 pairs share their lists.
        parts=2;if t&1 {w=2;}else {h=2;}
        let k=(t-4)>>1;
        modes=(load8("121212333"+k)-48)|((load8("122133123"+k)-48)<<2);
    }
    // Both lists' indices precede all motion differences. Fill the entire
    // partition so left and upper ref_idx contexts can read its far edge.
    let l=0;
    while l<kind-1 {
        i=0;
        while i<parts {
            if modes&(1<<(2*i+l)) {
                let px=x+((i*w)&3);let py=y+((i*w)>>2)*h;let idx=0;
                if kind!=2 || t!=4 {idx=avc_mv_index(b,cols,px,py,l,n);}
                if avc_error(b) || idx>=n {return avc_fail(b);}
                let info=avc_mv_info(b,l,idx);if !info {return 0;}
                avc_mv_fill(avc_mv_cell(mvs,px,py,cols),l,w,h,info);
            }
            i=i+1;
        }
        l=l+1;n=m;
    }
    if direct && !avc_mv_direct(b,x,y,cols,direct) {return 0;}
    let result=2;if shapes || (direct && !load64(b+3888)) {result=1;}
    if direct==15 {return result;}
    l=0;
    while l<kind-1 {
        i=0;
        while i<parts {
            let px=x+((i*w)&3);let py=y+((i*w)>>2)*h;
            let mode=(modes>>(2*i))&3;let shape=(shapes>>(2*i))&3;
            if !avc_mv_partition(b,mvs,cols,px,py,w,h,l,mode,shape) {return 0;}
            i=i+1;
        }
        l=l+1;
    }
    return result;
}
