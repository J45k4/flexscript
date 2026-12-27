import "certificate.flex";

// Search for a contradiction by projecting one monomial at a time.
// The search can be incomplete. Every retained row carries a derivation.
fn ml_cut(row) {
    let t=load64(row);let d=0;
    while t && load64(t) {
        d=mi_gcd(d,load64(t+8));
        if d==mi_one {return row;}
        t=load64(t+16);
    }
    if !d {return row;}
    return mr_row(mz_cut(load64(row),d),3,row,0,d,0);
}
fn ml_cancel(p,q,k) {
    let a=mi_abs(mz_coeff(load64(q),k));let b=mi_abs(mz_coeff(load64(p),k));
    return mr_row(mz_linear(a,load64(p),b,load64(q)),1,p,q,a,b);
}
// Working set: list, size, contradiction. Keep only the strongest copy
// of rows that agree everywhere except the constant.
fn ml_insert(set,row) {
    if load64(set+16) {return 0;}
    row=ml_cut(row);
    let p=load64(row);
    if mz_false(p) {store64(set+16,row);return 1;}
    if !p || !load64(p) {return 0;}
    let link=load64(set);
    while link {
        mv_spend(1);
        let q=load64(load64(link));let t=p;
        while q && t && load64(t) && load64(t)==load64(q) && !mi_cmp(load64(t+8),load64(q+8)) {
            t=load64(t+16);q=load64(q+16);
        }
        if mz_key(t)<=0 && mz_key(q)<=0 {
            if mi_cmp(mz_value(t),mz_value(q))>=0 {return 0;}
            store64(link,row);return 1;
        }
        link=load64(link+8);
    }
    if load64(set+8)>=1024 {return mv_fail("model projection row limit");}
    store64(set,mv_pair(row,load64(set)));store64(set+8,load64(set+8)+1);return 1;
}
fn ml_input(facts) {
    let set=mv_clear(24);
    while facts {
        ml_insert(set,mr_row(load64(facts),0,facts,0,0,0));
        facts=load64(facts+8);
    }
    return set;
}
// Counts of positive and negative occurrences are used only to order
// elimination. Forgetting a variable that occurs with just one sign is safe.
fn ml_keys(set) {
    let keys=0;let link=load64(set);
    while link {
        let t=load64(load64(link));
        while t && load64(t) {
            let key=load64(t);let k=keys;
            while k && load64(k)!=key {mv_spend(1);k=load64(k+24);}
            if !k {k=mv_clear(32);store64(k,key);store64(k+24,keys);keys=k;}
            let n=k+8+8*mi_negative(load64(t+8));
            store64(n,load64(n)+1);t=load64(t+16);
        }
        link=load64(link+8);
    }
    return keys;
}
// Substitute a known equality before projecting free variables. Otherwise
// eliminating a quotient first can lose the integer gap between two bounds.
fn ml_equality(set) {
    let i=load64(set);
    while i {
        let p=load64(load64(i));let t=p;
        while t && load64(t) && load64(t+8)!=mi_one && load64(t+8)!=mi_minus {t=load64(t+16);}
        if t && load64(t) {
            let opposite=mz_neg(p);let j=load64(i+8);
            while j {
                mv_spend(1);
                if mz_equal(opposite,load64(load64(j))) {
                    let eq=mv_take(24);store64(eq,load64(t));store64(eq+8,load64(i));store64(eq+16,load64(j));
                    return eq;
                }
                j=load64(j+8);
            }
        }
        i=load64(i+8);
    }
    return 0;
}
fn ml_project(set) {
    while load64(set) && !load64(set+16) {
        let eq=ml_equality(set);
        let keys=0;let pivot=0;let score=1048577;
        if eq {pivot=load64(eq);score=0;}
        else {keys=ml_keys(set);}
        while keys {
            let cost=load64(keys+8)*load64(keys+16);
            if cost<score || (cost==score && load64(keys)>pivot) {score=cost;pivot=load64(keys);}
            keys=load64(keys+24);
        }
        if !pivot || score>4096 {return 0;}
        let pos=0;let neg=0;let result=mv_clear(24);let link=load64(set);
        while link {
            let row=load64(link);let coeff=mz_coeff(load64(row),pivot);
            if !coeff {ml_insert(result,row);}
            else if eq {
                let opposite=load64(eq+8);
                if mi_negative(coeff)==mi_negative(mz_coeff(load64(opposite),pivot)) {opposite=load64(eq+16);}
                ml_insert(result,ml_cancel(row,opposite,pivot));
            }
            else if mi_negative(coeff) {neg=mv_pair(row,neg);}
            else {pos=mv_pair(row,pos);}
            link=load64(link+8);
        }
        while pos && !load64(result+16) {
            let p=neg;
            while p && !load64(result+16) {
                ml_insert(result,ml_cancel(load64(pos),load64(p),pivot));
                p=load64(p+8);
            }
            pos=load64(pos+8);
        }
        set=result;
    }
    return load64(set+16);
}

