import "../tolerance-stack.flex";
import "../bearing-load.flex";
import "../fatigue.flex";
import "../gear-analysis.flex";
import "../power-integrity.flex";

fn expect_drive(row,key,scaled) {
    let v=drv_get(row,key);
    if !f64_is_finite(v) || f64_to_i64_round(drv_scale(v,1000000))!=scaled {
        m_print(2,j_encode(row));m_assert(0,key);
    }
    return 0;
}
fn test_stack() {
    let s=j_parse("{\"terms\":[{\"nominalMm\":50,\"minusMm\":0.004,\"plusMm\":0,\"sign\":1,\"alphaPpmK\":10},{\"nominalMm\":49.99,\"minusMm\":0.01,\"plusMm\":0.001,\"sign\":-1,\"alphaPpmK\":10}],\"minMm\":0.005,\"maxMm\":0.021,\"maxDeltaK\":100}");
    let out=cad_tolerance_stack(s);m_assert(drv_ready(out),"selected fit");
    expect_drive(out,"worstMinMm",5000);expect_drive(out,"worstMaxMm",20020);
    cg_j_set(s,"minMm",cg_json_number(10000));m_assert(m_eq(j_string(cad_tolerance_stack(s),"status"),"failed"),"fit outside limits");
    return 0;
}
fn test_bearing() {
    let s=j_parse("{\"rollingElement\":\"ball\",\"radialN\":90,\"axialN\":10,\"radialFactor\":1,\"axialFactor\":0.5,\"preloadN\":5,\"preloadFactor\":1,\"minPreloadN\":3,\"maxPreloadN\":6,\"rpm\":100,\"dynamicRatingN\":200,\"minLifeHours\":1000}");
    let out=cad_bearing_load(s);m_assert(drv_ready(out),"load passes");
    expect_drive(out,"equivalentN",100000000);expect_drive(out,"lifeMillionRev",8000000);
    cg_j_int(s,"rpm",0);m_assert(m_eq(j_string(cad_bearing_load(s),"status"),"unverified"),"static");
    return 0;
}
fn test_fatigue() {
    let s=j_parse("{\"stressMPa\":[-100,100,-100,100,-100],\"ultimateMPa\":500,\"referenceMPa\":100,\"referenceCycles\":1000,\"slope\":3,\"blocks\":250,\"maxDamage\":1}");
    let out=cad_fatigue(s);m_assert(drv_ready(out),"two reversals per full cycle");
    expect_drive(out,"cyclesPerBlock",2000000);expect_drive(out,"totalDamage",500000);
    cg_j_int(s,"blocks",501);m_assert(m_eq(j_string(cad_fatigue(s),"status"),"failed"),"life exhausted");
    cg_j_set(s,"stressMPa",j_parse("[0,1,1,1,2,4,0]"));expect_drive(cad_fatigue(s),"cyclesPerBlock",1000000);
    return 0;
}
fn test_gears() {
    let s=j_parse("{\"mesh\":\"external\",\"pinionTeeth\":20,\"mateTeeth\":40,\"moduleMm\":1,\"faceWidthMm\":10,\"pressureAngleDeg\":20,\"pinionTorqueNm\":2,\"pinionRpm\":1000,\"efficiency\":0.95,\"parallelPaths\":2,\"loadSharingFactor\":1,\"pinionLewis\":0.25,\"mateLewis\":0.3,\"reducedModulusMPa\":115000,\"centerMinMm\":30,\"centerMaxMm\":30,\"pinionTipRadiusMm\":11,\"mateTipRadiusMm\":21,\"referenceBacklashMinMm\":0.04,\"referenceBacklashMaxMm\":0.1,\"minBacklashMm\":0.02,\"maxBacklashMm\":0.12,\"maxRootMPa\":60,\"maxContactMPa\":1200,\"wear\":{\"coefficient\":0.000001,\"slidingM\":10,\"hardnessMPa\":3000,\"maxMm3\":0.1}}");
    let out=cad_gear_analysis(s);m_assert(drv_ready(out),"external mesh");
    expect_drive(out,"rootMPa",40000000);expect_drive(out,"minBacklashMm",40000);
    cg_j_text(s,"mesh","internal");cg_j_int(s,"centerMinMm",10);cg_j_int(s,"centerMaxMm",10);cg_j_int(s,"mateTipRadiusMm",19);
    let internal=cad_gear_analysis(s);m_assert(drv_ready(internal),"ring pair");
    cg_j_int(s,"centerMaxMm",11);m_assert(m_eq(j_string(cad_gear_analysis(s),"status"),"failed"),"ring backlash");
    return 0;
}
fn test_bus() {
    let s=j_parse("{\"busV\":48,\"minLoadV\":42,\"maxBusV\":54,\"sinkA\":0,\"capacitanceUf\":1000,\"ambientC\":25,\"paths\":[{\"loopMilliOhm\":10,\"thermalKPerW\":10,\"maxA\":1,\"maxC\":40},{\"copperLengthMm\":100,\"widthMm\":2,\"thicknessUm\":50,\"resistivityNanoOhmM\":17,\"contactMilliOhm\":3,\"thermalKPerW\":10,\"maxA\":5,\"maxC\":50}],\"steps\":[{\"durationS\":0.01,\"tapsA\":[2,-2]}]}");
    let out=cad_power_integrity(s);m_assert(drv_ready(out),"energy passes between loads");
    expect_drive(drv_first(j_get(out,"paths")),"peakA",0);
    expect_drive(drv_at(j_get(out,"paths"),1),"loopMilliOhm",20000000);
    expect_drive(out,"lossJ",800);expect_drive(out,"peakTapV",48040000);
    cg_j_set(s,"steps",j_parse("[{\"durationS\":0.01,\"tapsA\":[1,-2]}]"));
    let fault=cad_power_integrity(s);expect_drive(fault,"peakBusV",58000000);
    m_assert(m_eq(j_string(fault,"status"),"failed"),"regen fault");
    return 0;
}
fn main() {
    test_stack();test_bearing();test_fatigue();test_gears();test_compound();test_bus();
    m_print(1,"PASS drive-mechanical\n");return 0;
}


