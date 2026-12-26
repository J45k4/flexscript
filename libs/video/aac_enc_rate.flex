// Rate control operates on a complete frame across both channels.
import "aac_enc_quant.flex";

// Each band keeps four paths at offsets 80..239. Each path stores
// cumulative D + lambda*R, previous gain, current book, selected
// quantizer trial and predecessor. Consider both opening a section and
// sharing the preceding book. The exact section search runs afterwards.
fn aace_path(e,t,lambda,prev,count,section,v,start) {
    let code=load64(t+16);let sf=code&255;let first=(code>>8)&255;
    let cheapest=(code>>16)&255;let bits=code>>24;
    let best=0x7ff0000000000000;let link=0;let i=0;
    while i<count {
        let p=prev+40*i;
        let gain=load64(p+8);let book=load64(p+16);
        let diff=0;if gain>=0 {diff=sf-gain;}
        if !first || (diff>= -60 && diff<=60) {
            let cost=bits+section;let b=cheapest;
            if !start && book>=first {
                if book==cheapest {cost=bits;}
                else {
                    let reuse=aace_bits_for(t,book)+(!first);
                    if reuse<=cost {cost=reuse;b=book;}
                }
            }
            if first {cost=cost+load8(e+1024+8*(60+diff));gain=sf;}
            let metric=aac_add(load64(p),aac_mul(lambda,aac_float(cost)));
            if metric<best {
                best=metric;link=p;store64(v+8,gain);store64(v+16,b);
            }
        }
        i=i+1;
    }
    if !link {return 0;}
    store64(v,aac_add(best,load64(t)));store64(v+24,t);store64(v+32,link);
    return 1;
}

// Consider gains within twelve bits of the local optimum and always
// allow a zero section, which carries the previous gain unmodified.
fn aace_choose(e,c,lambda) {
    let bands=load64(e+80);let count=bands*load64(e+88);
    let section=9-2*(load64(e+56)==2);
    let i=0;let max=0;let ch=aace_channel(e,c);store64(ch+24,0);
    let prev=e+112000;store64(prev,0);store64(prev+8,-1);store64(prev+16,-1);
    let paths=1;let v=e+112064;let margin=aac_mul(lambda,aac_float(12));
    while i<count {
        let b=aace_band(e,c,i);let t=b+256;let end=t+48*load64(b+32);
        let best=load64(t);t=t+48;
        // Cache each trial's distortion plus rate for this multiplier.
        // Cost zero keeps the zero trial eligible even outside the margin.
        let costs=e+112128;store64(costs,0);costs=costs+8;
        while t<end {
            let cost=aac_add(load64(t),aac_mul(lambda,load64(t+8)));
            if cost<best {best=cost;}
            store64(costs,cost);costs=costs+8;t=t+48;
        }
        best=aace_expand(e,ch,b,lambda,best,margin,costs);end=b+256+48*load64(b+32);
        costs=e+112128;
        let limit=aac_add(best,margin);
        let n=0;t=b+256;
        let dst=b+80;let start=i%bands==0;
        while t<end {
            if load64(costs)<=limit &&
               aace_path(e,t,lambda,prev,paths,section,v,start) {
                let k=n;let score=load64(v);
                while k>0 && score<load64(dst+40*(k-1)) {
                    if k<4 {bytes_copy(dst+40*k,dst+40*(k-1),40);}
                    k=k-1;
                }
                if k<4 {bytes_copy(dst+40*k,v,40);if n<4 {n=n+1;}}
            }
            t=t+48;costs=costs+8;
        }
        prev=dst;paths=n;i=i+1;
    }
    while i {
        i=i-1;let b=aace_band(e,c,i);let t=load64(prev+24);
        store64(b+40,t);
        if t!=b+256 {
            store64(ch+24,load8(t+16));
            let n=i%bands+1;if n>max {max=n;}
        }
        prev=load64(prev+32);
    }
    return max;
}

// Recompute the best start at a length escape. All choices share the
// current band's spectral cost so leave it to the caller. Return the
// cost in the high bits and the start index in the low byte.
fn aace_reopen(dp,first,i,book,width) {
    let best=4+width+load64(dp+16*i);let start=i;
    let escape=(1<<width)-1;let left=escape-1;
    let prefix=4+width;let k=i;
    while k {
        k=k-1;
        let t=load64(first+4096*k+40);let required=load8(t+17);
        if book<required {return (best<<8)|start;}
        if book {prefix=prefix+aace_bits_for(t,book)+(!required);}
        left=left-1;
        if !left {prefix=prefix+width;left=escape;}
        let cost=prefix+load64(dp+16*k);
        if cost<best {best=cost;start=k;}
    }
    return (best<<8)|start;
}

