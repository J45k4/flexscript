import "../electromagnetics.flex";

// Unit square with a centre node and zero boundary. With mu0 J = 12,
// integral(f*N) = 4 at the centre, stiffness 4, hence Az = 1.
fn test_plane() {
    let xy=drv_zeros(80);let cells=drv_zeros(4*56);
    let known=drv_zeros(8);let values=drv_zeros(40);let az=drv_zeros(40);let field=drv_zeros(64);
    let i=0;
    while i<4 {
        store8(known+i,1);
        store64(xy+i*16,drv_i(i==1 || i==2));store64(xy+i*16+8,drv_i(i>1));
        let p=cells+i*56;store64(p,i);store64(p+8,(i+1)%4);store64(p+16,4);
        store64(p+24,cad_f64_one());store64(p+32,f64_div(drv_i(12),drv_mu0()));i=i+1;
    }
    store64(xy+64,cad_f64_half());store64(xy+72,cad_f64_half());
    m_assert(cad_magnetic_plane(5,xy,known,values,4,cells,az,field),"Poisson solve");
    m_assert(f64_lt(cad_f64_abs(f64_sub(load64(az+32),cad_f64_one())),cad_f64_pow10(-10)),"point potential");
    // Uniform field via Az = 2 y - 3 x. Verify B, including its sign.
    i=0;
    while i<4 {
        store64(cells+i*56+32,0);store64(values+i*8,f64_sub(drv_scale(load64(xy+16*i+8),2),drv_scale(load64(xy+16*i),3)));
        i=i+1;
    }
    m_assert(cad_magnetic_plane(5,xy,known,values,4,cells,az,field),"inhomogeneous boundary");
    i=0;
    while i<4 {
        m_assert(f64_lt(cad_f64_abs(f64_sub(load64(field+i*16),drv_i(2))),cad_f64_pow10(-9)),"Bx");
        m_assert(f64_lt(cad_f64_abs(f64_sub(load64(field+i*16+8),drv_i(3))),cad_f64_pow10(-9)),"By");
        i=i+1;
    }
    store64(cells+24,f64_inf(0));
    m_assert(!cad_magnetic_plane(5,xy,known,values,4,cells,az,field),"infinite permeability");
    store64(cells+24,cad_f64_one());store64(cells+32,f64_nan());
    m_assert(!cad_magnetic_plane(5,xy,known,values,4,cells,az,field),"invalid excitation");
    store64(cells+32,0);
    m_assert(!cad_magnetic_plane(5,xy,known,values,1,cells,az,field),"unattached node");
    store64(cells,5);m_assert(!cad_magnetic_plane(5,xy,known,values,4,cells,az,field),"out-of-bounds node");
    return 0;
}
fn main() {test_plane();test_dipole();test_rotor();test_steel_curve();test_refinement();m_print(1,"PASS drive-field\n");return 0;}

// FEMM torque benchmark parameters. Solve the external field separately
// (linear superposition, unit relative permeability) and rotate the
// magnetization in that field. The derivative of the source integral
// should give -sin(theta) N m for this dipole.
fn test_dipole() {
    let xy=drv_zeros(80);let cells=drv_zeros(224);
    let known=drv_zeros(8);let values=drv_zeros(40);let az=drv_zeros(40);let field=drv_zeros(64);
    let tri=drv_zeros(4*DRV_TRI_BYTES);let i=0;
    store64(xy+64,cad_f64_frac(5,1000));store64(xy+72,cad_f64_frac(25,10000));
    while i<4 {
        let q=cells+i*56;store64(q,i);store64(q+8,(i+1)%4);store64(q+16,4);store64(q+24,cad_f64_one());
        store8(known+i,1);
        store64(xy+i*16,cad_f64_frac(i==1 || i==2,100));store64(xy+i*16+8,cad_f64_frac(i>1,200));
        store64(values+8*i,load64(xy+i*16+8));i=i+1;
    }
    m_assert(cad_magnetic_plane(5,xy,known,values,4,cells,az,field),"one tesla");
    let include_all=drv_zeros(8);let derivative=drv_zeros(40);
    let angle=0;
    while angle<360 {
        cad_la_zero(derivative,5);let br=drv_scale(drv_mu0(),1000000);
        let x=cad_f64_neg(f64_mul(br,f64_sin(drv_rad(drv_i(angle)))));
        let y=f64_mul(br,f64_cos(drv_rad(drv_i(angle))));i=0;
        while i<4 {
            let t=tri+DRV_TRI_BYTES*i;
            m_assert(drv_triangle(t,xy,i,(i+1)%4,4,cad_f64_one()),"magnetic element");
            drv_source(t,include_all,derivative,0,x,y);i=i+1;
        }
        let torque=f64_div(drv_ratio(cad_la_dot(az,derivative,5),50),drv_mu0());
        m_assert(f64_lt(cad_f64_abs(f64_add(torque,f64_sin(drv_rad(drv_i(angle))))),cad_f64_pow10(-9)),"analytic dipole torque");
        angle=angle+15;
    }
    return 0;
}
fn field_fixture() {
    return j_parse("{\"slots\":6,\"poles\":4,\"coilPitchSlots\":1,\"turnsPerCoil\":6,\"magnetArcFraction\":0.8,\"slotFraction\":0.5,\"stackLengthMm\":10,\"phaseArms\":2,\"rpm\":600,\"steelMuR\":200,\"magnetMuR\":1,\"remanenceT\":0.8,\"saturationT\":5,\"statorBoreRadiusMm\":5,\"slotRootRadiusMm\":10,\"tipRadiusMm\":15,\"magnetInnerRadiusMm\":16,\"magnetOuterRadiusMm\":18,\"rotorRadiusMm\":20,\"sectorsPerSlot\":8,\"harmonicPairs\":2,\"samples\":24}");
}
fn test_rotor() {
    let s=field_fixture();
    let out=cad_electromagnetics(s);m_assert(drv_ready(out),"rotor solves");
    let kt=drv_get(out,"torqueNmPerArms");m_assert(f64_gt(kt,0),"positive fundamental");
    m_assert(f64_lt(cad_f64_abs(f64_sub(drv_get(out,"meanTorqueNm"),drv_scale(kt,2))),cad_f64_pow10(-9)),"coenergy and phase torque");
    cg_j_int(s,"phaseArms",0);cg_j_int(s,"rpm",1200);cg_j_set(s,"saturationT",cg_json_number(1000));
    let idle=cad_electromagnetics(s);m_assert(m_eq(j_string(idle,"status"),"failed"),"saturation limit");
    m_assert(f64_lt(cad_f64_abs(drv_get(idle,"meanTorqueNm")),cad_f64_pow10(-8)),"zero mean cogging");
    m_assert(f64_lt(cad_f64_abs(f64_sub(drv_scale(drv_get(out,"backEmfPhaseVrms"),2),drv_get(idle,"backEmfPhaseVrms"))),cad_f64_pow10(-8)),"EMF scales with speed");
    cg_j_int(s,"sectorsPerSlot",5);
    m_assert(!j_value(j_get(cad_electromagnetics(s),"ok")),"invalid mesh");
    return 0;
}