// QDD-85 30/35 and 13/78 geometry from the independent profile generator.
fn test_compound() {
    let p=j_parse("{\"mesh\":\"compound_planetary\",\"parallelPaths\":3,\"pinionRpm\":400,\"outputPeakNm\":27}");
    let a=j_parse("{\"mesh\":\"external\",\"pinionTeeth\":30,\"mateTeeth\":35,\"moduleMm\":0.75,\"pressureAngleDeg\":20,\"faceWidthMm\":5,\"centerMinMm\":24.375,\"centerMaxMm\":24.375,\"pinionTipRadiusMm\":11.97,\"mateTipRadiusMm\":13.845,\"referenceBacklashMinMm\":0.0675,\"referenceBacklashMaxMm\":0.0675,\"pinionStartRoll\":0,\"mateStartRoll\":0.042201}");
    let b=cg_json_copy(a);cg_j_text(b,"mesh","internal");cg_j_int(b,"pinionTeeth",13);cg_j_int(b,"mateTeeth",78);
    cg_j_int(b,"faceWidthMm",6);drv_put(b,"pinionTipRadiusMm",cad_f64_frac(582,100));
    drv_put(b,"mateTipRadiusMm",cad_f64_frac(28755,1000));drv_put(b,"mateStartRoll",cad_f64_frac(465385,1000000));
    j_add(p,"sunStage",a);j_add(p,"ringStage",b);
    let result=cad_gear_analysis(p);
    m_assert(m_eq(j_string(result,"status"),"unverified"),"geometry alone cannot determine life");
    expect_drive(result,"idealSunToothN",100000000);expect_drive(result,"idealRingToothN",269230769);
    expect_drive(result,"ratio",8000000);expect_drive(result,"relativeSpinPerInput",-750000);
    expect_drive(j_get(result,"sunStage"),"minContactRatio",1611613);
    expect_drive(j_get(result,"ringStage"),"minContactRatio",1571080);
    expect_drive(j_get(result,"ringStage"),"activeLineMarginMm",111296);
    cg_j_int(p,"parallelPaths",7);m_assert(m_eq(j_string(cad_gear_analysis(p),"status"),"failed"),"impossible equal phases");
    cg_j_int(p,"ratio",7);m_assert(!j_value(j_get(cad_gear_analysis(p),"ok")),"wrong ratio");
    return 0;
}
