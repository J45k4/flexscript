// SMPTE ST 2084. Generate the same transfer tables on any host with
// integer operations. No per-pixel powers or system math library.
// Input to log2 is an unscaled positive integer. Its result is signed Q30.
fn vh_log2(x) {
    let m=word_high_bit(x);let y=m<<30;x=x<<(30-m);
    let bit=1<<29;
    while bit {
        x=x*x>>30;
        if x>=(2<<30) {x=x>>1;y=y+bit;}
        bit=bit>>1;
    }
    return y;
}
// 2^x, x <= 0. Taylor on [0, ln(2)] after extracting the binary exponent.
fn vh_exp2(x) {
    if x>=0 {return 1<<30;}
    let shift= -(x>>30);if shift>31 {return 0;}
    let r=((x&1073741823)*744261118+(1<<29))>>30;
    let k=12;let value=1<<30;
    while k {
        value=(1<<30)+(((value*r+(1<<29))>>30)+k/2)/k;k=k-1;
    }
    return (value+(1<<(shift-1)))>>shift;
}
// Absolute luminance in Q16 cd/m² -> nonlinear signal in Q30.
fn vh_pq(nits) {
    if nits<0 {nits=0;}if nits>=655360000 {return 1<<30;}
    let one=1<<30;let p=0;
    if nits {p=vh_exp2((vh_log2(nits)-vh_log2(655360000))*2610/16384);}
    // (c1 + c2*p)/(1 + c3*p) = 1 - 21*(1-p)/(128 + 2392*p).
    let den=(128*one+2392*p)>>4;
    let q=one-(((one-p)*21<<26)+den/2)/den;
    return vh_exp2((vh_log2(q)-(30<<30))*2523/32);
}
// Nonlinear signal in Q30 -> absolute luminance in Q16 cd/m².
fn vh_eotf(v) {
    let one=1<<30;if v<=0 {return 0;}if v>=one {return 655360000;}
    let p=vh_exp2((vh_log2(v)-(30<<30))*32/2523);
    let num=p-3424*(1<<18);if num<=0 {return 0;}
    let den=(2413*one-2392*p)>>7;
    let x=((num<<30)+den/2)/den;
    let y=vh_exp2((vh_log2(x)-(30<<30))*16384/2610);
    return (y*655360000+(1<<29))>>30;
}
// Five nonuniform ranges give extra precision near black. Each range
// has a separate endpoint, so a nearest lookup cannot wrap into the next.
fn vh_forward_table(p) {
    let band=0;
    while band<5 {
        let shift=band*4;if band==4 {shift=14;}
        let i=0;
        while i<=4096 {
            store64(p,(vh_pq(i<<shift)+8192)>>14);p=p+8;i=i+1;
        }
        band=band+1;
    }
    return 1;
}
