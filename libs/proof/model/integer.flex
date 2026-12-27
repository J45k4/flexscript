import "arena.flex";
import "digits.flex";

// Exact model integers. Zero is null. Other values contain a signed count
// followed by little-endian base 10^9 digits. A single product, accumulated
// digit and carry fit in a signed word. Storage limits never cause wrapping.
global mi_one=0;
global mi_minus=0;

fn mi_init() {
    mi_one=mv_pair(1,1);mi_minus=mv_pair(-1,1);return 1;
}
fn mi_count(a) {
    if !a {return 0;}let n=load64(a);if n<0 {return -n;}return n;
}
fn mi_negative(a) {return a && load64(a)<0;}
fn mi_space(n) {
    if n>512 {return mv_fail("integer digit limit");}
    return mv_clear(8+n*8);
}
fn mi_done(p,n,negative) {
    while n && !load64(p+n*8) {n=n-1;}
    if !n {return 0;}
    if n==1 && load64(p+8)==1 {if negative {return mi_minus;}return mi_one;}
    if negative {n= -n;}store64(p,n);return p;
}
// For an already bounded, nonnegative digit.
fn mi_digit(n) {
    if n<0 || n>=1000000000 {return mv_fail("integer digit out of range");}
    if n==0 {return 0;}if n==1 {return mi_one;}
    return mv_pair(1,n);
}
fn mi_parse(s) {
    let n=mv_len(s);
    if !n || (n>1 && load8(s)==48) {return mv_fail("invalid integer literal");}
    let p=mi_space((n+8)/9);let i=0;
    while n {
        let start=n-9;if start<0 {start=0;}
        let j=start;let value=0;
        while j<n {
            let digit=load8(s+j)-48;
            if digit<0 || digit>9 {return mv_fail("expected decimal integer");}
            value=mi_next_decimal(value,digit);j=j+1;
        }
        i=i+1;store64(p+i*8,value);n=start;
    }
    return mi_done(p,i,0);
}
fn mi_print(a) {
    if !a {return mv_print("0");}
    if mi_negative(a) {mv_print("-");}
    let n=mi_count(a);
    mv_decimal(load64(a+n*8));n=n-1;
    while n {
        let v=load64(a+n*8);let limit=100000000;
        while limit>1 && v<limit {mv_print("0");limit=limit/10;}
        mv_decimal(v);n=n-1;
    }
    return 0;
}
fn mi_mag_cmp(a,b) {
    let n=mi_count(a);let m=mi_count(b);
    if n!=m {return n-m;}
    while n {
        let diff=load64(a+n*8)-load64(b+n*8);
        if diff {return diff;}n=n-1;
    }
    return 0;
}
fn mi_cmp(a,b) {
    if a==b {return 0;}
    let x=mi_negative(a);let y=mi_negative(b);
    if x!=y {return y-x;}
    if x {return mi_mag_cmp(b,a);}return mi_mag_cmp(a,b);
}
fn mi_neg(a) {
    if !a {return 0;}
    if a==mi_one {return mi_minus;}if a==mi_minus {return mi_one;}
    let n=mi_count(a);let p=mi_space(n);let i=1;
    while i<=n {store64(p+i*8,load64(a+i*8));i=i+1;}
    store64(p,-load64(a));return p;
}
fn mi_abs(a) {if mi_negative(a) {return mi_neg(a);}return a;}
fn mi_add(a,b) {
    if !a {return b;}if !b {return a;}
    let subtract=mi_negative(a)!=mi_negative(b);
    if subtract {
        let order=mi_mag_cmp(a,b);if order==0 {return 0;}
        if order<0 {let temp=a;a=b;b=temp;}
    }
    let n=mi_count(a);let m=mi_count(b);let count=n;
    if count<m {count=m;}
    let out=mi_space(count+1);let i=1;let carry=0;
    while i<=count {
        let x=0;let y=0;
        if i<=n {x=load64(a+i*8);}
        if i<=m {y=load64(b+i*8);}
        let d=mi_sum_digit(x,y,carry,subtract);
        carry=mi_carry_digit(d);
        store64(out+i*8,mi_reduce_digit(d));i=i+1;
    }
    store64(out+i*8,carry);
    return mi_done(out,i,mi_negative(a));
}
fn mi_mul(a,b) {
    if !a || !b {return 0;}
    if a==mi_one {return b;}if b==mi_one {return a;}
    if a==mi_minus {return mi_neg(b);}if b==mi_minus {return mi_neg(a);}
    let n=mi_count(a);let m=mi_count(b);let out=mi_space(n+m);
    mv_spend(n*m);
    let i=1;
    while i<=n {
        let j=1;let carry=0;let x=load64(a+i*8);
        while j<=m {
            let p=out+(i+j-1)*8;
            let v=mi_product_digit(load64(p),x,load64(b+j*8),carry);
            store64(p,v%1000000000);carry=v/1000000000;j=j+1;
        }
        store64(out+(i+m)*8,carry);i=i+1;
    }
    return mi_done(out,n+m,mi_negative(a)!=mi_negative(b));
}

// Long division on nonnegative magnitudes. Use a word divide for the
// common one-digit case. Otherwise select each quotient digit by bisection.
fn mi_quotient(a,b) {
    let n=mi_count(a);let m=mi_count(b);
    if !m {return mv_fail("zero divisor");}
    if b==mi_one {return a;}
    if mi_mag_cmp(a,b)<0 {return 0;}
    let out=mi_space(n);let i=n;let rem=0;
    if m==1 {
        let divisor=load64(b+8);
        while i {
            let v=mi_extend_digit(rem,load64(a+i*8));
            store64(out+i*8,v/divisor);rem=v%divisor;i=i-1;
        }
    } else {
        let radix=mi_parse("1000000000");
        while i {
            rem=mi_add(mi_mul(rem,radix),mi_digit(load64(a+i*8)));
            let lo=0;let hi=1000000000;
            while hi-lo>1 {
                let mid=mi_midpoint(lo,hi);let mark=mv_cursor;
                if mi_cmp(mi_mul(b,mi_digit(mid)),rem)>0 {hi=mid;}
                else {lo=mid;}
                mv_cursor=mark;
            }
            store64(out+i*8,lo);
            rem=mi_add(rem,mi_neg(mi_mul(b,mi_digit(lo))));
            i=i-1;
        }
    }
    return mi_done(out,n,0);
}
// SMT integer division with a positive divisor rounds towards minus infinity.
fn mi_floor(a,b) {
    if !b || mi_negative(b) {return mv_fail("expected a positive divisor");}
    if !a || b==mi_one {return a;}
    let mag=mi_abs(a);let q=mi_quotient(mag,b);
    if !mi_negative(a) {return q;}
    if mi_cmp(mi_mul(q,b),mag) {q=mi_add(q,mi_one);}
    return mi_neg(q);
}
fn mi_mod(a,b) {return mi_add(a,mi_neg(mi_mul(mi_floor(a,b),b)));}
fn mi_gcd(a,b) {
    a=mi_abs(a);b=mi_abs(b);
    while b {
        if b==mi_one {return b;}
        let r=mi_mod(a,b);a=b;b=r;
    }
    return a;
}
