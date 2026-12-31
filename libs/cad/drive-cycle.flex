// Quasi-steady sinusoidal PMSM with zero d-axis current. Torques and
// velocities are signed, motor currents are phase RMS, bus current is DC.
// A prescribed motion is evaluated for feasibility, never changed to hide
// a torque deficit.
import "thermal-network.flex";
import "power-integrity.flex";

global DR_GEAR=0;
global DR_EFF=8;
global DR_KT=16;
global DR_R=24;
global DR_L=32;
global DR_PP=40;
global DR_I=48;
global DR_REF=56;
global DR_ALPHA=64;
global DR_DERATE=72;
global DR_ETA=80;
global DR_IDLE=88;
global DR_CORE=96;
global DR_BUS=104;
global DR_SINK=112;
global DR_CAP=120;
global DR_MAX_V=128;
global DR_DC=136;
global DR_W=144;
global DR_B=152;
global DR_C=160;
global DR_TH=168;
global DR_H=176;

// Uniformly spaced single-link angle history. Gravity is the moment
// amplitude about the joint. The angle origin hangs vertically down.
// One-sided endpoint velocity, centred internal derivatives.
fn cad_drive_motion(spec,out) {
    let count=drv_items(out,spec,"anglesDeg",3,16385);
    let time=drv_pos(out,spec,"intervalS");let inertia=drv_nn(out,spec,"inertiaKgM2");
    let gravity=drv_nn(out,spec,"gravityNm");let damping=drv_nn(out,spec,"viscousNmsRad");
    if !drv_ready(out) {return 0;}
    let n=cg_j_count(count);let forces=0;
    if j_get(spec,"externalNm") {forces=drv_first(drv_items(out,spec,"externalNm",n-1,n-1));}
    let pos=drv_zeros(n*8);let p=drv_first(count);let i=0;
    while p {
        let v=drv_check_num(out,p,"anglesDeg");
        if !drv_ready(out) {return 0;}
        if f64_gt(cad_f64_abs(v),drv_i(1000000)) {drv_invalid(out,"anglesDeg","Angle outside range");return 0;}
        store64(pos+i*8,drv_rad(v));p=drv_next(p);i=i+1;
    }
    let steps=j_array();i=0;
    while i<n-1 {
        let k=i;if !i {k=1;}
        let prev=load64(pos+(k-1)*8);let next=load64(pos+(k+1)*8);
        let omega=f64_div(f64_sub(load64(pos+(i+1)*8),load64(pos+i*8)),time);
        let acc=f64_div(f64_sub(f64_add(prev,next),drv_scale(load64(pos+k*8),2)),drv_sq(time));
        let load=f64_add(f64_mul(inertia,acc),f64_mul(damping,omega));
        load=f64_add(load,f64_mul(gravity,f64_sin(load64(pos+i*8))));
        if forces {load=f64_add(load,drv_check_num(out,forces,"externalNm"));forces=drv_next(forces);}
        let step=j_object();
        j_add(step,"durationS",drv_json(time));j_add(step,"outputNm",drv_json(load));
        j_add(step,"outputRpm",drv_json(f64_div(drv_scale(omega,30),cad_f64_pi())));
        j_add(steps,0,step);i=i+1;
    }
    return steps;
}
fn drv_schedule(out,spec) {
    if j_get(spec,"motion") {
        if j_get(spec,"steps") {drv_invalid(out,"steps","Supply motion or steps");return 0;}
        let m=drv_obj(out,spec,"motion");if !m {return 0;}
        return cad_drive_motion(m,out);
    }
    return drv_items(out,spec,"steps",1,16384);
}
fn drv_demand(out,steps,ratio,repeat) {
    let history=j_array();let stride=(cg_j_count(steps)+511)/512;let k=0;
    let p=drv_first(steps);let sum=0;let peak=0;let duration=0;let speed=0;
    while p {
        let dt=drv_pos(out,p,"durationS");let tq=drv_num(out,p,"outputNm");let rpm=drv_num(out,p,"outputRpm");
        if !drv_ready(out) {return 0;}
        if k%stride==0 || !drv_next(p) {
            let item=j_object();j_add(history,0,item);
            drv_put(item,"timeS",duration);drv_put(item,"outputNm",tq);drv_put(item,"outputRpm",rpm);
        }
        k=k+1;
        peak=cad_f64_max(peak,cad_f64_abs(tq));speed=cad_f64_max(speed,cad_f64_abs(rpm));
        sum=f64_add(sum,f64_mul(dt,drv_sq(tq)));duration=f64_add(duration,dt);
        p=drv_next(p);
    }
    let rms=f64_sqrt(f64_div(sum,duration));
    j_add(out,"demand",history);drv_put(out,"blockDurationS",duration);
    drv_put(out,"outputRmsNm",rms);drv_put(out,"outputPeakNm",peak);
    drv_put(out,"idealShaftRmsNm",f64_div(rms,ratio));drv_put(out,"motorPeakRpm",f64_mul(speed,ratio));
    drv_put(out,"requestedS",drv_scale(duration,repeat));cg_j_int(out,"intervals",cg_j_count(steps)*repeat);
    return 1;
}

