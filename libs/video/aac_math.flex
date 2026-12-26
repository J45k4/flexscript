// All arithmetic uses binary64 words. Local registrations coexist with
// applications that also enable native lowerings for the f64 library.
import "../../lib/f64-math.flex";
lowering aac_add "f64.add" "native-x86_64";
lowering aac_sub "f64.sub" "native-x86_64";
lowering aac_mul "f64.mul" "native-x86_64";
lowering aac_div "f64.div" "native-x86_64";
lowering aac_sqrt "f64.sqrt" "native-x86_64";
fn aac_add(a,b) {return f64_add(a,b);}
fn aac_sub(a,b) {return f64_sub(a,b);}
fn aac_mul(a,b) {return f64_mul(a,b);}
fn aac_div(a,b) {return f64_div(a,b);}
fn aac_sqrt(x) {return f64_sqrt(x);}
fn aac_neg(x) {return x^0x8000000000000000;}

// For a signed 32-bit integer the biased value 2^52+2^31+x has unit
// spacing. Subtract the bias in floating point to recover x exactly.
fn aac_float(x) {return aac_sub(0x4330000080000000+x,0x4330000080000000);}

// 2^(q/4), including negative scalefactors.
fn aac_power(q) {
    let x=0x3ff0000000000000;
    if (q&3)==1 {x=0x3ff306fe0a31b715;}
    if (q&3)==2 {x=0x3ff6a09e667f3bcd;}
    if (q&3)==3 {x=0x3ffae89f995ad3ad;}
    return x+((q>>2)<<52);
}

// Inverse quantization: signed x * cbrt(abs(x)). Cache the magnitude
// lazily. Starting with an exponent estimate keeps Newton steps bounded.
fn aac_invq(b,x) {
    if !x {return 0;}
    let v=x;if v<0 {v=0-v;}
    let p=b+139264+8*v;
    let y=load64(p);
    if !y {
        let f=aac_float(v);let one=0x3ff0000000000000;
        y=one+(f-one)/3;
        let i=0;
        while i<5 {
            y=aac_mul(0x3fd5555555555555,aac_add(aac_add(y,y),aac_div(f,aac_mul(y,y))));
            i=i+1;
        }
        y=aac_mul(f,y);store64(p,y);
    }
    if x<0 {return aac_neg(y);}
    return y;
}
