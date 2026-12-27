import "integer.flex";

// Immutable sparse polynomials in descending monomial order. A node stores
// key, nonzero coefficient and next. Key 0 is the constant. Keys 1..65535
// denote variables, larger keys encode a sorted pair of variable IDs.
fn mz_term(key,coeff,next) {
    if !coeff {return next;}
    let p=mv_take(24);store64(p,key);store64(p+8,coeff);store64(p+16,next);return p;
}
fn mz_number(a) {return mz_term(0,a,0);}
fn mz_variable(id) {
    if id<=0 || id>=65536 {return mv_fail("polynomial variable limit");}
    return mz_term(id,mi_one,0);
}
fn mz_value(p) {
    if !p {return 0;}
    if load64(p) {return mv_fail("expected a constant");}
    return load64(p+8);
}
fn mz_key(p) {if !p {return -1;}return load64(p);}
fn mz_coeff(p,k) {
    while p && load64(p)>k {p=load64(p+16);}
    if p && load64(p)==k {return load64(p+8);}
    return 0;
}
fn mz_equal(p,q) {
    while p!=q {
        if !p || !q || load64(p)!=load64(q) || mi_cmp(load64(p+8),load64(q+8)) {return 0;}
        p=load64(p+16);q=load64(q+16);
    }
    return 1;
}
fn mz_count(p) {
    let count=0;
    while p {count=count+1;p=load64(p+16);}
    return count;
}
// Merge two sorted lists to compute a*p + b*q.
fn mz_linear(a,p,b,q) {
    let head=mv_take(8);let tail=head;let n=0;
    while p || q {
        if (!q && a==mi_one) || (!p && b==mi_one) {
            let rest=p;if !rest {rest=q;}
            if n && n+mz_count(rest)>256 {return mv_fail("polynomial term limit");}
            store64(tail,rest);return load64(head);
        }
        let x=mz_key(p);let y=mz_key(q);let coeff=0;let key=x;
        if x>=y {coeff=mi_mul(a,load64(p+8));p=load64(p+16);}
        if y>=x {key=y;coeff=mi_add(coeff,mi_mul(b,load64(q+8)));q=load64(q+16);}
        if coeff {
            let item=mz_term(key,coeff,0);store64(tail,item);tail=item+16;
            n=n+1;if n>256 {return mv_fail("polynomial term limit");}
        }
    }
    store64(tail,0);return load64(head);
}
fn mz_add(p,q) {return mz_linear(mi_one,p,mi_one,q);}
fn mz_sub(p,q) {return mz_linear(mi_one,p,mi_minus,q);}
fn mz_neg(p) {return mz_linear(mi_minus,p,0,0);}
fn mz_offset(p,d) {return mz_add(p,mz_number(d));}
fn mz_pair(x,y) {
    if !x {return y;}if !y {return x;}
    if x>=65536 || y>=65536 {return mv_fail("model polynomial degree exceeds two");}
    if x<y {return x*65536+y;}return y*65536+x;
}
fn mz_mul(p,q) {
    if !p || !q {return 0;}
    if !load64(p) {return mz_linear(load64(p+8),q,0,0);}
    if !load64(q) {return mz_linear(load64(q+8),p,0,0);}
    let out=0;
    while p {
        let t=q;
        while t {
            let k=mz_pair(load64(p),load64(t));
            out=mz_add(out,mz_term(k,mi_mul(load64(p+8),load64(t+8)),0));
            t=load64(t+16);
        }
        p=load64(p+16);
    }
    return out;
}
// For an integer-valued polynomial p >= 0, divide all nonconstant
// coefficients exactly. Round the constant down, including when negative.
fn mz_cut(p,d) {
    if !d || mi_negative(d) {return mv_fail("invalid cutting divisor");}
    let head=mv_take(8);let tail=head;
    while p {
        let k=load64(p);let a=load64(p+8);let q=mi_floor(a,d);
        if k && mi_cmp(mi_mul(q,d),a) {return mv_fail("inexact integer cut");}
        if q {
            let item=mz_term(k,q,0);store64(tail,item);tail=item+16;
        }
        p=load64(p+16);
    }
    store64(tail,0);return load64(head);
}
fn mz_false(p) {return p && !load64(p) && mi_negative(load64(p+8));}
