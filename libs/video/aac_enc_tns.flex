// Temporal noise shaping for broad transients in a long window. In
// particular, the first 448 samples of the arriving hop are already
// committed to the long side when there was no previous warning.
import "aac_enc_tables.flex";
import "aac_tns.flex";

// Reject narrow spectra. A predictor fitted to a few large tonal lines
// is a poor model of the temporal envelope of the remaining spectrum.
fn aace_tns_corr(ch,p,n) {
    let r=ch+128;let peak=0;let k=0;
    while k<=8 {
        let sum=0;let i=k;
        while i<n {
            let x=load64(p+8*i);
            sum=aac_add(sum,aac_mul(x,load64(p+8*(i-k))));
            if !k && (x&0x7fffffffffffffff)>peak {peak=x&0x7fffffffffffffff;}
            i=i+1;
        }
        store64(r+8*k,sum);k=k+1;
    }
    return load64(r)>aac_mul(aac_mul(peak,peak),aac_float(n/24));
}

// Minimize forward/backward prediction error after each *quantized*
// reflection, using the same signed sine grid as the decoder. The two
// extreme indices would put poles too close to unity.
fn aace_tns_fit(e,ch) {
    let r=ch+128;let a=ch+256;let next=ch+384;
    // Load the diagonal by 1/64 of the energy. This limits the
    // amplification of quantization and decoder rounding noise even
    // for a spectrum dominated by a single impulse.
    let power=aac_add(load64(r),load64(r)-(6<<52));
    store64(r,power);let order=0;let m=1;
    store64(a,0x3ff0000000000000);
    while m<=8 {
        let cross=0;let i=0;
        while i<m {
            let j=0;let sum=0;
            while j<m {
                let lag=aace_abs(m-i-j);
                sum=aac_add(sum,aac_mul(load64(a+8*j),load64(r+8*lag)));
                j=j+1;
            }
            cross=aac_add(cross,aac_mul(load64(a+8*i),sum));i=i+1;
        }
        let target=aac_neg(aac_div(cross,power));
        let idx=0;let distance=target&0x7fffffffffffffff;let q= -7;
        while q<=6 {
            let d=aac_sub(load64(e+960+8*q),target)&0x7fffffffffffffff;
            if d<distance {idx=q;distance=d;}
            q=q+1;
        }
        let k=load64(e+960+8*idx);
        store8(ch+64+m-1,idx&15);
        if idx {order=m;}
        i=1;
        while i<m {
            store64(next+8*i,aac_add(load64(a+8*i),aac_mul(k,load64(a+8*(m-i)))));
            i=i+1;
        }
        bytes_copy(a+8,next+8,8*(m-1));store64(a+8*m,k);
        power=aac_add(power,aac_mul(k,aac_add(aac_add(cross,cross),aac_mul(k,power))));
        m=m+1;
    }
    if power<=0 || aac_add(power,power)>=load64(r) {return 0;}
    let boost=(load64(r)-power)>>50;
    if boost>24 {boost=24;}
    store64(ch+56,boost);return order;
}

fn aace_tns(e,ch,attack) {
    let active=attack|load64(ch+32);
    store64(ch+32,attack);store64(ch+40,0);store64(ch+56,0);
    if !active || load64(e+56)==2 || 1024*load64(e+16)<512*load64(e)*load64(e+8) {
        return 0;
    }
    let limit=aac_tns_limit(load64(e+48),0);
    if limit>load64(e+80) {limit=load64(e+80);}
    let end=load64(e+256+8*limit);let low=0;let start=0;
    let p=ch+20480;
    if !aace_tns_corr(ch,p,end) {
        while low<limit && start*load64(e)<1500*2048 {
            low=low+1;start=load64(e+256+8*low);
        }
        if end-start<64 || !aace_tns_corr(ch,p+8*start,end-start) {return 0;}
    }
    let order=aace_tns_fit(e,ch);
    if !order {return 0;}
    store64(ch+40,order);store64(ch+48,low);
    // Work backwards to keep every tap on the original spectrum.
    let i=end;
    while i>start {
        i=i-1;let x=load64(p+8*i);let j=1;
        while j<=order && j<=i-start {
            x=aac_add(x,aac_mul(load64(ch+256+8*j),load64(p+8*(i-j))));
            j=j+1;
        }
        store64(p+8*i,x);
    }
    return 0;
}
fn aace_tns_weight(e,c,band) {
    let ch=aace_channel(e,c);
    if !load64(ch+40) || band<load64(ch+48) || band>=aac_tns_limit(load64(e+48),0) {return 0;}
    return load64(ch+56);
}
