// One LAST reference, no order hints, temporal candidates or compound
// predictors. Keep full-pixel vectors in two signed 16-bit components.
// Syntax is in eighths of a pixel, with precision signalled to quarters.
import "av1_enc_bits.flex";

fn av1e_mv(x,y) {return (x&65535)|((y&65535)<<16);}
fn av1e_dx(mv) {return ((mv&65535)^32768)-32768;}
fn av1e_dy(mv) {return ((mv>>16)^32768)-32768;}

// Scratch at 512 holds the distinct count, followed by new_mv, ref_mv
// and drl_mode contexts. 544 is the predictor and 552 the chosen vector.
// 560..576 hold search state. 640 and 704 hold eight vectors and weights.
// At 8x8 the spatial MV scan visits a single point on each row or
// column. Every candidate has weight 4. All inter neighbors name LAST,
// so the extra search cannot find additional distinct vectors.
fn av1e_candidate(e,idx) {
    let flag=load8(load64(e+152)+idx);
    if !(flag&2) {return 0;}
    let v=bytes_load32(load64(e+224)+4*idx);
    let p=e+640;let limit=p+8*load64(e+512);
    while p<limit && load64(p)!=v {p=p+8;}
    if p==limit {
        store64(p,v);store64(p+64,0);
        store64(e+512,load64(e+512)+1);
    }
    store64(p+64,load64(p+64)+4);
    return flag;
}
// Construct the first predictor and the contexts for new_mv, ref_mv
// and drl_mode. An unvisited above-right entry is zero in the frame map.
fn av1e_stack(e,x,y) {
    let dx=x-load64(e+192);let dy=y-load64(e+200);let st=load64(e+24)>>3;
    let idx=(y>>3)*st+(x>>3);
    store64(e+512,0);
    let a=0;let b=0;
    if dy {a=av1e_candidate(e,idx-st);}
    if dx {b=av1e_candidate(e,idx-1);}
    if dy && x+8<load64(e+208) {a=a|av1e_candidate(e,idx-st+1);}
    let close=(a!=0)+(b!=0);let has_new=((a|b)&4)!=0;
    let nearby=load64(e+512);
    if dx && dy {a=a|av1e_candidate(e,idx-st-1);}
    if dy>=16 {a=a|av1e_candidate(e,idx-2*st);}
    if dx>=16 {b=b|av1e_candidate(e,idx-2);}
    if dy>=24 {a=a|av1e_candidate(e,idx-3*st);}
    if dx>=24 {b=b|av1e_candidate(e,idx-3);}
    let total=(a!=0)+(b!=0);let ref=total;let newctx=total!=0;
    if close {
        newctx=2*close+1-has_new;
        ref=2+total;if close==2 {ref=5;}
    }
    store64(e+520,newctx);store64(e+528,ref);
    store64(e+536,(nearby<2)+(nearby==0));
    // Stable ordering. Near candidates always precede far candidates.
    let best=load64(e+984);let weight=0;let i=0;
    let count=nearby;if !count {count=load64(e+512);}
    while i<count {
        let v=load64(e+704+8*i);
        if v>weight {weight=v;best=load64(e+640+8*i);}
        i=i+1;
    }
    store64(e+544,best);return best;
}
fn av1e_component(c,d,component,delta) {
    let v=delta;if delta<0 {v=0-delta;}
    v=v-1;
    let cls=0;if v>=2 {cls=word_high_bit(v);}
    av1e_symbol(c,d+AV1T_MV_SIGN+24*component,2,delta<0);
    av1e_symbol(c,d+AV1T_MV_CLASS+96*component,11,cls);
    if !cls {
        av1e_symbol(c,d+AV1T_MV_CLASS0_BIT+24*component,2,v);
        av1e_symbol(c,d+AV1T_MV_CLASS0_FR+40*(2*component+v),4,3);
    }else {
        let i=0;
        while i<cls {
            av1e_symbol(c,d+AV1T_MV_BIT+24*(component*10+i),2,(v>>i)&1);
            i=i+1;
        }
        av1e_symbol(c,d+AV1T_MV_FR+40*component,4,3);
    }
    return 1;
}
// Prefer GLOBALMV when the block follows the frame model, then NEARESTMV
// for a matching predictor, then NEWMV relative to the first stack entry.
fn av1e_write_mv(e,idx) {
    let c=e+448;let d=e+AV1E_CDF;
    let mv=load64(e+552);let pred=load64(e+544);
    let local=mv!=load64(e+984);let fresh=local && mv!=pred;
    av1e_symbol(c,d+AV1T_NEW_MV+24*load64(e+520),2,!fresh);
    if fresh {
        if load64(e+512)>1 {av1e_symbol(c,d+AV1T_DRL_MODE+24*load64(e+536),2,0);}
        let dx=av1e_dx(mv)-av1e_dx(pred);let dy=av1e_dy(mv)-av1e_dy(pred);
        av1e_symbol(c,d+AV1T_MV_JOINT,4,(dx!=0)+2*(dy!=0));
        if dy {av1e_component(c,d,0,dy);}
        if dx {av1e_component(c,d,1,dx);}
    }else {
        av1e_symbol(c,d+AV1T_ZERO_MV,2,local);
        if local {av1e_symbol(c,d+AV1T_REF_MV+24*load64(e+528),2,0);}
    }
    bytes_store32(load64(e+224)+4*idx,mv);
    return fresh;
}
// A full-pixel luma vector can select a half sample in either chroma
// dimension. For AV1's fixed BILINEAR filter the intermediate horizontal
// sum is exact at this precision. Only the final vertical result rounds.
fn av1e_predict(e,plane,dst,offset,stride,n) {
    let mv=load64(e+552);let dx=av1e_dx(mv);let dy=av1e_dy(mv);
    let sub=plane!=0;
    let src=load64(e+144)+offset+(dy>>sub)*stride+(dx>>sub);
    let i=0;
    if !sub || !((dx|dy)&1) {
        while i<n {bytes_copy(dst+i*stride,src+i*stride,n);i=i+1;}
        return 1;
    }
    let right=dx&1;let down=(dy&1)*stride;
    while i<n {
        let j=0;
        while j<n {
            let p=src+i*stride+j;
            let sum=load8(p)+load8(p+right)+load8(p+down)+load8(p+down+right);
            store8(dst+i*stride+j,(sum+2)>>2);j=j+1;
        }
        i=i+1;
    }
    return 1;
}
