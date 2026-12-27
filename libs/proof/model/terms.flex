import "integer.flex";

// Hash-consed typed terms. Each node stores operator, sort, up to three
// operands, variable ID, depth, chain. IDs are local to the model file.
global mt_int=1;
global mt_bool=2;
global mt_array=3;
global mt_literal=1;
global mt_variable=2;
global mt_not=3;
global mt_and=4;
global mt_or=5;
global mt_ite=6;
global mt_equal=7;
global mt_le=8;
global mt_add=9;
global mt_mul=10;
global mt_div=11;
global mt_mod=12;
global mt_store=13;
global mt_read=14;

global mt_table=0;
global mt_count=0;
global mt_variables=0;
global mt_nvars=0;
global mt_false=0;
global mt_true=0;
global mt_reads=0;
global mt_linear=0;
global mt_arrays=1;

fn mt_sort(term) {return load64(term+8);}
fn mt_id(term) {return load64(term+40);}
fn mt_value(term) {return load64(term+16);}
fn mt_require(term,sort) {
    if !term || mt_sort(term)!=sort {return mv_fail("model sort mismatch");}
    return term;
}
fn mt_make(op,sort,x,y,z) {
    mv_spend(1);
    let hash=x;
    if op==mt_literal && x {hash=load64(x+8)*17+load64(x);}
    let slot=mt_table+8*((op*131+sort*71+hash*13+y*23+z*37)&4095);
    let item=load64(slot);
    while item {
        mv_spend(1);
        if load64(item)==op && mt_sort(item)==sort && load64(item+24)==y && load64(item+32)==z {
            if mt_value(item)==x || (op==mt_literal && mi_cmp(mt_value(item),x)==0) {return item;}
        }
        item=load64(item+56);
    }
    let depth=1;
    if op>mt_variable {
        depth=load64(x+48)+1;
        if y && load64(y+48)>=depth {depth=load64(y+48)+1;}
        if z && load64(z+48)>=depth {depth=load64(z+48)+1;}
    }
    if depth>192 || mt_count>=65535 {return mv_fail("model expression capacity exceeded");}
    item=mv_take(64);mt_count=mt_count+1;
    store64(item,op);store64(item+8,sort);store64(item+16,x);
    store64(item+24,y);store64(item+32,z);store64(item+40,mt_count);
    store64(item+48,depth);store64(item+56,load64(slot));store64(slot,item);
    return item;
}
fn mt_init() {
    mi_init();mt_table=mv_clear(4096*8);mt_count=0;mt_reads=0;
    mt_linear=0;mt_arrays=1;
    mt_variables=mv_clear(128*8);mt_nvars=0;
    mt_false=mt_make(mt_literal,mt_bool,0,0,0);
    mt_true=mt_make(mt_literal,mt_bool,mi_one,0,0);
    return 1;
}
fn mt_declare(name,sort) {
    if mt_nvars>=128 {return mv_fail("too many model variables");}
    let item=mt_make(mt_variable,sort,name,mt_nvars,0);
    store64(mt_variables+mt_nvars*8,item);
    mt_nvars=mt_nvars+1;return item;
}
fn mt_num(n) {return mt_make(mt_literal,mt_int,n,0,0);}
fn mt_truth(b) {if b {return mt_true;}return mt_false;}
fn mt_flip(x) {
    mt_require(x,mt_bool);
    if x==mt_false {return mt_true;}if x==mt_true {return mt_false;}
    if load64(x)==mt_not {return mt_value(x);}
    return mt_make(mt_not,mt_bool,x,0,0);
}
fn mt_boolean(op,x,y) {
    mt_require(x,mt_bool);mt_require(y,mt_bool);
    if x==y {return x;}
    let neutral=mt_true;if op==mt_or {neutral=mt_false;}
    if x==neutral {return y;}if y==neutral {return x;}
    if x==mt_true || x==mt_false {return x;}
    if y==mt_true || y==mt_false {return y;}
    return mt_make(op,mt_bool,x,y,0);
}
fn mt_choice(c,x,y) {
    mt_require(c,mt_bool);mt_require(x,mt_sort(y));
    if c==mt_true || x==y {return x;}if c==mt_false {return y;}
    if x==mt_true && y==mt_false {return c;}
    if x==mt_false && y==mt_true {return mt_flip(c);}
    return mt_make(mt_ite,mt_sort(x),c,x,y);
}
fn mt_arithmetic(op,x,y) {
    mt_require(x,mt_int);mt_require(y,mt_int);
    if mt_linear && load64(y)!=mt_literal {
        if (op==mt_mul && load64(x)!=mt_literal) || op==mt_div || op==mt_mod {
            return mv_fail("nonlinear expression in linear model logic");
        }
    }
    if (op==mt_div || op==mt_mod) && load64(y)==mt_literal {
        if !mt_value(y) || mi_negative(mt_value(y)) {return mv_fail("expected a positive divisor");}
    }
    if load64(x)==mt_literal && load64(y)==mt_literal {
        let a=mt_value(x);let b=mt_value(y);
        if op==mt_add {return mt_num(mi_add(a,b));}
        if op==mt_mul {return mt_num(mi_mul(a,b));}
        if op==mt_div {return mt_num(mi_floor(a,b));}
        if op==mt_mod {return mt_num(mi_mod(a,b));}
    }
    // A mod node refers to the same quotient as div, including in an
    // expanded definition. Its ground evaluation uses Euclidean remainder.
    let quotient=0;
    if op==mt_mod {quotient=mt_make(mt_div,mt_int,x,y,0);}
    return mt_make(op,mt_int,x,y,quotient);
}
fn mt_minus(x) {return mt_arithmetic(mt_mul,mt_num(mi_minus),x);}
fn mt_order(x,y) {
    mt_require(x,mt_int);mt_require(y,mt_int);
    if x==y {return mt_true;}
    if load64(x)==mt_literal && load64(y)==mt_literal {return mt_truth(mi_cmp(mt_value(x),mt_value(y))<=0);}
    return mt_make(mt_le,mt_bool,x,y,0);
}

