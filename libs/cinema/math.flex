import "../math/fixed3.flex";
import "../../lib/f64.flex";

global CINE_Q = 65536;

// Round to nearest, ties away from zero. The divisor is positive.
fn cine__round(n,d) {
    let q=n/d;
    let r=n%d;
    let half=d/2+d%2;
    if r>=half {return q+1;}
    if r<= -half {return q-1;}
    return q;
}

// Signed product divided by positive d. Keep the hot path integer. Use the existing software
// binary64 routines when the intermediate product would overflow a word.
fn cine__scale(a,b,d) {
    if !a || !b {return 0;}
    if b<0 && a!=0x8000000000000000 && b!=0x8000000000000000 {a= -a;b= -b;}
    if b>0 {
        let limit=9223372036854775807/b;
        if a>= -limit && a<=limit {return cine__round(a*b,d);}
    }
    return f64_to_i64_round(f64_div(f64_mul(f64_from_i64(a),f64_from_i64(b)),f64_from_i64(d)));
}

fn cine__vec(p,x,y,z) {
    store64(p,x);
    store64(p+8,y);
    store64(p+16,z);
    return p;
}

fn cine__dot(p,x,y,z) {
    return cine__round(load64(p)*x+load64(p+8)*y+load64(p+16)*z,CINE_Q);
}

fn cine__abs(v) {if v<0 {return -v;}return v;}

// Coordinates are Q16 metres. Rescale before squaring, including tiny
// vectors where rounding the length first would change the direction.
fn cine__norm(out,x,y,z) {
    let a=cine__abs(x)|cine__abs(y)|cine__abs(z);
    if !a {return 0;}
    while a>1073741823 {x=x/2;y=y/2;z=z/2;a=a>>1;}
    while a<268435456 {x=x*2;y=y*2;z=z*2;a=a<<1;}
    let n=fixed3_root(x*x+y*y+z*z);
    return cine__vec(out,cine__round(x*CINE_Q,n),cine__round(y*CINE_Q,n),cine__round(z*CINE_Q,n));
}

fn cine__length(x,y,z) {
    let a=cine__abs(x)|cine__abs(y)|cine__abs(z);
    if !a {return 0;}
    if a>1073741823 {
        let fx=f64_from_i64(x);
        let fy=f64_from_i64(y);
        let fz=f64_from_i64(z);
        let sum=f64_add(f64_mul(fx,fx),f64_mul(fy,fy));
        return f64_to_i64_round(f64_sqrt(f64_add(sum,f64_mul(fz,fz))));
    }
    let sq=x*x+y*y+z*z;
    let n=fixed3_root(sq);
    if sq-n*n>n {return n+1;}
    return n;
}

fn cine__mdeg(urad) {
    return cine__round((urad%6283185)*180000,3141593);
}

fn cine__sin(urad) {return cine__round(fixed3_sin(cine__mdeg(urad))*CINE_Q,1000000);}
fn cine__cos(urad) {return cine__round(fixed3_cos(cine__mdeg(urad))*CINE_Q,1000000);}

fn cine__copy_words(dst,src,bytes) {
    let i=0;
    while i<bytes {
        store64(dst+i,load64(src+i));
        i=i+8;
    }
    return bytes;
}

fn cine__sum(a,b) {
    let c=a+b;
    if b>0 && c<a {return 9223372036854775807;}
    if b<0 && c>a {return 0x8000000000000000;}
    return c;
}
