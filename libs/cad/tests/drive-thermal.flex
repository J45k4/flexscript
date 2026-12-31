import "../winding.flex";
import "../thermal-network.flex";

fn check_value(o,key,x) {
    let v=drv_get(o,key);
    if !f64_le(cad_f64_abs(f64_sub(v,x)),cad_f64_pow10(-9)) {m_print(2,j_encode(o));m_assert(0,key);}
    return 0;
}
fn check_winding(slots,poles,fund,fifth,seventh) {
    let s=j_parse("{\"coilPitchSlots\":1,\"turnsPerCoil\":10,\"strands\":2,\"bareDiameterMm\":0.4,\"insulatedDiameterMm\":0.45,\"usableSlotMm2\":15,\"stackLengthMm\":20,\"endTurnMm\":10,\"phaseLeadMm\":100,\"resistivityNanoOhmM\":17.24,\"maxInsulatedFill\":0.6,\"phaseArms\":1,\"maxDensityAmm2\":5}");
    cg_j_int(s,"slots",slots);cg_j_int(s,"poles",poles);
    let r=cad_winding(s);m_assert(drv_ready(r),"winding feasible");
    m_assert(cg_j_count(j_get(r,"coils"))==slots,"two sides per slot");
    check_value(r,"windingFactor",fund);check_value(r,"fifthFactor",fifth);check_value(r,"seventhFactor",seventh);
    check_value(r,"phaseLengthM",cad_f64_frac(60*10*(slots/3)+100,1000));
    cg_j_int(s,"turnsPerCoil",24);m_assert(m_eq(j_string(cad_winding(s),"status"),"failed"),"slot overflow");
    cg_j_int(s,"poles",poles+1);m_assert(!j_value(j_get(cad_winding(s),"ok")),"odd poles invalid");
    return 0;
}
fn test_heat() {
    let s=j_parse("{\"ambientC\":20,\"nodes\":[{\"id\":\"coil\",\"capacityJPerK\":2,\"ambientWPerK\":0,\"maxC\":55},{\"id\":\"case\",\"capacityJPerK\":2,\"ambientWPerK\":1,\"maxC\":40}],\"links\":[{\"a\":\"coil\",\"b\":\"case\",\"wPerK\":0.5}],\"steadyW\":[10,0]}");
    let r=cad_thermal_network(s);m_assert(drv_ready(r),"steady network");
    check_value(drv_first(j_get(r,"temperatures")),"endC",drv_i(50));
    check_value(drv_at(j_get(r,"temperatures"),1),"endC",drv_i(30));
    cg_j_int(drv_at(j_get(s,"nodes"),1),"ambientWPerK",0);
    m_assert(!drv_ready(cad_thermal_network(s)),"no heat sink");
    let t=j_parse("{\"ambientC\":20,\"nodes\":[{\"id\":\"w\",\"capacityJPerK\":10,\"ambientWPerK\":0,\"maxC\":25}],\"links\":[],\"maxStepS\":0.5,\"steps\":[{\"watts\":[10],\"durationS\":10}]}");
    r=cad_thermal_network(t);m_assert(m_eq(j_string(r,"status"),"failed"),"overheat");
    check_value(drv_first(j_get(r,"temperatures")),"endC",drv_i(30));check_value(r,"heatJ",drv_i(100));
    return 0;
}
fn test_winding() {
    // Independent magnitudes from SWAT-EM 1.0, double layer, pitch 1.
    check_winding(18,20,cad_f64_frac(945213636603,1000000000000),cad_f64_frac(139849938530,1000000000000),cad_f64_frac(60661705711,1000000000000));
    let f=cad_f64_frac(933012701892,1000000000000);let h=f64_sub(cad_f64_one(),f);
    check_winding(24,28,f,h,h);check_winding(36,42,f,h,h);return 0;
}
fn test_material_links() {
    let study=j_parse("{\"ambientC\":20,\"nodes\":[{\"id\":\"a\",\"massKg\":0.2,\"specificHeatJPerKgK\":1000,\"ambientWPerK\":0,\"maxC\":60},{\"id\":\"b\",\"densityKgM3\":2500,\"volumeMm3\":100000,\"specificHeatJPerKgK\":900,\"surfaceMm2\":50000,\"convectionWPerM2K\":20,\"maxC\":50}],\"links\":[{\"a\":\"a\",\"b\":\"b\",\"areaMm2\":1000,\"conductivityWPerMK\":4,\"lengthMm\":2}],\"steadyW\":[10,0]}");
    let r=cad_thermal_network(study);m_assert(drv_ready(r),"steady thermal path");
    let rows=j_get(r,"temperatures");
    check_value(drv_first(rows),"endC",drv_i(35));check_value(drv_at(rows,1),"endC",drv_i(30));
    check_value(drv_first(rows),"capacityJPerK",drv_i(200));check_value(drv_at(rows,1),"capacityJPerK",drv_i(225));
    cg_j_int(drv_first(j_get(study,"nodes")),"capacityJPerK",100);
    m_assert(!j_value(j_get(cad_thermal_network(study),"ok")),"ambiguous thermal mass");
    return 0;
}
fn main() {
    test_winding();test_heat();test_material_links();
    m_print(1,"PASS drive-thermal\n");return 0;
}