// RMS voltage bound: (R i + Kt w / 3)^2 + (polePairs w L i)^2 <= U^2.
// Never use phase current as DC current. motoring and back-driving have
// different torque conversions. A positive/negative output torque is
// independent of the direction of rotation.
fn drv_cycle_init(out,spec,ratio) {
    let d=drv_zeros(184);store64(d+DR_GEAR,ratio);
    store64(d+DR_EFF,drv_eff(out,spec,"gearEfficiency"));
    store64(d+DR_KT,drv_pos(out,spec,"torqueNmPerArms"));
    store64(d+DR_R,drv_pos(out,spec,"phaseResistanceOhm"));
    store64(d+DR_L,drv_nn(out,spec,"phaseInductanceH"));
    store64(d+DR_PP,drv_int(out,spec,"polePairs",1,1000));
    store64(d+DR_I,drv_pos(out,spec,"maxPhaseArms"));
    store64(d+DR_REF,drv_num(out,spec,"resistanceRefC"));
    store64(d+DR_ALPHA,drv_nn(out,spec,"alphaPerK"));
    store64(d+DR_DERATE,drv_num(out,spec,"derateC"));
    store64(d+DR_ETA,drv_eff(out,spec,"inverterEfficiency"));
    store64(d+DR_IDLE,drv_nn(out,spec,"idleW"));
    store64(d+DR_CORE,drv_nn(out,spec,"coreLossWAtKrpm"));
    store64(d+DR_BUS,drv_pos(out,spec,"busV"));
    store64(d+DR_SINK,drv_nn(out,spec,"sinkA"));
    store64(d+DR_CAP,drv_ratio(drv_pos(out,spec,"capacitanceUf"),1000000));
    store64(d+DR_MAX_V,drv_pos(out,spec,"maxBusV"));
    store64(d+DR_DC,load64(d+DR_BUS));store64(d+DR_H,drv_pos(out,spec,"maxStepS"));
    let net=drv_obj(out,spec,"thermal");
    if !drv_ready(out) {return 0;}
    let s=drv_thermal_init(out,net);if !s {return 0;}
    if load64(s)>8 {drv_invalid(out,"thermal","Use up to eight nodes for a cycle");return 0;}
    store64(d+DR_TH,s);let w=drv_thermal_id(net,"winding");let b=drv_thermal_id(net,"board");let c=drv_thermal_id(net,"case");
    if w<0 || b<0 || c<0 {drv_invalid(out,"thermal","Expected winding, board and case nodes");return 0;}
    store64(d+DR_W,w*8);store64(d+DR_B,b*8);store64(d+DR_C,c*8);
    if f64_ge(load64(d+DR_DERATE),load64(load64(s+96)+w*8)) || f64_gt(load64(d+DR_BUS),load64(d+DR_MAX_V)) {
        drv_invalid(out,"limits","Check derating temperature and voltage limits");return 0;
    }
    let start=0;
    while start<load64(s) {
        if f64_ge(load64(load64(s+80)+8*start),load64(load64(s+96)+8*start)) {
            drv_fail(out,"initialC","An initial node temperature is already at its limit");
            drv_put(out,"firstTripS",0);j_add(out,"tracked",j_new(5,0));j_add(out,"completed",j_new(5,0));return 0;
        }
        start=start+1;
    }
    let ambient=load64(s+8);
    if !f64_gt(f64_add(cad_f64_one(),f64_mul(load64(d+DR_ALPHA),f64_sub(ambient,load64(d+DR_REF)))),0) {
        drv_invalid(out,"resistanceRefC","Nonpositive resistance at ambient");return 0;
    }
    return d;
}
fn drv_cycle_torque(d,amps,omega) {
    let raw=f64_mul(f64_mul(amps,load64(d+DR_KT)),load64(d+DR_GEAR));
    if f64_lt(f64_mul(amps,omega),0) {return f64_div(raw,load64(d+DR_EFF));}
    return f64_mul(raw,load64(d+DR_EFF));
}
fn drv_cycle_step(d,dt,tq,rpm,q) {
    let s=load64(d+DR_TH);let w=load64(d+DR_W);
    let temp=load64(load64(s+80)+w);let cutoff=load64(load64(s+96)+w);
    let resist=f64_mul(load64(d+DR_R),f64_add(cad_f64_one(),f64_mul(load64(d+DR_ALPHA),f64_sub(temp,load64(d+DR_REF)))));
    if !f64_gt(resist,0) {return 0;}
    let derate=cad_f64_clamp(f64_div(f64_sub(cutoff,temp),f64_sub(cutoff,load64(d+DR_DERATE))),0,cad_f64_one());
    let limit=f64_mul(derate,load64(d+DR_I));
    let shaft=f64_mul(rpm,load64(d+DR_GEAR));let omega=drv_rads(shaft);
    let dir=1;if f64_lt(tq,0) {dir= -1;}
    let request=f64_div(tq,drv_cycle_torque(d,drv_i(dir),omega));
    let e=drv_ratio(f64_mul(load64(d+DR_KT),omega),3);
    let react=f64_mul(drv_scale(omega,load64(d+DR_PP)),load64(d+DR_L));
    let u2=drv_ratio(drv_sq(load64(d+DR_DC)),6);
    let qa=f64_add(drv_sq(resist),drv_sq(react));
    let qb=drv_scale(f64_mul(resist,e),dir);
    let disc=f64_add(drv_sq(qb),f64_mul(qa,f64_sub(u2,drv_sq(e))));
    let available=0;let speedLimit=f64_gt(drv_sq(e),u2);
    if !speedLimit && !f64_lt(disc,0) {
        available=cad_f64_min(limit,f64_div(f64_sub(f64_sqrt(disc),qb),qa));
    }
    let current=drv_scale(cad_f64_min(request,available),dir);
    let supplied=drv_cycle_torque(d,current,omega);
    let margin=f64_sub(cad_f64_abs(drv_cycle_torque(d,drv_scale(available,dir),omega)),cad_f64_abs(tq));
    let copper=drv_scale(f64_mul(drv_sq(current),resist),3);
    let iron=f64_mul(load64(d+DR_CORE),drv_sq(drv_ratio(shaft,1000)));
    let shaftW=f64_mul(f64_mul(current,load64(d+DR_KT)),omega);
    let outputW=f64_mul(supplied,drv_rads(rpm));let gear=cad_f64_max(0,f64_sub(shaftW,outputW));
    let ac=f64_add(shaftW,f64_add(copper,iron));let bus=load64(d+DR_DC);
    let dc=f64_div(ac,load64(d+DR_ETA));if f64_lt(ac,0) {dc=f64_mul(ac,load64(d+DR_ETA));}
    dc=f64_add(dc,load64(d+DR_IDLE));let board=f64_sub(dc,ac);
    let amps=f64_div(dc,bus);
    let v=drv_link_voltage(bus,load64(d+DR_BUS),amps,load64(d+DR_SINK),load64(d+DR_CAP),dt);
    if !f64_is_finite(v) {return 0;}
    store64(d+DR_DC,v);
    let heat=load64(s+104);store64(heat+w,copper);store64(heat+load64(d+DR_B),board);
    store64(heat+load64(d+DR_C),f64_add(gear,iron));
    if !drv_thermal_step(s,dt) {return 0;}
    store64(q,current);store64(q+8,amps);store64(q+16,dc);store64(q+24,outputW);
    store64(q+32,copper);store64(q+40,board);store64(q+48,gear);store64(q+56,iron);
    store64(q+64,supplied);store64(q+72,margin);store64(q+80,speedLimit);
    store64(q+88,cad_f64_abs(drv_cycle_torque(d,drv_scale(available,dir),omega)));
    return 1;
}

