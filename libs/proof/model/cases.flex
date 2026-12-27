import "terms.flex";
import "eliminate.flex";

// Structural refutation of a conjunction. A signed term on the work list
// must hold (positive) or fail (negative). The proof kernel checks every
// alternative. Search only supplies certificates for arithmetic leaves.
global mb_known=0;
global mb_guard=0;
global mb_divisions=0;
global mb_depth=0;
global mb_splits=0;

fn mb_sign(term) {return load64(mb_known+mt_id(term)*8);}

// Quotients are fresh integer variables. Keep division obligations separate
// from the path constraints until the sign of each divisor is established.
// For a symbolic divisor even the remainder starts out unconstrained.
fn mb_division(term,n,d) {
    let div=term;let rem=0;
    if load64(term)==mt_mod {div=load64(term+32);rem=mz_variable(mt_id(term));}
    let q=mz_variable(mt_id(div));let residue=mz_sub(n,mz_mul(d,q));
    if mz_key(d)==0 && !mi_negative(mz_value(d)) {rem=0;}
    let link=mb_divisions;
    while link && load64(link)!=term {link=load64(link+32);}
    if !link {
        link=mv_take(40);store64(link,term);store64(link+8,d);
        store64(link+16,residue);store64(link+24,rem);store64(link+32,mb_divisions);
        mb_divisions=link;
    }
    if div==term {return q;}
    if rem {return rem;}return residue;
}
fn mb_poly(term) {
    mv_spend(1);
    let op=load64(term);let x=mt_value(term);let y=load64(term+24);
    if op==mt_literal {return mz_number(x);}
    if op==mt_variable || op==mt_read {return mz_variable(mt_id(term));}
    if op==mt_ite {
        let known=mb_sign(x);
        if !known {mb_guard=x;return 0;}
        if known<0 {return mb_poly(load64(term+32));}
        return mb_poly(y);
    }
    let a=mb_poly(x);if mb_guard {return 0;}
    let b=mb_poly(y);if mb_guard {return 0;}
    if op==mt_add {return mz_add(a,b);}
    if op==mt_mul {return mz_mul(a,b);}
    if op==mt_div || op==mt_mod {return mb_division(term,a,b);}
    return mv_fail("unknown polynomial operator");
}

fn mb_close(facts) {
    let original=facts;let div=mb_divisions;
    while div {
        let divisor=load64(div+8);let residue=load64(div+16);let rem=load64(div+24);
        if mz_key(divisor)<=0 {
            if mi_cmp(mz_value(divisor),0)<=0 {return ml_refute(original);}
        } else if !ml_refute(mv_pair(mz_neg(divisor),original)) {
            return 0;
        }
        // d > 0 entails 0 <= n - d*q <= d-1. These two inequalities
        // uniquely specify floor(n/d) over the integers for either sign of n.
        facts=mv_pair(residue,mv_pair(mz_offset(mz_sub(divisor,residue),mi_minus),facts));
        if rem {facts=mv_pair(mz_sub(rem,residue),mv_pair(mz_sub(residue,rem),facts));}
        div=load64(div+32);
    }
    return ml_prove(facts,mb_splits);
}
fn mb_assume(row,rest,facts) {
    if mz_false(row) {return 1;}
    if mz_key(row)>0 {facts=mv_pair(row,facts);}
    return mb_cases(rest,facts);
}
// A contradiction in the current bounds closes every remaining alternative.
// Check it before duplicating a branch. Leave the more expensive nonlinear
// search for complete cases. The same certificate checker runs here.
fn mb_inconsistent(facts) {
    if !facts || !load64(facts+8) {return 0;}
    let p=facts;
    while p {
        mv_spend(1);
        if mz_key(load64(p))>=65536 {return 0;}
        p=load64(p+8);
    }
    return ml_refute(facts);
}
fn mb_reduce(term,sign,rest,facts,delta) {
    let op=load64(term);let x=mt_value(term);let y=load64(term+24);let z=load64(term+32);
    if op==mt_variable {return mb_cases(rest,facts);}
    if op==mt_not {return mb_cases(mv_pair(-sign*x,rest),facts);}
    if op==mt_ite {
        return mb_cases(mv_pair(x,mv_pair(sign*y,rest)),facts) &&
            mb_cases(mv_pair(-x,mv_pair(sign*z,rest)),facts);
    }
    if op==mt_and || op==mt_or {
        if (op==mt_and)==(sign>0) {
            return mb_cases(mv_pair(sign*x,mv_pair(sign*y,rest)),facts);
        }
        if mb_inconsistent(facts) {return 1;}
        return mb_cases(mv_pair(sign*x,rest),facts) && mb_cases(mv_pair(sign*y,rest),facts);
    }
    // delta = y - x. Over integers, strict positivity means >= 1.
    if op==mt_le {
        if sign>0 {return mb_assume(delta,rest,facts);}
        return mb_assume(mz_offset(mz_neg(delta),mi_minus),rest,facts);
    }
    if op==mt_equal {
        if sign>0 {
            if !delta {return mb_cases(rest,facts);}
            if !load64(delta) {return 1;}
            return mb_cases(rest,mv_pair(delta,mv_pair(mz_neg(delta),facts)));
        }
        return mb_assume(mz_offset(delta,mi_minus),rest,facts) &&
            mb_assume(mz_offset(mz_neg(delta),mi_minus),rest,facts);
    }
    return mv_fail("unknown Boolean operator");
}
fn mb_step(todo,facts) {
    if !todo {return mb_close(facts);}
    let term=load64(todo);let rest=load64(todo+8);let sign=1;
    if term<0 {term= -term;sign= -1;}
    let op=load64(term);let slot=mb_known+mt_id(term)*8;
    if op==mt_literal {return (sign>0)!=!!mt_value(term) || mb_cases(rest,facts);}
    if load64(slot) {return sign!=load64(slot) || mb_cases(rest,facts);}
    let delta=0;
    if op==mt_le || op==mt_equal {
        mb_guard=0;
        let x=mb_poly(mt_value(term));let y=0;
        if !mb_guard {y=mb_poly(load64(term+24));}
        if mb_guard {
            let c=mb_guard;
            return mb_cases(mv_pair(c,todo),facts) && mb_cases(mv_pair(-c,todo),facts);
        }
        delta=mz_sub(y,x);
    }
    store64(slot,sign);
    let ok=mb_reduce(term,sign,rest,facts,delta);
    store64(slot,0);return ok;
}
fn mb_cases(todo,facts) {
    mv_spend(1);mb_depth=mb_depth+1;
    if mb_depth>768 {return mv_fail("model case depth exceeded");}
    let mark=mv_cursor;let divisions=mb_divisions;
    let ok=mb_step(todo,facts);
    mb_divisions=divisions;mv_cursor=mark;mb_depth=mb_depth-1;return ok;
}
fn mb_refute(premise,negation,splits) {
    let mark=mv_cursor;
    mb_known=mv_clear((mt_count+1)*8);mb_depth=0;mb_divisions=0;mb_splits=splits;
    let ok=mb_cases(mv_pair(premise,mv_pair(negation,0)),0);
    mv_cursor=mark;return ok;
}
