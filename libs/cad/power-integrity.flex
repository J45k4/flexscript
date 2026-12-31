// Signed DC currents on a radial supply/return chain. The source holds
// nominal voltage for draw and can absorb up to sinkA during regeneration.
// Excess current charges the link capacitor. No switching transients.
import "drive-common.flex";

fn drv_bus_r(out,path) {
    if j_get(path,"loopMilliOhm") {
        if j_get(path,"copperLengthMm") || j_get(path,"contactMilliOhm") {
            drv_invalid(out,"loopMilliOhm","Supply measured loop or copper dimensions, not both");return 0;
        }
        return drv_ratio(drv_nn(out,path,"loopMilliOhm"),1000);
    }
    let length=drv_pos(out,path,"copperLengthMm");
    let width=drv_pos(out,path,"widthMm");let foil=drv_pos(out,path,"thicknessUm");
    let rho=drv_pos(out,path,"resistivityNanoOhmM");
    let contact=drv_nn(out,path,"contactMilliOhm");
    if !drv_ready(out) {return 0;}
    // Total copper length includes supply and return. Resistivity at design temperature.
    return f64_add(drv_ratio(f64_div(f64_mul(rho,length),f64_mul(width,foil)),1000),drv_ratio(contact,1000));
}
fn drv_link_voltage(v,nominal,amps,sink,cap,dt) {
    let net=amps;
    if f64_lt(amps,0) {net=cad_f64_min(0,f64_add(amps,sink));}
    return cad_f64_max(nominal,f64_sub(v,f64_div(f64_mul(net,dt),cap)));
}
fn cad_power_integrity(spec) {
    if j_get(spec,"driveTap") {
        let out=drv_report("power_integrity","DC path fed by drive cycle");
        if j_get(spec,"steps") {return drv_invalid(out,"steps","Supply steps or driveTap");}
        return drv_unknown(out,"driveTap","Use a motor review for a linked drive");
    }
    return drv_power_run(spec,0,0);
}
// A linked trace supplies one raw (seconds, amperes) pair per interval.
// No conversion via the decimated display samples or rounded JSON values.
fn drv_power_run(spec,raw,count) {
    let out=drv_report("power_integrity","Radial DC loop, finite regenerative sink and capacitive bus");
    let nominal=drv_pos(out,spec,"busV");let floor=drv_pos(out,spec,"minLoadV");
    let ceiling=drv_pos(out,spec,"maxBusV");let sink=drv_nn(out,spec,"sinkA");
    let cap=drv_ratio(drv_pos(out,spec,"capacitanceUf"),1000000);
    let ambient=drv_num(out,spec,"ambientC");
    let paths=drv_items(out,spec,"paths",1,128);let steps=0;
    if !raw {steps=drv_items(out,spec,"steps",1,16384);count=cg_j_count(steps);}
    if !drv_ready(out) {return out;}
    if f64_gt(floor,nominal) || f64_gt(nominal,ceiling) {
        return drv_invalid(out,"busV","Nominal voltage must be within supply limits");
    }
    let n=cg_j_count(paths);
    if count<1 || n*count>262144 {return drv_invalid(out,"steps","Expected 1 to 262144 path samples");}
    let tap= -1;let background=0;
    if raw {
        tap=drv_int(out,spec,"driveTap",0,n-1);
        background=drv_items(out,spec,"backgroundA",n,n);
        if !drv_ready(out) {return out;}
        cg_j_int(out,"driveTap",tap);
    }
    cg_j_int(out,"intervals",count);
    // Loop resistance, peak limit, thermal resistance, temperature limit,
    // downstream current, peak current, time integral of i squared, peak drop.
    let rows=drv_zeros(n*64);let p=drv_first(paths);let i=0;
    while p {
        let r=rows+i*64;
        store64(r,drv_bus_r(out,p));store64(r+8,drv_pos(out,p,"maxA"));
        store64(r+16,drv_pos(out,p,"thermalKPerW"));store64(r+24,drv_num(out,p,"maxC"));
        if !drv_ready(out) {return out;}
        p=drv_next(p);i=i+1;
    }
    let v=nominal;let peak=v;let high=v;let low=v;let energy=0;let total=0;let reverse=0;
    let step=drv_first(steps);let index=0;
    let base=drv_zeros(n*8);
    while index<count {
        let dt=0;let taps=0;let key="tapsA";let extra=0;
        if raw {
            dt=load64(raw+16*index);extra=load64(raw+16*index+8);
            if !index {taps=background;key="backgroundA";}
        }else {
            dt=drv_pos(out,step,"durationS");taps=drv_items(out,step,key,n,n);
            if !drv_ready(out) {return out;}
            step=drv_next(step);
        }
        p=drv_first(taps);i=0;
        while p {
            store64(base+i*8,drv_check_num(out,p,key));
            p=drv_next(p);i=i+1;
        }
        if !drv_ready(out) {return out;}
        let current=0;i=n;
        while i>0 {
            i=i-1;let r=rows+64*i;
            current=f64_add(current,load64(base+8*i));
            if i==tap {current=f64_add(current,extra);}
            store64(r+32,current);
        }
        reverse=cad_f64_max(reverse,cad_f64_neg(current));
        let next=drv_link_voltage(v,nominal,current,sink,cap,dt);
        peak=cad_f64_max(peak,next);
        let drop=0;i=0;
        while i<n {
            let r=rows+64*i;let amps=load64(r+32);let dv=f64_mul(amps,load64(r));
            drop=f64_add(drop,dv);
            high=cad_f64_max(high,f64_sub(cad_f64_max(v,next),drop));
            low=cad_f64_min(low,f64_sub(cad_f64_min(v,next),drop));
            let i2t=f64_mul(drv_sq(amps),dt);
            energy=f64_add(energy,f64_mul(i2t,load64(r)));
            store64(r+40,cad_f64_max(load64(r+40),cad_f64_abs(amps)));
            drv_acc(r+48,i2t);store64(r+56,cad_f64_max(load64(r+56),cad_f64_abs(dv)));
            i=i+1;
        }
        total=f64_add(total,dt);v=next;index=index+1;
    }
    let list=j_array();j_add(out,"paths",list);i=0;
    while i<n {
        let r=rows+64*i;let row=j_object();j_add(list,0,row);cg_j_int(row,"index",i);
        let i2=f64_div(load64(r+48),total);let heat=f64_mul(i2,load64(r));
        let temp=f64_add(ambient,f64_mul(heat,load64(r+16)));
        drv_put(row,"rmsA",f64_sqrt(i2));drv_put(row,"peakA",load64(r+40));
        drv_put(row,"loopMilliOhm",drv_scale(load64(r),1000));drv_put(row,"maxAbsDropV",load64(r+56));
        drv_put(row,"meanLossW",heat);drv_put(row,"steadyMeanC",temp);
        let name=m_cat("paths.",m_int(i));
        drv_limit(out,m_cat(name,".maxA"),load64(r+40),load64(r+8));
        drv_limit(out,m_cat(name,".maxC"),temp,load64(r+24));i=i+1;
    }
    drv_put(out,"peakBusV",peak);drv_put(out,"peakTapV",high);drv_put(out,"minimumTapV",low);
    drv_put(out,"peakReverseA",reverse);drv_put(out,"lossJ",energy);drv_put(out,"durationS",total);
    drv_limit(out,"maxBusV",cad_f64_max(high,peak),ceiling);drv_minimum(out,"minLoadV",low,floor);
    return out;
}