fn drv_cycle_point(d,q,tq,rpm,dt) {
    let point=j_object();let s=load64(d+DR_TH);drv_put(point,"durationS",dt);
    drv_put(point,"timeS",load64(s+112));drv_put(point,"outputRpm",rpm);
    drv_put(point,"requestedNm",tq);drv_put(point,"deliveredNm",load64(q+64));
    drv_put(point,"availableNm",load64(q+88));drv_put(point,"phaseArms",load64(q));
    drv_put(point,"busA",load64(q+8));drv_put(point,"busV",load64(d+DR_DC));
    drv_put(point,"copperW",load64(q+32));drv_put(point,"boardW",load64(q+40));
    drv_put(point,"windingC",load64(load64(s+80)+load64(d+DR_W)));
    drv_put(point,"boardC",load64(load64(s+80)+load64(d+DR_B)));
    return point;
}
// Equilibrium at a specified motoring speed. With current fixed, the
// winding resistance adds rank-one linear thermal feedback. Apply it to
// the passive temperature solution once, rejecting unstable equilibria.
// Return 0 if all limits are met or the active constraint otherwise.
fn drv_steady_trial(d,s,shaft,current) {
    let n=load64(s);let w=load64(d+DR_W);let b=load64(d+DR_B);
    let omega=drv_rads(shaft);let heat=load64(s+104);let ambient=load64(s+8);
    let iron=f64_mul(load64(d+DR_CORE),drv_sq(drv_ratio(shaft,1000)));
    let mechanical=f64_mul(f64_mul(current,load64(d+DR_KT)),omega);
    let boardFactor=f64_sub(f64_div(cad_f64_one(),load64(d+DR_ETA)),cad_f64_one());
    let resistance=load64(d+DR_R);let alpha=load64(d+DR_ALPHA);
    let ref=f64_mul(drv_scale(drv_sq(current),3),resistance);let slope=f64_mul(ref,alpha);
    let copper=f64_add(ref,f64_mul(slope,f64_sub(ambient,load64(d+DR_REF))));
    store64(heat+w,copper);
    store64(heat+b,f64_add(load64(d+DR_IDLE),f64_mul(boardFactor,f64_add(mechanical,f64_add(iron,copper)))));
    store64(heat+load64(d+DR_C),f64_add(iron,f64_mul(mechanical,f64_sub(cad_f64_one(),load64(d+DR_EFF)))));
    if !drv_thermal_step(s,0) {return 1;}
    let inv=load64(s+32);let t=load64(s+80);
    let feedback=f64_mul(slope,f64_add(load64(inv+w*n+w),f64_mul(boardFactor,load64(inv+w*n+b))));
    if f64_ge(feedback,cad_f64_one()) {return 2;}
    let extra=f64_div(f64_mul(slope,f64_sub(load64(t+w),ambient)),f64_sub(cad_f64_one(),feedback));
    let i=0;
    while i<n {
        let gain=f64_add(load64(inv+8*n*i+w),f64_mul(boardFactor,load64(inv+8*n*i+b)));
        let temp=f64_add(load64(t+8*i),f64_mul(extra,gain));store64(t+8*i,temp);
        if !f64_is_finite(temp) {return 1;}
        if f64_ge(temp,load64(load64(s+96)+8*i)) {return 10+i;}
        i=i+1;
    }
    let tw=load64(t+w);let ceiling=load64(load64(s+96)+w);
    let fraction=cad_f64_min(cad_f64_one(),f64_div(f64_sub(ceiling,tw),f64_sub(ceiling,load64(d+DR_DERATE))));
    if f64_gt(current,f64_mul(fraction,load64(d+DR_I))) {return 3;}
    let r=f64_mul(resistance,f64_add(cad_f64_one(),f64_mul(alpha,f64_sub(tw,load64(d+DR_REF)))));
    let vq=f64_add(f64_mul(r,current),drv_ratio(f64_mul(load64(d+DR_KT),omega),3));
    let vd=f64_mul(f64_mul(drv_scale(omega,load64(d+DR_PP)),load64(d+DR_L)),current);
    if f64_gt(f64_add(drv_sq(vq),drv_sq(vd)),drv_ratio(drv_sq(load64(d+DR_BUS)),6)) {return 4;}
    return 0;
}
fn drv_steady_limit(out,spec,d) {
    let rpm=drv_nn(out,spec,"continuousRpm");let net=j_get(spec,"thermal");
    if !drv_ready(out) {return 0;}
    let s=drv_thermal_init(out,net);if !s {return 0;}
    if !drv_has_sink(s) {drv_unknown(out,"continuousRpm","Steady operation needs a sink for each node");return 0;}
    let shaft=f64_mul(rpm,load64(d+DR_GEAR));let lo=0;let hi=load64(d+DR_I);
    let idle=drv_steady_trial(d,s,shaft,0);
    if idle==1 {drv_unknown(out,"continuousRpm","No numerically stable steady solution");return 0;}
    if idle {drv_fail(out,"continuousRpm","Requested speed is infeasible even with zero torque");return 0;}
    let reason=0;let i=0;
    while i<44 {
        let mid=drv_ratio(f64_add(lo,hi),2);
        let hit=drv_steady_trial(d,s,shaft,mid);
        if hit==1 {drv_unknown(out,"continuousRpm","Failed to solve steady network");return 0;}
        if hit {hi=mid;reason=hit;}else {lo=mid;}
        i=i+1;
    }
    let key="phase current";
    if reason==2 {key="thermal instability";}
    if reason==3 {key="thermal derating";}
    if reason==4 {key="phase voltage";}
    if reason>=10 {key=j_string(drv_at(j_get(net,"nodes"),reason-10),"id");}
    if drv_steady_trial(d,s,shaft,lo) {drv_unknown(out,"continuousRpm","Inconsistent equilibrium");return 0;}
    let torque=drv_cycle_torque(d,lo,drv_rads(shaft));
    drv_put(out,"continuousRpm",rpm);drv_put(out,"continuousAvailableNm",torque);
    drv_put(out,"continuousPhaseArms",lo);cg_j_text(out,"continuousLimit",key);
    let temperatures=j_array();j_add(out,"equilibrium",temperatures);
    i=0;let p=drv_first(j_get(net,"nodes"));
    while p {
        let row=j_object();cg_j_text(row,"id",j_string(p,"id"));
        drv_put(row,"temperatureC",load64(load64(s+80)+8*i));j_add(temperatures,0,row);
        p=drv_next(p);i=i+1;
    }
    if j_get(spec,"continuousNm") {
        let target=drv_pos(out,spec,"continuousNm");
        if f64_lt(f64_add(torque,cad_f64_pow10(-9)),target) {drv_fail(out,"continuousAvailableNm","Steady torque below requested rating");}
    }
    return 1;
}

