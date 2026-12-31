// Shared input and evidence protocol for the portable drive studies.
// IEEE-754 words stay unrounded inside the solvers. Only translate at JSON
// boundaries. A completed calculation and a satisfied requirement differ.
import "linalg.flex";

fn drv_i(n) {return f64_from_i64(n);}
fn drv_sq(x) {return f64_mul(x,x);}
fn drv_scale(x,n) {return f64_mul(x,drv_i(n));}
fn drv_ratio(x,n) {return f64_div(x,drv_i(n));}
fn drv_rad(deg) {return drv_ratio(f64_mul(deg,cad_f64_pi()),180);}
fn drv_rads(rpm) {return drv_ratio(f64_mul(rpm,cad_f64_pi()),30);}
fn drv_tau() {return drv_scale(cad_f64_pi(),2);}

fn drv_first(a) {if !a {return 0;}return load64(a+16);}
fn drv_next(n) {if !n {return 0;}return load64(n+24);}
fn drv_at(a,i) {
    let v=drv_first(a);
    while v && i>0 {v=drv_next(v);i=i-1;}
    return v;
}
fn drv_zeros(bytes) {
    let data=m_take(bytes);let k=0;
    while k<bytes {store64(data+k,0);k=k+8;}
    return data;
}
fn drv_acc(p,x) {store64(p,f64_add(load64(p),x));return 0;}
fn drv_raw(n) {
    if j_kind(n)==1 {return drv_i(j_value(n));}
    if j_kind(n)==6 {return cad_f64_parse_str(j_value(n));}
    return f64_nan();
}
fn drv_get(o,key) {return drv_raw(j_get(o,key));}

