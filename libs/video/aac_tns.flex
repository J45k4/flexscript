// Temporal noise shaping. Convert reflection coefficients to a predictor
// while parsing. Filtering follows stereo reconstruction in spectral order.
import "../../lib/bytes.flex";
import "aac_math.flex";
import "aac_bits.flex";
import "aac_tables.flex";

fn aac_tns_init(b) {
    // Signed quantizer indices use different step sizes on each side
    // of zero. The synthesis predictor subtracts the resulting feedback.
    let dst=b+832;let bits=3;
    while bits<=4 {
        let half=1<<(bits-1);let x=0-half;
        while x<half {
            let divisor=2*half-1;if x<0 {divisor=divisor+2;}
            let angle=aac_div(aac_mul(0x400921fb54442d18,aac_float(x)),aac_float(divisor));
            store64(dst,f64_sin(angle));dst=dst+8;x=x+1;
        }
        bits=bits+1;
    }
    return 0;
}

fn aac_predictor(b,coeff,tmp,order,res) {
    let bits=res-aac_bit(b);
    let mid=b+864;if res==4 {mid=b+960;}
    let i=0;
    while i<order {
        let x=aac_bits(b,bits);
        if x>=(1<<(bits-1)) {x=x-(1<<bits);}
        let k=load64(mid+8*x);
        let j=0;
        while j<i {
            let a=load64(coeff+8*j);let z=load64(coeff+8*(i-1-j));
            store64(tmp+8*j,aac_add(a,aac_mul(k,z)));j=j+1;
        }
        bytes_copy(coeff,tmp,8*i);store64(coeff+8*i,k);
        i=i+1;
    }
    return !aac_error(b);
}

fn aac_tns_parse(b,ch) {
    let short=load64(ch)==2;let offsets=load64(ch+32);
    let limit=aac_tns_limit(load64(b+48),short);
    if limit>load64(ch+16) {limit=load64(ch+16);}
    let w=0;let count=0;
    while w<1+7*short {
        let filters=aac_bits(b,2-short);
        let top=load64(ch+24);let res=3;
        if filters {res=res+aac_bit(b);}
        while filters {
            let bottom=top-aac_bits(b,6-2*short);
            if bottom<0 {bottom=0;}
            let order=aac_bits(b,5-2*short);
            if order>12-5*short {return 0;}
            if order {
                let t=ch+1280+128*count;
                let lo=bottom;let hi=top;
                if lo>limit {lo=limit;}
                if hi>limit {hi=limit;}
                store64(t,128*w+load64(offsets+8*lo));
                store64(t+8,128*w+load64(offsets+8*hi));
                store64(t+16,aac_bit(b));store64(t+24,order);
                if !aac_predictor(b,t+32,ch+2304,order,res) {return 0;}
                count=count+1;
            }
            top=bottom;filters=filters-1;
        }
        w=w+1;
    }
    store64(ch+1224,count);
    return !aac_error(b);
}

fn aac_tns_apply(ch) {
    let index=0;
    while index<load64(ch+1224) {
        let t=ch+1280+128*index;
        let lo=load64(t);let hi=load64(t+8);let order=load64(t+24);
        let start=lo;let step=8;
        if load64(t+16) {start=hi-1;step= -8;}
        let i=0;
        while i<hi-lo {
            let p=ch+4096+8*start+i*step;
            let x=load64(p);let j=0;
            while j<order && j<i {
                x=aac_sub(x,aac_mul(load64(t+32+8*j),load64(p-step*(j+1))));
                j=j+1;
            }
            store64(p,x);i=i+1;
        }
        index=index+1;
    }
    return 0;
}
