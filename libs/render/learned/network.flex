import "features.flex";
// 20 features -> 16 ReLU units -> 4 log2 kernel weights.
// Q12 weights. One row per hidden unit, its bias and 4 outgoing weights.
// The last four parameters are the output biases.
fn ld_units() {return 16;}
fn ld_unit_bytes() {return ld_feature_bytes()+32;}
fn ld_weight_bytes() {return ld_units()*ld_unit_bytes()+32;}
fn ld_relu(row,w) {
    let k=0;let sum=0;
    while k<ld_feature_bytes() {sum=sum+load64(row+32+k)*load64(w+k);k=k+8;}
    if sum<0 {return 0;}
    return (sum+2048)>>12;
}
// Q20 approximation of 2^x for nonpositive Q12 x. Subtract the largest
// logit before exponentiation, so the sum always includes exactly 1.0.
fn ld_exp2(x) {
    if x< -65536 {return 0;}
    let t=x&4095;
    let p=2840+((t*(984+((t*272)>>12)))>>12);
    return (1048576+((t*p)>>4))>>(-(x>>12));
}
fn ld_softmax(a,b,c,d) {
    let m=a;if b>m {m=b;}if c>m {m=c;}if d>m {m=d;}
    a=ld_exp2(a-m);b=ld_exp2(b-m);c=ld_exp2(c-m);d=ld_exp2(d-m);
    let sum=a+b+c+d;
    a=(a<<15)/sum;b=(b<<15)/sum;c=(c<<15)/sum;
    d=32768-a-b-c;
    return a|(b<<16)|(c<<32)|(d<<48);
}
fn ld_probabilities(row,model,hidden) {
    let p=model+ld_units()*ld_unit_bytes();
    let a=load64(p)<<12;let b=load64(p+8)<<12;
    let c=load64(p+16)<<12;let d=load64(p+24)<<12;
    let j=0;
    while j<ld_units() {
        let w=model+j*ld_unit_bytes();let h=ld_relu(row,w);
        if hidden {store64(hidden+j*8,h);}
        let out=w+ld_feature_bytes();
        a=a+load64(out)*h;b=b+load64(out+8)*h;
        c=c+load64(out+16)*h;d=d+load64(out+24)*h;
        j=j+1;
    }
    return ld_softmax(a>>12,b>>12,c>>12,d>>12);
}
fn ld_mix(row,prob) {
    let j=0;let r=0;let g=0;let b=0;
    while j<4 {
        let c=load64(row+j*8);let p=(prob>>(j*16))&65535;
        r=r+p*(c&65535);g=g+p*((c>>16)&65535);b=b+p*(c>>32);
        j=j+1;
    }
    return ((r+16384)>>15)|(((g+16384)>>15)<<16)|(((b+16384)>>15)<<32);
}
fn ld_predict(row,model) {
    let c=load64(row);
    if c==load64(row+8) && c==load64(row+16) && c==load64(row+24) {return c;}
    return ld_mix(row,ld_probabilities(row,model,0));
}