fn cad_drive_cycle(spec) {return drv_cycle_run(spec,0);}

// The optional destination receives interleaved dt and DC current in
// binary64. Keep every integration interval for the linked circuit even
// when the public plot has a coarser sample stride.
fn drv_cycle_run(spec,capture) {
    let out=drv_report("drive_cycle","Prescribed output duty, RMS sinusoidal PMSM, current and voltage limits, regenerative DC bus and transient heat");
    let ratio=drv_pos(out,spec,"ratio");
    if !j_get(spec,"steps") && !j_get(spec,"motion") && j_get(spec,"continuousRpm") {
        let steady=drv_cycle_init(out,spec,ratio);
        if steady {drv_steady_limit(out,spec,steady);}
        return out;
    }
    let steps=drv_schedule(out,spec);
    let repeat=drv_opt_int(out,spec,"repeat",1,10000,1);
    if !drv_ready(out) {return out;}
    if !drv_demand(out,steps,ratio,repeat) {return out;}
    let d=drv_cycle_init(out,spec,ratio);
    if d && j_get(spec,"continuousRpm") {drv_steady_limit(out,spec,d);}
    // These are design targets. Keep the demand comparison even when the
    // motor data have yet to be measured.
    if j_get(spec,"continuousNm") {drv_copy_setting(out,spec,"continuousNm");drv_limit(out,"continuousNm",drv_get(out,"outputRmsNm"),drv_pos(out,spec,"continuousNm"));}
    if j_get(spec,"peakNm") {drv_copy_setting(out,spec,"peakNm");drv_limit(out,"peakNm",drv_get(out,"outputPeakNm"),drv_pos(out,spec,"peakNm"));}
    if !d || !j_value(j_get(out,"ok")) {return out;}
    let s=load64(d+DR_TH);let count=0;let step=drv_first(steps);
    while step {
        let n=drv_intervals(drv_get(step,"durationS"),load64(d+DR_H));
        if !n || count+n*repeat>100000 {return drv_invalid(out,"steps","More than 100000 integration steps");}
        count=count+n*repeat;step=drv_next(step);
    }
    let raw=0;
    if capture {raw=m_take(count*16);store64(capture,raw);}
    let stride=(count+999)/1000;let trace=j_array();j_add(out,"samples",trace);
    let q=drv_zeros(96);let totals=drv_zeros(64);let worst=0;let peakI=0;let maxDraw=0;let maxReverse=0;
    let peakV=load64(d+DR_BUS);let missed=0;let stopped=0;let runs=0;let index=0;
    while runs<repeat && !stopped {
        step=drv_first(steps);
        while step && !stopped {
            let tq=drv_get(step,"outputNm");let rpm=drv_get(step,"outputRpm");
            let time=drv_get(step,"durationS");let n=drv_intervals(time,load64(d+DR_H));
            let dt=drv_ratio(time,n);
            while n>0 && !stopped {
                if !drv_cycle_step(d,dt,tq,rpm,q) {return drv_unknown(out,"thermal","Unusable phase resistance or thermal solve");}
                if f64_ge(load64(load64(s+80)+load64(d+DR_W)),load64(d+DR_DERATE)) && !j_get(out,"firstDeratingS") {
                    drv_put(out,"firstDeratingS",load64(s+112));
                }
                let margin=load64(q+72);
                if !index || f64_lt(margin,worst) {worst=margin;}
                if f64_lt(margin,cad_f64_neg(cad_f64_pow10(-9))) || load64(q+80) {
                    if !missed {
                        drv_put(out,"firstLimitedS",f64_sub(load64(s+112),dt));
                        if load64(q+80) {drv_fail(out,"backEmf","Speed exceeds the no-field-weakening model");}
                        else {drv_fail(out,"outputNm","Current, voltage or temperature limited available torque");}
                    }
                    missed=missed+1;
                }
                peakI=cad_f64_max(peakI,cad_f64_abs(load64(q)));
                peakV=cad_f64_max(peakV,load64(d+DR_DC));
                maxDraw=cad_f64_max(maxDraw,load64(q+8));maxReverse=cad_f64_max(maxReverse,cad_f64_neg(load64(q+8)));
                drv_acc(totals,f64_mul(dt,drv_sq(load64(q))));
                drv_acc(totals+8,f64_mul(dt,drv_sq(load64(q+8))));
                let k=16;while k<64 {drv_acc(totals+k,f64_mul(dt,load64(q+k)));k=k+8;}
                if f64_gt(peakV,load64(d+DR_MAX_V)) || load64(q+80) {stopped=1;}
                let i=0;
                while i<load64(s) {
                    if f64_ge(load64(load64(s+80)+8*i),load64(load64(s+96)+8*i)) {stopped=1;}
                    i=i+1;
                }
                if raw {store64(raw+index*16,dt);store64(raw+index*16+8,load64(q+8));}
                index=index+1;
                if index%stride==0 || index==count || stopped {j_add(trace,0,drv_cycle_point(d,q,tq,rpm,dt));}
                n=n-1;
            }
            step=drv_next(step);
        }
        runs=runs+1;
    }
    if stopped {drv_put(out,"firstTripS",load64(s+112));drv_fail(out,"trip","Voltage, speed or temperature boundary reached. Trace ends here");}
    let elapsed=load64(s+112);
    cg_j_int(out,"limitedSteps",missed);cg_j_int(out,"substeps",index);cg_j_int(out,"sampleStride",stride);
    j_add(out,"completed",j_new(5,!stopped && index==count));
    j_add(out,"tracked",j_new(5,!missed && !stopped));
    drv_put(out,"peakPhaseArms",peakI);drv_put(out,"peakBusV",peakV);
    drv_put(out,"peakDrawA",maxDraw);drv_put(out,"peakReverseA",maxReverse);
    drv_put(out,"minTorqueMarginNm",worst);
    drv_put(out,"phaseRmsA",f64_sqrt(f64_div(load64(totals),elapsed)));
    drv_put(out,"busRmsA",f64_sqrt(f64_div(load64(totals+8),elapsed)));
    drv_put(out,"busJ",load64(totals+16));drv_put(out,"outputJ",load64(totals+24));
    drv_put(out,"copperJ",load64(totals+32));drv_put(out,"boardJ",load64(totals+40));
    drv_put(out,"gearJ",load64(totals+48));drv_put(out,"coreJ",load64(totals+56));
    return drv_thermal_report(out,s,j_get(spec,"thermal"));
}
