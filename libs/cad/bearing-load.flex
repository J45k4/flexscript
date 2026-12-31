// Basic L10 per supplied load case. The bearing manufacturer defines X,Y
// and the preload model. Never infer them from the drawing or shaft diameter.
import "drive-common.flex";

fn cad_bearing_load(spec) {
    let out=drv_report("bearing_load","Basic L10 life at constant equivalent load and speed");
    let bearing=drv_name(out,spec,"rollingElement");
    let radial=drv_nn(out,spec,"radialN");let axial=drv_nn(out,spec,"axialN");
    let x=drv_nn(out,spec,"radialFactor");let y=drv_nn(out,spec,"axialFactor");
    let speed=drv_nn(out,spec,"rpm");let rating=drv_pos(out,spec,"dynamicRatingN");
    let preload=drv_nn(out,spec,"preloadN");
    let factor=0;
    if f64_gt(preload,0) {factor=drv_nn(out,spec,"preloadFactor");}
    let moment=drv_opt_nn(out,spec,"momentNm",0);let extra=0;
    if f64_gt(moment,0) {extra=f64_mul(moment,drv_pos(out,spec,"momentFactorPerM"));}
    if !drv_ready(out) {return out;}
    let exp=drv_i(3);
    if m_eq(bearing,"roller") {exp=cad_f64_frac(10,3);}
    else if !m_eq(bearing,"ball") {return drv_invalid(out,"rollingElement","Use ball or roller");}
    let load=f64_add(f64_add(f64_mul(x,radial),f64_mul(y,axial)),f64_add(extra,f64_mul(preload,factor)));
    drv_put(out,"equivalentN",load);
    let req=drv_pos(out,spec,"minLifeHours");
    let minp=drv_nn(out,spec,"minPreloadN");let maxp=drv_nn(out,spec,"maxPreloadN");
    if j_get(spec,"minPreloadN") && j_get(spec,"maxPreloadN") && f64_gt(minp,maxp) {
        return drv_invalid(out,"maxPreloadN","Reversed preload range");
    }
    if j_get(spec,"minPreloadN") {drv_minimum(out,"minPreloadN",preload,minp);}
    if j_get(spec,"maxPreloadN") {drv_limit(out,"maxPreloadN",preload,maxp);}
    if j_get(spec,"maxMomentNm") {drv_limit(out,"maxMomentNm",moment,drv_pos(out,spec,"maxMomentNm"));}
    else if f64_gt(moment,0) {drv_missing(out,"maxMomentNm");}
    if !f64_gt(load,0) || !f64_gt(speed,0) {
        return drv_unknown(out,"lifeHours","Zero speed or load needs a separate static assessment");
    }
    let million=drv_pow(f64_div(rating,load),exp);
    let life=f64_div(drv_scale(million,1000000),drv_scale(speed,60));
    drv_put(out,"lifeMillionRev",million);drv_put(out,"lifeHours",life);
    drv_minimum(out,"minLifeHours",life,req);
    return out;
}
