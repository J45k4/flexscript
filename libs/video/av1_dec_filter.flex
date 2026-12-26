// In-loop deblocking (section 7.14). The first four bytes are the two
// luma levels and U/V levels. Signed reference and mode deltas are biased
// by 128 and preserved separately for each reference frame.
fn av1d_filter_snapshot(d,slot) {return av1d_saved_global(d,slot)-16;}
fn av1d_loop_params(d) {
    let p=d+912;let primary=load8(d+526);bytes_fill(p,0,96);
    if primary==7 || av1d_no_filters(d) {
        bytes_fill(p+8,128,10);store8(p+8,129);store8(p+12,127);
        store8(p+14,127);store8(p+15,127);
    }else {bytes_copy(p+8,av1d_filter_snapshot(d,av1d_slot(d,primary+1)),10);}
    if av1d_no_filters(d) {return 1;}
    store8(p,av1d_bits(d,6));store8(p+1,av1d_bits(d,6));
    if load8(p) || load8(p+1) {
        store8(p+2,av1d_bits(d,6));store8(p+3,av1d_bits(d,6));
    }
    store8(p+4,av1d_bits(d,3));store8(p+5,av1d_bit(d));
    if load8(p+5) && av1d_bit(d) {
        store8(p+6,1);
        let i=0;
        while i<10 {
            if av1d_bit(d) {store8(p+8+i,64+(av1d_bits(d,7)^64));}
            i=i+1;
        }
    }
    return !av1d_error(d);
}
fn av1d_level(d,m,index) {
    let p=d+912;let level=load8(p+index);
    if load8(d+3840) || load8(d+4008) {level=av1d_adjust_level(d,m,index,level);}
    if !load8(p+5) {return level;}
    let ref=load8(m+4);let delta=load8(p+8+ref)-128;
    if ref {delta=delta+load8(p+16+(load8(m+5)!=2))-128;}
    return av1d_clip(level+(delta<<(level>>5)),0,63);
}
fn av1d_narrow(q,k,p1,p0,q0,q1,hev) {
    let f=0;if hev {f=av1d_clip(p1-q1,-128,127);}
    f=av1d_clip(f+3*(q0-p0),-128,127);
    let a=vid_min(f+4,127)>>3;let b=vid_min(f+3,127)>>3;
    store8(q,av1d_sat(q0-a));store8(q-k,av1d_sat(p0+b));
    if !hev {
        let v=(a+1)>>1;store8(q+k,av1d_sat(q1-v));store8(q-2*k,av1d_sat(p1+v));
    }
    return 1;
}
// Flat edges use a wider filter. Compute the full result before writing
// it back, so all taps see the same unmodified samples.
fn av1d_wide(d,q,k,n) {
    let p=d+56064;let shift=3;if n==6 {shift=4;}
    // Slide the 2*n+1 box sum one pixel per output, repeating the two
    // endpoints. Add the central tap(s) separately before rounding.
    let left=q-(n+1)*k;let right=q+k;let window=n*load8(left);
    let i= -n;
    while i<=0 {window=window+load8(q+i*k);i=i+1;}
    i= -n;
    while i<n {
        let sum=window+load8(q+i*k);
        if n!=3 {sum=sum+load8(q+(i-1)*k)+load8(q+(i+1)*k);}
        window=window+load8(right)-load8(left);
        if i>= -1 {left=left+k;}else {right=right+k;}
        store8(p+i,(sum+(1<<(shift-1)))>>shift);i=i+1;
    }
    i=-n;while i<n {store8(q+i*k,load8(p+i));i=i+1;}
    return 1;
}
fn av1d_filter_sample(d,q,k,size,uv,limit,blimit,thresh) {
    let p0=load8(q-k);let q0=load8(q);let p1=load8(q-2*k);let q1=load8(q+k);
    let variance=av1d_max(av1d_abs(p0-p1),av1d_abs(q0-q1));
    if variance>limit || 2*av1d_abs(p0-q0)+(av1d_abs(p1-q1)>>1)>blimit {return 1;}
    if size>=8 {
        let n=3-uv;let flat=variance<=1;let i=2;
        while i<=n {
            let a=q-(i+1)*k;let b=q+i*k;
            if av1d_abs(load8(a)-load8(a+k))>limit || av1d_abs(load8(b)-load8(b-k))>limit {return 1;}
            if av1d_abs(load8(a)-p0)>1 || av1d_abs(load8(b)-q0)>1 {flat=0;}
            i=i+1;
        }
        if flat {
            if size>=16 && !uv {
                i=4;
                while i<=6 {
                    if av1d_abs(load8(q-(i+1)*k)-p0)>1 || av1d_abs(load8(q+i*k)-q0)>1 {flat=0;}
                    i=i+1;
                }
                if flat {n=6;}
            }
            return av1d_wide(d,q,k,n);
        }
    }
    return av1d_narrow(q,k,p1,p0,q0,q1,variance>thresh);
}
fn av1d_filter_tx(m,uv,pass) {
    if !uv {return load8(m+6+pass);}
    return av1d_clip(load8(m+pass)>>1,4,32);
}
fn av1d_filter_edge_block(d,c,pass,x,y) {
    let uv=c!=0;let step=4<<uv;let sx=x+4*uv;let sy=y+4*uv;
    let m=av1d_mi(d,sx,sy);let prev=av1d_mi(d,sx-step*(1-pass),sy-step*pass);
    let pos=x>>uv;if pass {pos=y>>uv;}
    let tx=av1d_filter_tx(m,uv,pass);
    if !tx || (pos&(tx-1)) {return 1;}
    let block=av1d_max(4,load8(m+pass)>>uv);
    if (pos&(block-1)) && load8(m+2) && load8(m+4) {return 1;}
    let p=d+912;let index=pass;if uv {index=1+c;}
    let level=av1d_level(d,m,index);if !level {level=av1d_level(d,prev,index);}
    if !level {return 1;}
    let sharp=load8(p+4);let limit=level;
    if sharp {limit=av1d_clip(level>>(1+(sharp>4)),1,9-sharp);}
    let blimit=2*(level+2)+limit;let thresh=level>>4;
    let size=vid_min(tx,av1d_filter_tx(prev,uv,pass));
    let stride=av1d_stride(d,c);let k=1;let across=stride;
    if pass {k=stride;across=1;}
    let q=av1d_dst(d,c,x>>uv,y>>uv);let i=0;
    while i<4 {av1d_filter_sample(d,q,k,size,uv,limit,blimit,thresh);q=q+across;i=i+1;}
    return 1;
}
fn av1d_deblock(d) {
    if !(load8(d+912)|load8(d+913)) {return 1;}
    let c=0;
    while c<3 {
        if !c || load8(d+913+c) {
            let step=4<<(c!=0);let pass=0;
            while pass<2 {
                let y=step*pass;
                while y<av1d_height(d) {
                    let x=step*(1-pass);
                    while x<av1d_width(d) {av1d_filter_edge_block(d,c,pass,x,y);x=x+step;}
                    y=y+step;
                }
                pass=pass+1;
            }
        }
        c=c+1;
    }
    return 1;
}