// A store changes one key. For repeated reads from a base map, reuse the
// earliest value at any equal index, even when the key syntax differs.
fn mt_select(map,key) {
    mt_require(map,mt_array);mt_require(key,mt_int);
    let op=load64(map);
    if op==mt_store {
        return mt_choice(mt_eq(key,load64(map+24)),load64(map+32),mt_select(mt_value(map),key));
    }
    if op==mt_ite {
        return mt_choice(mt_value(map),mt_select(load64(map+24),key),mt_select(load64(map+32),key));
    }
    let raw=mt_make(mt_read,mt_int,map,key,0);let result=raw;let read=mt_reads;
    while read {
        mv_spend(1);
        let prior=load64(read);
        if prior==raw {return load64(read+8);}
        if mt_value(prior)==map {result=mt_choice(mt_eq(key,load64(prior+24)),prior,result);}
        read=load64(read+16);
    }
    read=mv_take(24);store64(read,raw);store64(read+8,result);
    store64(read+16,mt_reads);mt_reads=read;return result;
}
// Maps with a common base agree outside their finite write sets. Check
// every written key on both sides. Different bases need extensionality
// over an unbounded domain, which this fragment deliberately rejects.
fn mt_compare_writes(map,base,x,y) {
    mv_spend(1);
    if map==base {return mt_true;}
    let op=load64(map);
    if op==mt_ite {
        return mt_boolean(mt_and,mt_compare_writes(load64(map+24),base,x,y),mt_compare_writes(load64(map+32),base,x,y));
    }
    if op!=mt_store {return mv_fail("map equality requires a common base");}
    let key=load64(map+24);
    let same=mt_eq(mt_select(x,key),mt_select(y,key));
    return mt_boolean(mt_and,same,mt_compare_writes(mt_value(map),base,x,y));
}
fn mt_map_eq(x,y) {
    let base=x;
    while load64(base)!=mt_variable {
        if load64(base)==mt_ite {base=load64(base+24);}
        else {base=mt_value(base);}
    }
    return mt_boolean(mt_and,mt_compare_writes(x,base,x,y),mt_compare_writes(y,base,x,y));
}
fn mt_eq(x,y) {
    mt_require(x,mt_sort(y));
    if x==y {return mt_true;}
    if mt_sort(x)==mt_bool {return mt_choice(x,y,mt_flip(y));}
    if mt_sort(x)==mt_array {return mt_map_eq(x,y);}
    if load64(x)==mt_literal && load64(y)==mt_literal {return mt_truth(!mi_cmp(mt_value(x),mt_value(y)));}
    return mt_make(mt_equal,mt_bool,x,y,0);
}
