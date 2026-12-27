import "terms.flex";

// Search for small concrete examples. -1 denotes an unassigned value,
// distinct from the pointer to the mathematical integer minus one.
// A missed witness can only give UNPROVED. Every successful candidate is
// evaluated again from a complete assignment, without polynomial lowering.
global mw_values=0;
global mw_cache=0;
global mw_epoch=0;
global mw_choices=0;
global mw_count=0;
global mw_tries=0;
global mw_visited=0;
global mw_hints=0;
global mw_need=0;
global mw_maps=0;
global mw_replaying=0;
fn mw_bool(value) {if value {return mi_one;}return 0;}
fn mw_lookup(map,key) {
    let entry=mw_maps;
    while entry {
        mv_spend(1);
        if load64(entry)==map && !mi_cmp(load64(entry+8),key) {return load64(entry+16);}
        entry=load64(entry+24);
    }
    return 0;
}
fn mw_compute(term) {
    let op=load64(term);let x=mt_value(term);let y=load64(term+24);let z=load64(term+32);
    if op==mt_literal {return x;}
    if op==mt_read {
        let key=mw_eval(y);
        if key== -1 {return -1;}
        if mw_replaying {return mw_lookup(x,key);}
    }
    if op==mt_variable || op==mt_read {
        let v=load64(mw_values+mt_id(term)*8);
        if v== -1 && !mw_need {mw_need=term;}
        return v;
    }
    let a=mw_eval(x);
    if op==mt_not {if a== -1 {return -1;}return mw_bool(!a);}
    if op==mt_ite {
        if a== -1 {return -1;}
        if a {return mw_eval(y);}return mw_eval(z);
    }
    if op==mt_and && !a {return 0;}
    if op==mt_or && a==mi_one {return mi_one;}
    let b=mw_eval(y);
    if op==mt_and && !b {return 0;}
    if op==mt_or && b==mi_one {return mi_one;}
    if a== -1 || b== -1 {return -1;}
    if op==mt_and {return mi_one;}
    if op==mt_or {return 0;}
    if op==mt_equal {return mw_bool(!mi_cmp(a,b));}
    if op==mt_le {return mw_bool(mi_cmp(a,b)<=0);}
    if op==mt_add {return mi_add(a,b);}
    if op==mt_mul {return mi_mul(a,b);}
    if op==mt_div || op==mt_mod {
        if !b || mi_negative(b) {return -1;}
        if op==mt_div {return mi_floor(a,b);}
        return mi_mod(a,b);
    }
    return mv_fail("unknown ground operation");
}
fn mw_eval(term) {
    let slot=mw_cache+16*mt_id(term);
    if load64(slot)!=mw_epoch {
        mv_spend(1);
        let value=mw_compute(term);
        store64(slot,mw_epoch);store64(slot+8,value);
    }
    return load64(slot+8);
}
fn mw_test(premise,negation) {
    mw_epoch=mw_epoch+1;mw_need=0;
    let a=mw_eval(premise);
    if negation && a {
        let b=mw_eval(negation);
        if !b || a==mi_one {a=b;}
    }
    return a;
}
fn mw_add(value) {
    if mw_count>=96 {return 0;}
    let i=0;
    while i<mw_count {
        if !mi_cmp(value,load64(mw_choices+i*8)) {return 0;}
        i=i+1;
    }
    store64(mw_choices+mw_count*8,value);mw_count=mw_count+1;return 0;
}
// A global Cartesian search can spend its whole budget on small values of
// the first variable. Give each symbol a short list of its own comparison
// boundaries to try before widening the domain for all symbols.
fn mw_hint(slot,value) {
    if !value || !mi_cmp(value,mi_one) || !mi_cmp(value,mi_minus) {return 0;}
    let p=load64(slot);let n=0;
    while p {
        if !mi_cmp(value,load64(p)) {return 0;}
        n=n+1;if n>=12 {return 0;}
        p=load64(p+8);
    }
    store64(slot,mv_pair(value,load64(slot)));return 0;
}
fn mw_bounds(term,bound) {
    let op=load64(term);
    if (op!=mt_variable && op!=mt_read) || load64(bound)!=mt_literal {return 0;}
    let slot=mw_hints+mt_id(term)*8;let v=mt_value(bound);
    mw_hint(slot,mi_add(v,mi_minus));mw_hint(slot,mi_add(v,mi_one));mw_hint(slot,v);
    return 0;
}
fn mw_collect(term) {
    if !term || load8(mw_visited+mt_id(term)) {return 0;}
    store8(mw_visited+mt_id(term),1);
    let op=load64(term);
    if op==mt_literal && mt_sort(term)==mt_int {
        let v=mt_value(term);
        mw_add(v);mw_add(mi_add(v,mi_one));mw_add(mi_add(v,mi_minus));
    }
    if op==mt_le || op==mt_equal {
        let x=mt_value(term);let y=load64(term+24);
        mw_bounds(x,y);mw_bounds(y,x);
    }
    if op>mt_variable {
        mw_collect(mt_value(term));mw_collect(load64(term+24));mw_collect(load64(term+32));
    }
    return 0;
}
// Try small multiples of constants and nearby quotient boundaries too.
// Choices affect completeness of the search, never acceptance of a proof.
fn mw_boundaries() {
    let n=mw_count;let i=3;
    while i<n && mw_count<96 {
        let value=load64(mw_choices+i*8);let j=2;
        if mi_count(value)<250 {
            while j<=6 && mw_count<96 {
                mw_add(mi_mul(value,mi_digit(j)));j=j+1;
            }
        }
        i=i+1;
    }
    return 0;
}
// Pick a value only when evaluation actually needs it. In particular a
// short-circuited branch cannot exhaust the search on irrelevant symbols.
fn mw_search(premise,negation,depth,domain,attempts) {
    if mw_tries>=attempts || depth>256 {return 0;}
    mw_tries=mw_tries+1;
    let mark=mv_cursor;
    let partial=mw_test(premise,negation);
    mv_cursor=mark;
    if !partial {return 0;}
    if partial==mi_one {return 1;}
    if !mw_need {return 0;}
    let slot=mw_values+mt_id(mw_need)*8;let limit=domain;let hints=0;
    if mt_sort(mw_need)==mt_bool {limit=2;}
    else if !domain {hints=load64(mw_hints+mt_id(mw_need)*8);limit=3;}
    let i=0;
    while (hints || i<limit) && mw_tries<attempts {
        if i<limit {store64(slot,load64(mw_choices+i*8));i=i+1;}
        else {store64(slot,load64(hints));hints=load64(hints+8);}
        if mw_search(premise,negation,depth+1,domain,attempts) {return 1;}
    }
    store64(slot,-1);return 0;
}
// Materialize just the reads used by the complete candidate. Each map
// has default zero. Earlier reads take precedence when two keys coincide,
// exactly as in mt_select. A second evaluation consults this concrete map.
fn mw_materialize(premise,negation) {
    let i=0;
    while i<=mt_count {
        if load64(mw_values+i*8)== -1 {store64(mw_values+i*8,0);}
        i=i+1;
    }
    if mw_test(premise,negation)!=mi_one {return 0;}
    let read=mt_reads;
    while read {
        let raw=load64(read);let slot=mw_cache+16*mt_id(raw);
        if load64(slot)==mw_epoch {
            let key=mw_eval(load64(raw+24));let value=load64(slot+8);
            if key== -1 || value== -1 {return 0;}
            if value {
                let entry=mv_take(32);store64(entry,mt_value(raw));store64(entry+8,key);
                store64(entry+16,value);store64(entry+24,mw_maps);mw_maps=entry;
            }
        }
        read=load64(read+16);
    }
    mw_replaying=1;
    return mw_test(premise,negation)==mi_one;
}
fn mw_print_map(variable) {
    mv_print("constant map 0");
    let entry=mw_maps;
    while entry {
        if load64(entry)==variable {
            mv_print("\n  ");mv_print(mt_value(variable));mv_print("[");mi_print(load64(entry+8));
            mv_print("] = ");mi_print(load64(entry+16));
        }
        entry=load64(entry+24);
    }
    return 0;
}
fn mw_witness(premise,negation,show) {
    let mark=mv_cursor;
    mw_values=mv_take((mt_count+1)*8);mw_choices=mv_take(96*8);mw_count=0;mw_tries=0;
    mw_cache=mv_clear((mt_count+1)*16);mw_epoch=0;
    mw_hints=mv_clear((mt_count+1)*8);
    mw_visited=mv_clear(mt_count+1);mw_maps=0;mw_replaying=0;
    mw_add(0);mw_add(mi_one);mw_add(mi_minus);
    let i=2;
    while i<=8 {mw_add(mi_digit(i));mw_add(mi_neg(mi_digit(i)));i=i+1;}
    let small=mw_count;
    mw_collect(premise);mw_collect(negation);
    i=0;
    while i<=mt_count {store64(mw_values+i*8,-1);i=i+1;}
    let found=mw_search(premise,negation,0,3,2000);
    if !found {found=mw_search(premise,negation,0,7,6000);}
    // Domain zero tries 0, 1 and -1 followed by each symbol's local limits.
    if !found {found=mw_search(premise,negation,0,0,9000);}
    if !found {found=mw_search(premise,negation,0,small,12000);}
    if !found {mw_boundaries();found=mw_search(premise,negation,0,mw_count,30000);}
    if found {
        if !mw_materialize(premise,negation) {return mv_fail("invalid model witness");}
        if show {
            mv_print("COUNTEREXAMPLE model ");mv_print(mv_label);mv_print("\n");
            i=0;
            while i<mt_nvars {
                let variable=load64(mt_variables+i*8);let value=load64(mw_values+mt_id(variable)*8);
                mv_print("  ");mv_print(mt_value(variable));mv_print(" = ");
                if mt_sort(variable)==mt_bool {
                    if value {mv_print("true");}else {mv_print("false");}
                } else if mt_sort(variable)==mt_array {mw_print_map(variable);}
                else {mi_print(value);}
                mv_print("\n");i=i+1;
            }
            mv_print("  concrete replay: premises and negated claim satisfied\n");
        }
    }
    mv_cursor=mark;return found;
}
