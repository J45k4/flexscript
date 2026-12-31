// Open-record rainflow with residual half cycles, tensile Goodman
// correction and one supplied Basquin S-N line. Units are MPa and cycles.
import "drive-common.flex";

fn drv_count_cycle(stats,a,b,halves) {
    let amplitude=drv_ratio(cad_f64_abs(f64_sub(a,b)),2);
    if !f64_gt(amplitude,0) {return 1;}
    let mean=cad_f64_max(0,drv_ratio(f64_add(a,b),2));
    if f64_ge(f64_add(mean,amplitude),load64(stats)) {return 0;}
    let corrected=f64_div(amplitude,f64_sub(cad_f64_one(),f64_div(mean,load64(stats))));
    let count=cad_f64_frac(halves,2);
    let rel=f64_div(corrected,load64(stats+8));
    let damage=f64_div(f64_mul(count,drv_pow(rel,load64(stats+16))),load64(stats+24));
    drv_acc(stats+32,damage);drv_acc(stats+40,count);
    store64(stats+48,cad_f64_max(load64(stats+48),corrected));
    return 1;
}
fn cad_fatigue(spec) {
    let out=drv_report("fatigue","Open rainflow, Goodman correction, Basquin and linear Miner damage");
    let samples=drv_items(out,spec,"stressMPa",2,65536);
    let blocks=drv_pos(out,spec,"blocks");
    let stats=drv_zeros(56);
    store64(stats,drv_pos(out,spec,"ultimateMPa"));
    store64(stats+8,drv_pos(out,spec,"referenceMPa"));
    store64(stats+16,drv_pos(out,spec,"slope"));
    store64(stats+24,drv_pos(out,spec,"referenceCycles"));
    let max=drv_eff(out,spec,"maxDamage");
    if !drv_ready(out) {return out;}
    if f64_ge(load64(stats+8),load64(stats)) || f64_gt(load64(stats+16),drv_i(100)) {
        return drv_invalid(out,"curve","Reference stress must be below ultimate and slope at most 100");
    }
    let n=cg_j_count(samples);let stack=drv_zeros(n*8);let k=0;
    let p=drv_first(samples);let prev=0;let dir=0;let first=1;
    while p {
        let v=drv_check_num(out,p,"stressMPa");
        if !drv_ready(out) {return out;}
        if f64_ge(cad_f64_abs(v),load64(stats)) {return drv_fail(out,"ultimateMPa","Stress outside material model");}
        let sign=0;
        if f64_gt(v,prev) {sign=1;}else if f64_lt(v,prev) {sign= -1;}
        if first || sign {
            if dir==sign && !first {k=k-1;}
            store64(stack+k*8,v);k=k+1;
            if !first {dir=sign;}
            prev=v;first=0;
        }
        p=drv_next(p);
    }
    let used=0;let i=0;
    while i<k {
        store64(stack+used*8,load64(stack+i*8));used=used+1;i=i+1;
        let repeat=1;
        while used>=3 && repeat {
            let at=stack+used*8;let a=load64(at-24);let b=load64(at-16);let c=load64(at-8);
            if f64_lt(cad_f64_abs(f64_sub(c,b)),cad_f64_abs(f64_sub(b,a))) {repeat=0;}
            else if used==3 {
                if !drv_count_cycle(stats,a,b,1) {return drv_fail(out,"stressMPa","Outside mean stress model");}
                store64(stack,b);store64(stack+8,c);used=2;
            }else {
                if !drv_count_cycle(stats,a,b,2) {return drv_fail(out,"stressMPa","Outside mean stress model");}
                store64(at-24,c);used=used-2;
            }
        }
    }
    i=1;
    while i<used {
        if !drv_count_cycle(stats,load64(stack+i*8-8),load64(stack+i*8),1) {
            return drv_fail(out,"stressMPa","Outside mean stress model");
        }
        i=i+1;
    }
    let damage=load64(stats+32);
    cg_j_int(out,"turningPoints",k);drv_put(out,"cyclesPerBlock",load64(stats+40));
    drv_put(out,"maxCorrectedMPa",load64(stats+48));drv_put(out,"damagePerBlock",damage);
    drv_put(out,"totalDamage",f64_mul(damage,blocks));
    if f64_gt(damage,0) {drv_put(out,"blocksToLimit",f64_div(max,damage));}
    else {return drv_unknown(out,"stressMPa","No resolvable alternating load");}
    drv_limit(out,"maxDamage",f64_mul(damage,blocks),max);
    return out;
}
