// Shared HEVC filter arithmetic. The caller supplies sample and motion
// accessors for the software decoder or the native device.
fn hevc_db_abs(x) {if x<0 {return 0-x;}return x;}

// A pair of list entries agrees if the POCs match and both signed
// quarter-sample displacements differ by less than a full sample.
fn hevc_db_agree(p,q) {
    let ref=bytes_load32(p);
    if ref!=bytes_load32(q) {return 0;}
    if ref==2147483647 {return 1;}
    let dx=(hevc_get16(p+4)^32768)-(hevc_get16(q+4)^32768);
    let dy=(hevc_get16(p+6)^32768)-(hevc_get16(q+6)^32768);
    return hevc_db_abs(dx)<4 && hevc_db_abs(dy)<4;
}
fn hevc_db_motion_strength(p,q) {
    // Both pairings matter for B pictures, including repeated references.
    if hevc_db_agree(p,q) && hevc_db_agree(p+8,q+8) {return 0;}
    if hevc_db_agree(p,q+8) && hevc_db_agree(p+8,q) {return 0;}
    return 1;
}

// q is the first sample on the Q side. d crosses the edge from P to Q.
fn hevc_db_curve(s,d) {
    return hevc_db_abs(hevc_get16(s)-2*hevc_get16(s+d)+hevc_get16(s+2*d));
}
fn hevc_db_strong(q,d,beta,tc) {
    let p0=hevc_get16(q-d);let q0=hevc_get16(q);
    if hevc_db_abs(p0-q0)>=((5*tc+1)>>1) {return 0;}
    return hevc_db_abs(hevc_get16(q-4*d)-p0)+hevc_db_abs(hevc_get16(q+3*d)-q0)<(beta>>3);
}
// Both sides use the original four central samples, even if the first
// side was already written. Each change is limited to twice tC.
fn hevc_db_wide(p,d,p0,p1,q0,q1,limit) {
    let p2=hevc_get16(p+2*d);let p3=hevc_get16(p+3*d);
    let a=(p2+2*p1+2*p0+2*q0+q1+4)>>3;
    let m=(p2+p1+p0+q0+2)>>2;
    let z=(2*p3+3*p2+p1+p0+q0+4)>>3;
    hevc_put16(p,hevc_clip(a,p0-limit,p0+limit));
    hevc_put16(p+d,hevc_clip(m,p1-limit,p1+limit));
    hevc_put16(p+2*d,hevc_clip(z,p2-limit,p2+limit));
    return 0;
}
fn hevc_db_narrow(p,d,p0,p1,delta,second,limit,max) {
    hevc_put16(p,hevc_clip(p0+delta,0,max));
    if second {
        let target=(p0+hevc_get16(p+2*d)+1)>>1;
        let change=hevc_clip(hevc_sar(target-p1+delta,1),0-limit,limit);
        hevc_put16(p+d,hevc_clip(p1+change,0,max));
    }
    return 0;
}
fn hevc_db_luma(q,d,step,beta,tc,writep,writeq,max) {
    if !beta || !tc {return 0;}
    let last=q+3*step;
    let pfirst=hevc_db_curve(q-d,0-d);let qfirst=hevc_db_curve(q,d);
    let plast=hevc_db_curve(last-d,0-d);let qlast=hevc_db_curve(last,d);
    if pfirst+qfirst+plast+qlast>=beta {return 0;}
    let strong=2*(pfirst+qfirst)<(beta>>2) && 2*(plast+qlast)<(beta>>2)
        && hevc_db_strong(q,d,beta,tc) && hevc_db_strong(last,d,beta,tc);
    let threshold=(beta+(beta>>1))>>3;
    let i=0;
    while i<4 {
        let p0=hevc_get16(q-d);let p1=hevc_get16(q-2*d);
        let q0=hevc_get16(q);let q1=hevc_get16(q+d);
        if strong {
            if writep {hevc_db_wide(q-d,0-d,p0,p1,q0,q1,2*tc);}
            if writeq {hevc_db_wide(q,d,q0,q1,p0,p1,2*tc);}
        }else {
            let delta=hevc_sar(9*(q0-p0)-3*(q1-p1)+8,4);
            if hevc_db_abs(delta)<10*tc {
                delta=hevc_clip(delta,0-tc,tc);
                if writep {hevc_db_narrow(q-d,0-d,p0,p1,delta,pfirst+plast<threshold,tc>>1,max);}
                if writeq {hevc_db_narrow(q,d,q0,q1,0-delta,qfirst+qlast<threshold,tc>>1,max);}
            }
        }
        i=i+1;q=q+step;
    }
    return 0;
}

fn hevc_db_chroma_samples(q,d,step,tc,writep,writeq,max) {
    if !tc {return 0;}
    let n=4;
    while n {
        let p0=hevc_get16(q-d);let q0=hevc_get16(q);
        let diff=4*(q0-p0)+hevc_get16(q-2*d)-hevc_get16(q+d);
        let delta=hevc_clip(hevc_sar(diff+4,3),0-tc,tc);
        if writep {hevc_put16(q-d,hevc_clip(p0+delta,0,max));}
        if writeq {hevc_put16(q,hevc_clip(q0-delta,0,max));}
        q=q+step;n=n-1;
    }
    return 0;
}

fn hevc_sao_sign(v) {return (v>0)-(v<0);}
