// One reference per list, with a quarter-sample search for each active
// partition. Keep both the DPB identity for future temporal direct and
// the clipped |MVD| needed by neighbouring CABAC contexts.
import "avc_search.flex";

fn avch_search(e,b,cols,rows,x,y,w,h,list,part,seed) {
    let pred=avc_mv_predict(b,cols,x,y,w,h,list,1,0);
    let mv=avce_search(load64(b+184),load64(b+6144+list*1024),16*cols,16*rows,
                       4*x,4*y,4*w,4*h,pred,seed,load64(e+16),e+8192);
    let dx=avc_mv_dx(mv)-avc_mv_dx(pred);let dy=avc_mv_dy(mv)-avc_mv_dy(pred);
    let d=e+8064+64*list+16*part;
    store64(d,dx);store64(d+8,dy);
    return mv|64|avc_mv_info(b,list,0)|(avc_mv_abs33(dx)<<48)|(avc_mv_abs33(dy)<<56);
}

// For a split B partition, compare the two unidirectional search results
// against their distance-weighted combination. Stop on a losing 4x4.
fn avch_mix_sad(b,x,y,w,h,a,d,limit) {
    let stride=16*load64(b+48);let height=16*load64(b+56);
    let first=load64(b+6144);let second=load64(b+7168);
    let weight=avc_mc_implicit(b,load64(b+6144+24),load64(b+7168+24));
    let src=load64(b+184)+4*(y*stride+x);let p=b+15360;
    let sad=0;let j=0;
    while j<h {
        let i=0;
        while i<w {
            if sad>=limit {return sad;}
            let qx=(x+i)*16;let qy=(y+j)*16;
            avc_mc_luma_block(p,first,stride,height,qx+avc_mv_dx(a),qy+avc_mv_dy(a));
            avc_mc_luma_block(p+16,second,stride,height,qx+avc_mv_dx(d),qy+avc_mv_dy(d));
            let q=src+4*i;
            let u=bytes_load32(q)|(bytes_load32(q+stride)<<32);
            let v=bytes_load32(q+2*stride)|(bytes_load32(q+3*stride)<<32);
            sad=sad+avce_me_sad8(u,avc_mc_weighted(load64(p),load64(p+16),weight))+
                    avce_me_sad8(v,avc_mc_weighted(load64(p+8),load64(p+24),weight));
            i=i+1;
        }
        src=src+4*stride;j=j+1;
    }
    return sad;
}

// 16x8, 8x16 or four 8x8 partitions. Mark the unused list ready with
// ref_idx = -1 before predicting either vector of the next partition.
fn avch_b_split(e,b,cell,col,row,cols,rows,w,h,seed0,seed1) {
    bytes_fill(cell,0,384);let modes=0;let i=0;
    while i<16/(w*h) {
        let x=(i*w)&3;let y=((i*w)>>2)*h;let px=4*col+x;let py=4*row+y;
        let a=avch_search(e,b,cols,rows,px,py,w,h,0,i,seed0);
        let cost0=load64(e+8200);let rate=cost0-load64(e+8192);
        let d=64;let mode=1;
        // Two zero MVDs and a perfect match already attain the minimum.
        if cost0>2*load64(e+96) {
            d=avch_search(e,b,cols,rows,px,py,w,h,1,i,seed1);
            let cost1=load64(e+8200);rate=rate+cost1-load64(e+8192);
            mode=1+(cost1<cost0);
            let limit=vid_min(cost0,cost1)-rate;
            if limit>0 && avch_mix_sad(b,px,py,w,h,a,d,limit)<limit {mode=3;}
        }
        if mode==1 {d=64;}else if mode==2 {a=64;}
        let dst=cell+24*x+96*y;
        avc_mv_fill(dst,0,w,h,a);avc_mv_fill(dst,1,w,h,d);
        modes=modes|(mode<<(2*i));i=i+1;
    }
    if i==4 {return 22;}
    // Table 7-14 in (L0,L1,Bi) row and column order.
    let k=3*((modes&3)-1)+(modes>>2)-1;
    return 4+2*(load8("024315678"+k)-48)+(w==2);
}
