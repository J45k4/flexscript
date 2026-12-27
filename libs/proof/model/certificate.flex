import "polynomial.flex";

// A proof row asserts that its polynomial is >= 0. Layout: polynomial,
// rule, left, right, left scale or divisor, right scale. Rule 0 points to
// an original premise in the immutable list supplied by the case checker.
// Rule 4 names a single integer variable whose square is nonnegative.
// Search may discard rows or stop early. Only a checked negative constant
// can close a case. No search caches or pivot choices are used here.
fn mr_row(poly,rule,left,right,a,b) {
    let p=mv_take(48);
    store64(p,poly);store64(p+8,rule);store64(p+16,left);store64(p+24,right);
    store64(p+32,a);store64(p+40,b);return p;
}
fn mr_step(facts,row,depth,seen) {
    if !row || depth>256 {return 0;}
    mv_spend(1);
    let slot=seen+((row/8)%257)*8;
    if load64(slot)==row {return 1;}
    let poly=load64(row);let rule=load64(row+8);
    let left=load64(row+16);let right=load64(row+24);
    let a=load64(row+32);let b=load64(row+40);
    if rule==0 {
        let p=facts;
        while p && p!=left {p=load64(p+8);}
        if !p || !mz_equal(poly,load64(p)) {return 0;}
    } else if rule==4 {
        if left<=0 || left>=65536 || right || a || b {return 0;}
        if !mz_equal(poly,mz_term(mz_pair(left,left),mi_one,0)) {return 0;}
    } else {
        if rule<1 || rule>3 || !mr_step(facts,left,depth+1,seen) {return 0;}
        let expected=0;
        if rule==3 {
            if !a || mi_negative(a) {return 0;}
            let t=load64(left);
            while t && load64(t) {
                if mi_mod(load64(t+8),a) {return 0;}
                t=load64(t+16);
            }
            expected=mz_cut(load64(left),a);
        } else {
            if !mr_step(facts,right,depth+1,seen) {return 0;}
            if rule==1 {
                if mi_negative(a) || mi_negative(b) {return 0;}
                expected=mz_linear(a,load64(left),b,load64(right));
            } else {
                expected=mz_mul(load64(left),load64(right));
            }
        }
        if !mz_equal(poly,expected) {return 0;}
    }
    store64(slot,row);return 1;
}
fn mr_check(facts,row) {
    if !row || !mz_false(load64(row)) {return 0;}
    let mark=mv_cursor;
    let ok=mr_step(facts,row,0,mv_clear(257*8));
    mv_cursor=mark;return ok;
}
