// Perimeter positions use parts per billion. Along a span the interpolation
// parameter uses parts per million. All output points are in integer nm.
import "surface-curves.flex";
// Interpolating cardinal spline with one-sided end derivatives.
fn cl_station(column,span,t,smooth) {
    let a=cg_at(column,span);let b=cg_at(column,span+1);
    if !t {return a;}if t==1000000 {return b;}
    if !smooth {return cl_mix(a,b,t);}
    let before=cg_at(column,span-1);let after=cg_at(column,span+2);
    let point=m_take(24);let k=0;
    while k<24 {
        let p=load64(a+k);let q=load64(b+k);let u=q-p;let v=u;
        if before {u=(q-load64(before+k))/2;}
        if after {v=(load64(after+k)-p)/2;}
        let c=3*(q-p)-2*u-v;let d=2*(p-q)+u+v;
        store64(point+k,p+(u+(c+d*t/1000000)*t/1000000)*t/1000000);k=k+8;
    }
    return point;
}
// A rail is anchored at a normalized perimeter position on every section.
// The two control points per span live in world coordinates. Endpoints
// are derived from the sketches, so edits cannot detach a rail.
fn cl_guides(feature,count,loops) {
    let by_loop=cg_array();let i=0;
    while i<loops && !cg_error {cg_push(by_loop,cg_array());i=i+1;}
    let specs=j_get(feature,"guides");if !specs {return by_loop;}
    if j_kind(specs)!=3 {return cg_fail("Loft guides must be an array");}
    let row=load64(specs+16);
    while row && !cg_error {
        let loop=j_integer(row,"loop");let list=cg_at(by_loop,loop);
        if !list || (j_get(row,"loop") && j_kind(j_get(row,"loop"))!=1) {return cg_fail("Unknown loft guide loop");}
        let at=cg_number(j_get(row,"at"))*1000;
        if at<0 || at>=1000000000 {return cg_fail("Loft guide position must be in [0,1)");}
        if cg_count(list) && at<=load64(cg_at(list,cg_count(list)-1)) {
            return cg_fail("Order loft guides by distinct increasing positions on each loop");
        }
        let segments=j_get(row,"controls");
        if j_kind(segments)!=3 || cg_j_count(segments)!=count-1 {
            return cg_fail("Provide a pair of cubic guide controls per loft span");
        }
        let s=load64(segments+16);let controls=cg_array();
        while s && !cg_error {
            if j_kind(s)!=3 || cg_j_count(s)!=2 {return cg_fail("A loft guide span needs two XYZ controls");}
            let p=load64(s+16);cg_push(controls,cg_v(cg_vector(p,0),cg_vector(load64(p+24),0),0));
            s=load64(s+24);
        }
        cg_push(list,cg_v(at,controls,0));row=load64(row+24);
    }
    return by_loop;
}
fn cl_rail_offsets(rails,span,t,smooth) {
    let offsets=cg_array();let i=0;
    while i<cg_count(rails) && !cg_error {
        let rail=cg_at(rails,i);let column=load64(rail+16);let ctrl=cg_at(load64(rail+8),span);
        let point=cl_bezier(cg_at(column,span),load64(ctrl),load64(ctrl+8),cg_at(column,span+1),t);
        let delta=cg_sub(point,cl_station(column,span,t,smooth));
        cg_push(offsets,cg_v(load64(rail),delta,0));i=i+1;
    }
    return offsets;
}
fn cl_ease(t) {return (t*t/1000000)*(3000000-2*t)/1000000;}
// Blend adjacent guide displacements around the closed loop. A lone guide
// falls to zero at the opposite perimeter location.
fn cl_guided(point,at,offsets) {
    let n=cg_count(offsets);if !n {return point;}
    let j=0;
    while j<n && load64(cg_at(offsets,j))<=at && cg_step() {j=j+1;}
    if cg_error {return point;}
    let left=cg_at(offsets,(j+n-1)%n);let right=cg_at(offsets,j%n);
    let a=load64(left);let b=load64(right);if a>=b {b=b+1000000000;}
    if at<a {at=at+1000000000;}
    let t=(at-a)*1000000/(b-a);let target=load64(right+8);
    if n==1 {if t>500000 {t=1000000-t;}t=2*t;target=cg_v(0,0,0);}
    let delta=cl_mix(load64(left+8),target,cl_ease(t));let k=0;
    while k<24 {store64(point+k,load64(point+k)+load64(delta+k));k=k+8;}
    return point;
}