fn ml_bound(set,key,negative) {
    let link=load64(set);
    while link {
        mv_spend(1);
        let row=load64(link);let p=load64(row);
        if load64(p)==key && mi_negative(load64(p+8))==negative && mz_key(load64(p+16))<=0 {return row;}
        link=load64(link+8);
    }
    return 0;
}
// Expose bounds on factors before multiplying nonnegative rows. For example
// a*b and a*c can both profit from a bound on a obtained by eliminating d.
fn ml_bounds(set) {
    let step=0;
    while step<3 && !load64(set+16) {
        let link=load64(set);let changed=0;
        while link {
            let row=load64(link);let poly=load64(row);let keep=poly;
            if mz_key(load64(poly+16))>0 {
                while keep && load64(keep) {
                    let t=poly;let bound=row;
                    while t && load64(t) && bound {
                        if t!=keep {
                            let opposite=ml_bound(set,load64(t),!mi_negative(load64(t+8)));
                            if !opposite {bound=0;}
                            else {bound=ml_cancel(bound,opposite,load64(t));}
                        }
                        t=load64(t+16);
                    }
                    if bound && ml_insert(set,bound) {changed=1;}
                    keep=load64(keep+16);
                }
            }
            link=load64(link+8);
        }
        if !changed {return 0;}step=step+1;
    }
    return 0;
}
// Use only products whose quadratic terms occur in the input. This also
// gives the four usual product bounds from lower and upper factor bounds.
fn ml_useful(p,q,keys) {
    if load64(p)>=65536 || load64(q)>=65536 {return 0;}
    while p && load64(p) {
        let t=q;
        while t && load64(t) {
            let key=mz_pair(load64(p),load64(t));let k=keys;
            while k && load64(k)!=key {mv_spend(1);k=load64(k+24);}
            if !k {return 0;}
            t=load64(t+16);
        }
        p=load64(p+16);
    }
    return 1;
}
fn ml_products(set) {
    let keys=ml_keys(set);let k=keys;
    while k && load64(k)<65536 {k=load64(k+24);}
    if !k {return 0;}
    while k {
        let pair=load64(k);let key=pair/65536;
        if key && key==pair%65536 {
            ml_insert(set,mr_row(mz_term(pair,mi_one,0),4,key,0,0,0));
        }
        k=load64(k+24);
    }
    ml_bounds(set);
    let i=load64(set);
    while i && !load64(set+16) {
        let j=i;
        while j {
            let a=load64(i);let b=load64(j);
            if ml_useful(load64(a),load64(b),keys) {
                ml_insert(set,mr_row(mz_mul(load64(a),load64(b)),2,a,b,0,0));
            }
            j=load64(j+8);
        }
        i=load64(i+8);
    }
    ml_bounds(set);
    return 1;
}
// A projection may forget that x*y is a product or lose an integer gap.
// As a last resort split a factor or bisect a bounded integer interval.
// Bounds here are hints only. Both complementary cases must close against
// the original facts, with separate checked derivations in each branch.
fn ml_split(set) {
    let keys=ml_keys(set);let best=0;let score=4;
    while keys {
        let pair=load64(keys);
        let i=0;
        while i<1+(pair>=65536) {
            let key=pair%65536;if i {key=pair/65536;}
            let low=ml_bound(set,key,0);let high=ml_bound(set,key,1);
            let a=0;let b=0;
            if low {a=mi_neg(mz_value(load64(load64(low)+16)));}
            if high {b=mz_value(load64(load64(high)+16));}
            if !low || !high || mi_cmp(a,b)<0 {
                let cut=0;let rank=0;
                if low && !mi_negative(a) {cut=mi_add(a,mi_one);rank=2;}
                if high && mi_negative(b) {cut=b;rank=2;}
                if pair<65536 {rank=4;}
                if rank && low && high {
                    cut=mi_add(mi_floor(mi_add(a,b),mi_digit(2)),mi_one);
                    if pair<65536 {rank=3;}else {rank=1;}
                }
                if rank<score {
                    best=mz_offset(mz_variable(key),mi_neg(cut));score=rank;
                    if !rank {return best;}
                }
            }
            i=i+1;
        }
        keys=load64(keys+24);
    }
    return best;
}
fn ml_prove(facts,depth) {
    let mark=mv_cursor;
    let set=ml_input(facts);let saved=mv_cursor;
    let evidence=ml_project(set);let nonlinear=0;
    if !evidence {
        mv_cursor=saved;
        nonlinear=ml_products(set);
        if nonlinear {saved=mv_cursor;evidence=ml_project(set);}
    }
    if !evidence && depth {
        mv_cursor=saved;
        // A first round can tighten a factor to a single value. Use that
        // information before spending a split on another variable.
        if nonlinear {ml_products(set);}else {ml_bounds(set);}
        saved=mv_cursor;evidence=ml_project(set);
    }
    let ok=0;
    if evidence {
        if !mr_check(facts,evidence) {return mv_fail("invalid arithmetic certificate");}
        ok=1;
    } else if depth {
        mv_cursor=saved;
        let split=ml_split(set);
        if split {
            let other=mz_offset(mz_neg(split),mi_minus);
            ok=ml_prove(mv_pair(split,facts),depth-1) && ml_prove(mv_pair(other,facts),depth-1);
        }
    }
    mv_cursor=mark;return ok;
}
fn ml_refute(facts) {return ml_prove(facts,0);}
