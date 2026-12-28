// Continuous checks for an input-driven four-bar on one assembly branch.
// P is the crank pin, Q the output pin, D=Q-P and A,B the fixed pivots.
// The angular derivatives are
//   output' = cross(P-A,D) / cross(Q-B,D)
//   link'   = cross(P-A,Q-B) / cross(Q-B,D)    (absolute yaw).
// A relative tie joint has derivative link'-1. Prove monotonicity before
// using endpoint angles to bound subintervals. Fail closed near toggles,
// reversals and angle wraps. Solved samples alone are not a motion bound.
global CM_PATH_ONE=100000000;

fn cm_path_scalar(delta,u) {
    return delta/CM_PATH_ONE*u+(delta%CM_PATH_ONE)*u/CM_PATH_ONE;
}

fn cm_path_bar_proof(g,start,span,out) {
    if !load64(g+CM_FB_RELATIVE) || !span || cg_abs(span)>90000000 {return 0;}
    let ri=load64(g+CM_FB_INPUT);let rc=load64(g+CM_FB_LINK);let ro=load64(g+CM_FB_OUTPUT);
    let ax=load64(g+CM_FB_A);let ay=load64(g+CM_FB_A+8);
    let bx=load64(g+CM_FB_B);let by=load64(g+CM_FB_B+8);
    let x=f64_sub(bx,ax);let y=f64_sub(by,ay);
    let ground=f64_sqrt(f64_add(f64_mul(x,x),f64_mul(y,y)));
    // Each slice advances at most 2 degrees (< 0.036 rad). Bound the
    // change in (ro²+rc²-|B-P|²)/2 = dot(Q-B,D) by |B-A| ri |dAngle|.
    let margin=f64_mul(f64_mul(ground,ri),cad_f64_frac(36,1000));
    let sum=f64_add(f64_mul(ro,ro),f64_mul(rc,rc));
    let prod=f64_mul(ro,rc);
    let bound=f64_mul(ri,cad_f64_max(ro,f64_div(rc,f64_from_i64(3))));
    let need=f64_mul(f64_mul(bound,bound),cad_f64_frac(101,100));
    let n=(cg_abs(span)+1999999)/2000000;let k=0;
    while k<n {
        if !cm_four_bar_pose(g,start+span*k/n,0,out) {return 0;}
        let px=load64(out+16);let py=load64(out+24);
        x=f64_sub(bx,px);y=f64_sub(by,py);
        let d2=f64_add(f64_mul(x,x),f64_mul(y,y));
        let dot=f64_add(f64_mul(cad_f64_abs(f64_sub(sum,d2)),cad_f64_half()),margin);
        // Positive area implies a real, distinct circle intersection.
        // This stronger bound ensures |link'| < 1 and |output'| < 3.
        if !f64_gt(f64_sub(f64_mul(prod,prod),f64_mul(dot,dot)),need) {return 0;}
        // |d cross(P-A,D)| <= ri rc (1+|link'|) |dAngle|.
        let cross=f64_sub(f64_mul(f64_sub(px,ax),f64_sub(load64(out+40),py)),
                          f64_mul(f64_sub(py,ay),f64_sub(load64(out+32),px)));
        if !f64_gt(cad_f64_abs(cross),f64_mul(f64_mul(ri,rc),cad_f64_frac(8,100))) {return 0;}
        k=k+1;
    }
    return 1;
}

// The curve stores its parent easing, the linkage and a small memo for
// repeated BVH probes at identical times. Only the two followers need it.
fn cm_path_bar_curve(left,right,cp,id,parent) {
    let g=cm_four_bar(cp);let input=j_string(cp,"inputMateId");
    let start=cm_couplings_get_deg_nm(left,input);
    let span=cm_couplings_get_deg_nm(right,input)-start;
    let initial=cm_couplings_get_deg_nm(left,id);
    let delta=cm_couplings_get_deg_nm(right,id)-initial;
    let out=m_take(48);let field=0;
    if m_eq(id,j_string(cp,"couplerMateId")) {field=8;}
    if !g || !delta || cg_abs(delta)+3*cg_abs(span)>=360000000 || !cm_path_bar_proof(g,start,span,out)
        || !cm_four_bar_pose(g,start,0,out) || cg_abs(load64(out+field)-initial)>1
        || !cm_four_bar_pose(g,start+span,0,out) || cg_abs(load64(out+field)-initial-delta)>1 {
        return cg_fail("Cannot bound a closed four-bar trajectory");
    }
    // A speed bound in units of average joint speed. Smooth easing may
    // double the input rate. Use 3 also for the relative link (bound 2).
    let factor=3*cg_abs(span)/cg_abs(delta)+1;
    if parent {factor=factor*2;}
    if factor>64 {return cg_fail("Four-bar speed exceeds sweep bounds");}
    let bar=m_take(72);store64(bar,g);store64(bar+8,start);store64(bar+16,span);
    store64(bar+24,initial);store64(bar+32,delta);store64(bar+40,field);
    store64(bar+48,out);store64(bar+56,-1);store64(bar+64,0);
    return cg_v(parent,factor,bar);
}

fn cm_path_bar_ease(u,bar) {
    let delta=load64(bar+32);let out=load64(bar+48);
    if u==load64(bar+56) {return load64(bar+64);}
    let input=load64(bar+8)+cm_path_scalar(load64(bar+16),u);
    if !cm_four_bar_pose(load64(bar),input,0,out) {return cg_fail("Four-bar lost closure during sweep");}
    let progress=(load64(out+load64(bar+40))-load64(bar+24))*CM_PATH_ONE/delta;
    let value=cad_clamp_int(progress,0,CM_PATH_ONE);
    store64(bar+56,u);store64(bar+64,value);
    return value;
}