// Shortest path over all section boundaries of a group. Extending an
// open run adds the same spectral bits for every possible start. Its
// cheapest start can change only when starting afresh, or when that
// run incurs a length escape (every 31 long or 7 short bands). Recheck
// all legal starts on those boundaries, including exact multiples.
fn aace_sections(e,c,group,max) {
    let width=5-2*(load64(e+56)==2);let escape=(1<<width)-1;
    let first=aace_band(e,c,group*load64(e+80));let dp=e+110592;
    let runs=e+111488;store64(dp,0);
    let i=0;
    while i<max {
        let best=0x7fffffff;let link=0;
        let t=load64(first+4096*i+40);let book=load8(t+17);
        // All smaller books become unavailable at this position.
        if book {bytes_fill(runs,127,16*book);}
        while book<12 {
            let run=runs+16*book;let start=i;
            let cost=4+width+load64(dp+16*i);
            if i && load64(run)<cost {
                if (i+1-load64(run+8))%escape {
                    cost=load64(run);start=load64(run+8);
                }else {
                    let choice=aace_reopen(dp,first,i,book,width);
                    cost=choice>>8;start=choice&255;
                }
            }
            // A zero trial in a nonzero book repeats the gain for one bit.
            if book {cost=cost+aace_bits_for(t,book)+(!load8(t+17));}
            store64(run,cost);store64(run+8,start);
            if cost<best {best=cost;link=16*start+book;}
            book=book+1;
        }
        i=i+1;store64(dp+16*i,best);store64(dp+16*i+8,link);
    }
    while i {
        let link=load64(dp+16*i+8);
        while i>(link>>4) {i=i-1;store64(first+4096*i+48,link&15);}
    }
    return load64(dp+16*max);
}

// Count the entire packet including END and alignment. Only active
// bands need to agree for a single all-on or all-off M/S flag.
fn aace_measure(e,lambda) {
    let channels=load64(e+8);let bands=load64(e+80);let groups=load64(e+88);
    let max=aace_choose(e,0,lambda);
    let bits=32+4*(load64(e+56)==2);
    if channels==2 {
        let right=aace_choose(e,1,lambda);
        if right>max {max=right;}
        bits=bits+14;
    }
    store64(e+152,max);
    let c=0;let ms=0;let lr=0;
    while c<channels {
        let ch=aace_channel(e,c);let prev=load64(ch+24);let group=0;
        if load64(ch+40) {bits=bits+16+4*load64(ch+40);}
        while group<groups {
            bits=bits+aace_sections(e,c,group,max);
            let j=0;
            while j<max {
                let b=aace_band(e,c,group*bands+j);let trial=load64(b+40);
                if trial!=b+256 {
                    let sf=load8(trial+16);
                    bits=bits+load8(e+1024+8*(60+sf-prev));prev=sf;
                    if load64(b+16) {ms=1;}else {lr=1;}
                }
                store64(b+56,prev);j=j+1;
            }
            group=group+1;
        }
        c=c+1;
    }
    let mode=0;
    if ms {mode=2;if lr {mode=1;bits=bits+max*groups;}}
    store64(e+144,mode);
    return (bits+7)&(-8);
}

// Positive IEEE-754 bit patterns increase monotonically and include
// the exponent. Start at the recent operating point, bracket the target
// and interpolate in this approximately logarithmic domain. Keep a
// feasible endpoint even at abrupt changes in section overhead.
fn aace_allocate(e,budget) {
    let lo=0x3e10000000000000;let hi=0x43f0000000000000;
    let above=0;let below=0;
    let lambda=load64(e+160)-((3*(load64(e+56)==2))<<52);
    let bits=load64(e+208);
    if lambda<=lo || lambda>=hi {
        lambda=lo+((hi-lo)>>1);bits=aace_measure(e,lambda);
    }
    let step=2<<52;let rounds=14;budget=budget&(-8);
    while rounds {
        if bits>budget {lo=lambda;above=bits;}
        else {
            if bits==budget {store64(e+168,lambda);return bits;}
            hi=lambda;below=bits;
        }
        let span=hi-lo;
        if span<(1<<42) {rounds=1;}
        else if above && below {
            let delta=(span/(above-below))*(above-budget-4);
            if delta<span/8 {delta=span/8;}
            if delta>span-span/8 {delta=span-span/8;}
            lambda=lo+delta;
        }else {
            if step>span {step=span;}
            if above {lambda=lo+step;}else {lambda=hi-step;}
            step=step*2;
        }
        rounds=rounds-1;
        if rounds {bits=aace_measure(e,lambda);}
    }
    // If the last measurement was feasible its decisions are still
    // installed. Only repeat the search after an infeasible final trial.
    store64(e+168,hi);
    if bits<=budget {return bits;}
    return aace_measure(e,hi);
}