fn test_steel_curve() {
    let study=field_fixture();let table=j_parse("[[0,0],[6]]");
    j_add(drv_at(table,1),0,drv_json(f64_div(drv_i(6),drv_scale(drv_mu0(),200))));
    j_add(study,"steelBH",table);j_add(study,"operatingPointsDeg",j_parse("[0,45]"));
    let result=cad_electromagnetics(study);
    m_assert(drv_ready(result) && f64_lt(drv_get(result,"maxNonlinearDeltaNm"),cad_f64_pow10(-8)),"linear BH agrees with superposition");
    let row=drv_first(j_get(result,"nonlinearPoints"));
    m_assert(f64_lt(cad_f64_abs(f64_sub(drv_get(row,"torqueNm"),drv_get(drv_first(j_get(result,"samples")),"torqueNm"))),cad_f64_pow10(-8)),"coenergy torque at fixed current");
    cg_j_set(study,"steelBH",j_parse("[[0,0],[0.8,3183.1],[1.0,4300],[1.2,6500],[1.4,10000],[1.8,200000],[4.0,1850000]]"));
    result=cad_electromagnetics(study);row=drv_first(j_get(result,"nonlinearPoints"));
    m_assert(drv_ready(result) && j_integer(row,"newtonIterations")>0,"nonlinear steel convergence");
    m_assert(f64_lt(drv_get(row,"relativeResidual"),cad_f64_pow10(-8)),"nonlinear residual");
    m_assert(f64_gt(drv_get(result,"maxNonlinearDeltaNm"),cad_f64_pow10(-7)),"saturation changes torque");
    cg_j_set(study,"steelBH",j_parse("[[0,0],[0.1,100]]"));
    result=cad_electromagnetics(study);
    m_assert(m_eq(j_string(result,"status"),"unverified") && !j_get(result,"nonlinearPoints"),"no extrapolated data");
    cg_j_set(study,"steelBH",j_parse("[[0,0],[1,200],[1.2,100]]"));
    m_assert(!j_value(j_get(cad_electromagnetics(study),"ok")),"nonmonotone H");
    return 0;
}
fn test_refinement() {
    let study=field_fixture();
    let check=j_parse("{\"sectorsPerSlot\":12,\"radialRefinement\":1,\"maxRelativeKt\":0.0000001,\"maxCoggingChangeNm\":0.02,\"maxSteelChangeT\":1,\"maxRippleChangeNm\":0.1}");
    j_add(study,"refinement",check);
    let r=cad_electromagnetics(study);
    m_assert(m_eq(j_string(r,"status"),"unverified"),"strict sensitivity limit");
    m_assert(j_integer(r,"nodes")==864 && j_integer(j_get(r,"refinement"),"coarseNodes")==576,"fine mesh returned");
    cg_j_int(check,"sectorsPerSlot",8);
    m_assert(!j_value(j_get(cad_electromagnetics(study),"ok")),"no comparison against the same mesh");
    return 0;
}