// Keep 12 significant digits for small SI quantities and large lifetimes.
fn drv_json(x) {
    if !f64_is_finite(x) {return j_new(0,0);}
    if !cad_f64_abs(x) {return j_number(0);}
    let exp=0;let a=cad_f64_abs(x);
    while f64_lt(a,drv_i(100000000000)) {a=drv_scale(a,10);exp=exp-1;}
    while f64_ge(a,drv_i(1000000000000)) {a=drv_ratio(a,10);exp=exp+1;}
    let v=f64_to_i64_round(a);
    if f64_lt(x,0) {v= -v;}
    while exp<0 && v%10==0 {v=v/10;exp=exp+1;}
    if !exp {return j_number(v);}
    if exp>= -6 && exp<0 {let n=exp+6;while n>0 {v=v*10;n=n-1;}return cg_json_number(v);}
    return j_new(6,m_cat(j_signed(v),m_cat("e",j_signed(exp))));
}
fn drv_report(kind,model) {
    let out=j_object();
    cg_j_text(out,"kind",kind);cg_j_text(out,"model",model);
    j_add(out,"ok",j_new(5,1));j_add(out,"passed",j_new(5,1));
    cg_j_text(out,"status","passed");j_add(out,"issues",j_array());
    return out;
}
fn drv_severity(state) {
    if m_eq(state,"invalid") {return 3;}
    if m_eq(state,"failed") {return 2;}
    if m_eq(state,"unverified") {return 1;}
    return 0;
}
fn drv_flag(out,state,field,why) {
    let issue=j_object();cg_j_text(issue,"status",state);cg_j_text(issue,"field",field);
    cg_j_text(issue,"reason",why);j_add(j_get(out,"issues"),0,issue);
    if drv_severity(state)>drv_severity(j_string(out,"status")) {
        cg_j_text(out,"status",state);cg_j_set(out,"passed",j_new(5,0));
        if m_eq(state,"invalid") {cg_j_set(out,"ok",j_new(5,0));}
    }
    return out;
}
fn drv_invalid(out,key,why) {return drv_flag(out,"invalid",key,why);}
fn drv_missing(out,key) {return drv_flag(out,"unverified",key,"Input missing");}
fn drv_unknown(out,key,why) {return drv_flag(out,"unverified",key,why);}
fn drv_fail(out,key,why) {return drv_flag(out,"failed",key,why);}
fn drv_ready(out) {return j_value(j_get(out,"passed"));}
fn drv_put(out,key,x) {
    if !f64_is_finite(x) {return drv_invalid(out,key,"Non-finite calculation");}
    return cg_j_set(out,key,drv_json(x));
}
fn drv_check_num(out,n,key) {
    if !n {drv_missing(out,key);return 0;}
    let x=drv_raw(n);
    if !f64_is_finite(x) || f64_gt(cad_f64_abs(x),drv_i(1000000000000)) ||
        (cad_f64_abs(x) && f64_lt(cad_f64_abs(x),cad_f64_pow10(-15))) {
        drv_invalid(out,key,"Expected a finite engineering value, zero or magnitude 1e-15 to 1e12");return 0;
    }
    return x;
}
fn drv_num(out,o,key) {return drv_check_num(out,j_get(o,key),key);}
fn drv_nn(out,o,key) {
    let x=drv_num(out,o,key);
    if f64_lt(x,0) {drv_invalid(out,key,"Expected a non-negative value");}
    return x;
}
fn drv_pos(out,o,key) {
    let x=drv_num(out,o,key);
    if j_get(o,key) && !f64_gt(x,0) {drv_invalid(out,key,"Expected a positive value");}
    return x;
}
fn drv_eff(out,o,key) {
    let x=drv_pos(out,o,key);
    if f64_gt(x,cad_f64_one()) {drv_invalid(out,key,"Expected a fraction at most one");}
    return x;
}
fn drv_opt(out,o,key,def) {if !j_get(o,key) {return def;}return drv_num(out,o,key);}
fn drv_opt_nn(out,o,key,def) {if !j_get(o,key) {return def;}return drv_nn(out,o,key);}
fn drv_int(out,o,key,lo,hi) {
    let n=j_get(o,key);
    if !n {drv_missing(out,key);return 0;}
    if j_kind(n)!=1 || j_value(n)<lo || j_value(n)>hi {
        drv_invalid(out,key,m_cat("Expected an integer in ",m_cat(j_signed(lo),m_cat("..",j_signed(hi)))));return 0;
    }
    return j_value(n);
}
fn drv_opt_int(out,o,key,lo,hi,def) {
    if !j_get(o,key) {return def;}return drv_int(out,o,key,lo,hi);
}
fn drv_items(out,o,key,lo,hi) {
    let a=j_get(o,key);
    if !a {drv_missing(out,key);return 0;}
    if j_kind(a)!=3 || cg_j_count(a)<lo || cg_j_count(a)>hi {
        drv_invalid(out,key,m_cat("Expected an array of length ",m_cat(m_int(lo),m_cat("..",m_int(hi)))));return 0;
    }
    return a;
}
fn drv_obj(out,o,key) {
    let v=j_get(o,key);
    if !v {drv_missing(out,key);return 0;}
    if j_kind(v)!=4 {drv_invalid(out,key,"Expected an object");return 0;}
    return v;
}
fn drv_name(out,o,key) {
    let s=j_string(o,key);
    if !j_get(o,key) {drv_missing(out,key);}
    else if !m_len(s) {drv_invalid(out,key,"Expected a name");}
    return s;
}
fn drv_limit(out,key,value,limit) {
    if f64_gt(value,limit) {drv_fail(out,key,"Above maximum");}
    return 0;
}
fn drv_minimum(out,key,value,limit) {
    if f64_lt(value,limit) {drv_fail(out,key,"Below minimum");}
    return 0;
}
fn drv_add_report(out,row) {
    let kind=j_string(row,"kind");let state=j_string(row,"status");
    j_add(out,kind,row);
    if !drv_ready(row) {drv_flag(out,state,kind,"See component report");}
    return out;
}

// Natural logarithm for positive normal numbers. Reduce to [1,2), then
// use the rapidly convergent atanh series with |z| <= 1/3.
fn drv_log(x) {
    let e=f64_exponent(x);
    if e==0 || e==2047 || f64_lt(x,0) {return f64_nan();}
    let a=cad_f64_one()|f64_fraction(x);
    let z=f64_div(f64_sub(a,cad_f64_one()),f64_add(a,cad_f64_one()));
    let term=z;let sum=z;let i=3;
    while i<37 {term=f64_mul(term,drv_sq(z));sum=f64_add(sum,drv_ratio(term,i));i=i+2;}
    return f64_add(drv_scale(sum,2),drv_scale(0x3fe62e42fefa39ef,e-1023));
}
fn drv_pow(x,p) {return f64_exp(f64_mul(drv_log(x),p));}
fn drv_copy_setting(dst,src,key) {
    if j_get(src,key) && !j_get(dst,key) {j_add(dst,key,cg_json_copy(j_get(src,key)));}
    return 0;
}
