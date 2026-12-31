import "../motor.flex";
fn study_drive() {
    return j_parse("{\"steps\":[{\"durationS\":0.25,\"outputNm\":4,\"outputRpm\":60},{\"durationS\":0.25,\"outputNm\":-4,\"outputRpm\":60}],\"ratio\":8,\"gearEfficiency\":0.9,\"torqueNmPerArms\":0.15,\"phaseResistanceOhm\":0.08,\"phaseInductanceH\":0.0001,\"polePairs\":14,\"maxPhaseArms\":20,\"resistanceRefC\":20,\"alphaPerK\":0.00393,\"derateC\":85,\"inverterEfficiency\":0.95,\"idleW\":2,\"coreLossWAtKrpm\":0.5,\"busV\":48,\"sinkA\":3,\"capacitanceUf\":4700,\"maxBusV\":54,\"maxStepS\":0.05,\"thermal\":{\"ambientC\":22,\"nodes\":[{\"id\":\"winding\",\"capacityJPerK\":35,\"ambientWPerK\":0,\"maxC\":115},{\"id\":\"board\",\"capacityJPerK\":20,\"ambientWPerK\":0.1,\"maxC\":85},{\"id\":\"case\",\"capacityJPerK\":225,\"ambientWPerK\":1.6,\"maxC\":75}],\"links\":[{\"a\":\"winding\",\"b\":\"case\",\"wPerK\":1.8},{\"a\":\"board\",\"b\":\"case\",\"wPerK\":2}]}}");
}
fn test_cycle_balance() {
    let study=study_drive();let r=cad_drive_cycle(study);
    m_assert(drv_ready(r) && j_value(j_get(r,"tracked")),"tracks both directions");
    let sum=f64_add(drv_get(r,"outputJ"),f64_add(drv_get(r,"copperJ"),drv_get(r,"boardJ")));
    sum=f64_add(sum,f64_add(drv_get(r,"gearJ"),drv_get(r,"coreJ")));
    m_assert(f64_lt(cad_f64_abs(f64_sub(sum,drv_get(r,"busJ"))),cad_f64_pow10(-8)),"energy balance");
    m_assert(f64_gt(drv_get(r,"peakReverseA"),0),"negative power to supply");
    cg_j_int(study,"maxPhaseArms",1);r=cad_drive_cycle(study);
    m_assert(m_eq(j_string(r,"status"),"failed") && !j_value(j_get(r,"tracked")),"torque shortfall");
    cg_j_int(study,"phaseResistanceOhm",0);r=cad_drive_cycle(study);
    m_assert(!j_value(j_get(r,"ok")),"invalid resistance");
    return 0;
}
fn test_cycle_limits() {
    let d=study_drive();cg_j_int(d,"sinkA",0);cg_j_int(d,"capacitanceUf",470);
    let r=cad_drive_cycle(d);m_assert(!j_value(j_get(r,"completed")) && f64_gt(drv_get(r,"peakBusV"),drv_i(54)),"overvoltage stop");
    d=study_drive();cg_j_int(drv_first(j_get(d,"steps")),"outputRpm",20000);
    r=cad_drive_cycle(d);m_assert(!j_value(j_get(r,"tracked")) && !drv_ready(r),"speed ceiling");
    d=study_drive();cg_j_int(drv_at(j_get(j_get(d,"thermal"),"nodes"),1),"maxC",22);
    r=cad_drive_cycle(d);m_assert(!j_value(j_get(r,"completed")),"thermal trip");
    d=study_drive();cg_j_int(d,"repeat",10000);cg_j_set(d,"maxStepS",cg_json_number(10000));
    m_assert(!j_value(j_get(cad_drive_cycle(d),"ok")),"work cap");
    return 0;
}
fn test_motion() {
    let s=j_parse("{\"ratio\":8,\"motion\":{\"intervalS\":0.5,\"anglesDeg\":[90,90,90],\"gravityNm\":16,\"inertiaKgM2\":0,\"viscousNmsRad\":0}}");
    let r=cad_drive_cycle(s);
    m_assert(m_eq(j_string(r,"status"),"unverified"),"no drive data");
    m_assert(f64_eq(drv_get(r,"idealShaftRmsNm"),drv_i(2)),"gravity hold");
    cg_j_int(s,"continuousNm",14);
    m_assert(m_eq(j_string(cad_drive_cycle(s),"status"),"failed"),"duty above target, unknown drive");
    return 0;
}
fn test_continuous_limit() {
    // At standstill R=1/3 ohm, a 1 W/K winding to ambient and a 4 K
    // allowance give 2 Arms. With alpha=0.25/K the limit falls to sqrt(2).
    let study=study_drive();
    cg_j_int(study,"continuousRpm",0);cg_j_int(study,"derateC",23);
    cg_j_int(study,"resistanceRefC",22);cg_j_int(study,"alphaPerK",0);
    drv_put(study,"phaseResistanceOhm",cad_f64_frac(1,3));
    cg_j_int(study,"maxPhaseArms",200);
    let net=j_get(study,"thermal");cg_j_set(net,"links",j_array());
    let winding=drv_first(j_get(net,"nodes"));
    cg_j_int(winding,"ambientWPerK",1);cg_j_int(winding,"maxC",26);
    // The derating ramp is linear between 23 and 26 C.
    let r=cad_drive_cycle(study);let i=drv_get(r,"continuousPhaseArms");
    m_assert(f64_lt(i,drv_i(2)) && f64_gt(i,cad_f64_frac(199,100)),"temperature-limited current");
    m_assert(m_eq(j_string(r,"continuousLimit"),"thermal derating"),"derating constraint");
    drv_put(study,"alphaPerK",cad_f64_frac(1,4));r=cad_drive_cycle(study);
    i=drv_get(r,"continuousPhaseArms");
    m_assert(f64_lt(i,f64_sqrt(drv_i(2))) && f64_gt(i,cad_f64_frac(140,100)),"positive resistance feedback");
    let eq=drv_first(j_get(r,"equilibrium"));
    let rise=f64_sub(drv_get(eq,"temperatureC"),drv_i(22));
    let heat=f64_mul(drv_sq(i),f64_add(cad_f64_one(),drv_ratio(rise,4)));
    m_assert(f64_lt(cad_f64_abs(f64_sub(rise,heat)),cad_f64_pow10(-8)),"steady energy balance");
    cg_j_int(study,"continuousRpm",50000);r=cad_drive_cycle(study);
    m_assert(!j_get(r,"continuousAvailableNm") && !drv_ready(r),"unreachable no-load speed");
    return 0;
}
fn test_power_trace_keeps_short_pulses() {
    // At stride two the first (high-current) millisecond is absent from
    // the plot. It must still be included in the power path and its peak.
    let p=j_object();let d=study_drive();j_add(p,"drive_cycle",d);
    cg_j_set(d,"steps",j_parse("[{\"durationS\":0.001,\"outputNm\":4,\"outputRpm\":60},{\"durationS\":1,\"outputNm\":0,\"outputRpm\":0}]"));
    drv_put(d,"maxStepS",cad_f64_frac(1,1000));
    let path=j_parse("{\"paths\":[{\"loopMilliOhm\":20,\"maxA\":0.1,\"maxC\":55,\"thermalKPerW\":10}],\"minLoadV\":42,\"driveTap\":0,\"backgroundA\":[0],\"ambientC\":22}");
    j_add(p,"power_integrity",path);
    let r=cad_motor_review(p);let cycle=j_get(r,"drive_cycle");let bus=j_get(r,"power_integrity");
    m_assert(j_integer(cycle,"sampleStride")==2 && j_integer(bus,"intervals")==1001,"all bus intervals");
    let row=drv_first(j_get(bus,"paths"));
    m_assert(f64_lt(drv_get(drv_first(j_get(cycle,"samples")),"busA"),cad_f64_frac(1,10)),"plot misses the pulse");
    m_assert(f64_eq(drv_get(row,"peakA"),drv_get(cycle,"peakDrawA")) && m_eq(j_string(bus,"status"),"failed"),"pulse trips the path limit");
    m_assert(f64_eq(drv_get(row,"rmsA"),drv_get(cycle,"busRmsA")),"full RMS current");
    j_add(path,"steps",j_array());
    m_assert(!j_value(j_get(cad_power_integrity(path),"ok")),"conflicting drive and explicit steps");
    return 0;
}
fn main() {
    test_power_trace_keeps_short_pulses();
    test_cycle_balance();test_cycle_limits();test_motion();test_continuous_limit();
    m_assert(!j_value(j_get(cad_drive_analyze("unsupported",j_object()),"ok")),"unknown kind");
    m_assert(!drv_ready(cad_motor_review(j_object())),"empty motor never passes");
    m_print(1,"PASS drive-cycle\n");return 0;
}
