// Signed dimensional chains. Each bound is evaluated at the same assembly
// temperature, so common thermal expansion cancels in a differential fit.
import "drive-common.flex";

fn cad_tolerance_stack(spec) {
    let out=drv_report("tolerance_stack","Signed worst-case dimensions with linear thermal expansion");
    let terms=drv_items(out,spec,"terms",1,128);
    let cold=drv_opt(out,spec,"minDeltaK",0);let hot=drv_opt(out,spec,"maxDeltaK",0);
    if f64_gt(cold,hot) {return drv_invalid(out,"maxDeltaK","Reversed temperature interval");}
    let has_min=j_get(spec,"minMm");let has_max=j_get(spec,"maxMm");
    let lo=drv_opt(out,spec,"minMm",0);let hi=drv_opt(out,spec,"maxMm",0);
    if has_min && has_max && f64_gt(lo,hi) {return drv_invalid(out,"maxMm","Reversed fit interval");}
    if !drv_ready(out) {return out;}
    let lower=0;let upper=0;let nominal=0;let end=0;
    while end<2 {
        let t=cold;if end {t=hot;}
        let low=0;let high=0;let p=drv_first(terms);
        while p {
            let d=drv_num(out,p,"nominalMm");
            let minus=drv_nn(out,p,"minusMm");let plus=drv_nn(out,p,"plusMm");
            let s=drv_int(out,p,"sign",-1,1);
            if j_get(p,"sign") && !s {return drv_invalid(out,"sign","Use -1 or +1 for a dimension");}
            let alpha=0;
            if cad_f64_abs(cold) || cad_f64_abs(hot) {alpha=drv_num(out,p,"alphaPpmK");}
            let factor=f64_add(cad_f64_one(),drv_ratio(f64_mul(t,alpha),1000000));
            if !drv_ready(out) {return out;}
            if !f64_gt(factor,0) {return drv_invalid(out,"alphaPpmK","Non-positive thermal scale");}
            let a=f64_mul(f64_sub(d,minus),drv_scale(factor,s));
            let b=f64_mul(f64_add(d,plus),drv_scale(factor,s));
            if !end {nominal=f64_add(nominal,drv_scale(d,s));}
            low=f64_add(low,cad_f64_min(a,b));high=f64_add(high,cad_f64_max(a,b));
            p=drv_next(p);
        }
        if !end || f64_lt(low,lower) {lower=low;drv_put(out,"atMinDeltaK",t);}
        if !end || f64_gt(high,upper) {upper=high;drv_put(out,"atMaxDeltaK",t);}
        end=end+1;
    }
    // Geometry is nanometre based. Remove binary roundoff below a picometre.
    if f64_gt(cad_f64_max(cad_f64_abs(lower),cad_f64_abs(upper)),drv_i(9000000000)) {return drv_invalid(out,"terms","Dimensional chain exceeds range");}
    lower=drv_ratio(drv_i(f64_to_i64_round(drv_scale(lower,1000000000))),1000000000);
    upper=drv_ratio(drv_i(f64_to_i64_round(drv_scale(upper,1000000000))),1000000000);
    drv_put(out,"nominalMm",nominal);drv_put(out,"worstMinMm",lower);drv_put(out,"worstMaxMm",upper);
    if has_min {drv_put(out,"minMm",lo);drv_put(out,"lowerMarginMm",f64_sub(lower,lo));drv_minimum(out,"minMm",lower,lo);}
    if has_max {drv_put(out,"maxMm",hi);drv_put(out,"upperMarginMm",f64_sub(hi,upper));drv_limit(out,"maxMm",upper,hi);}
    if !has_min && !has_max {drv_unknown(out,"limits","Supply minMm or maxMm");}
    return out;
}
