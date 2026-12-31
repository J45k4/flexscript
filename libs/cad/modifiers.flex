// A stack is a JSON array, evaluated from its immutable control mesh. The
// native feature history and the imperative API use exactly the same data.
// Lengths in documents are mm. Weights and strength are integer per mille.
import "sculpt.flex";

fn cfm_integer(row,key) {
    let v=j_get(row,key);
    if j_kind(v)!=1 {return cg_fail(m_cat("Expected an integer for ",key));}
    return j_value(v);
}
fn cfm_um(row,key) {
    let n=cg_number(j_get(row,key));
    if n%1000 {return cg_fail("Brush dimensions use whole micrometres");}
    return n/1000;
}
fn cfm_axis(c,axis,lower,upper,twist) {
    if !cfm_valid(c) {return 0;}
    if axis<0 || axis>2 {return cg_fail("Modifier axis must be 0, 1 or 2");}
    if twist {
        if upper< -1440000 || upper>1440000 {return cg_fail("Cage twist exceeds four turns");}
    }else if lower<1 || lower>10000 || upper<1 || upper>10000 {return cg_fail("Taper factors must be 1..10000 per mille");}
    let a=8*axis;let b=8*((axis+1)%3);let d=8*((axis+2)%3);
    let box=cfm_bounds(c);let start=load64(box+a);let span=load64(box+a+24)-start;
    if span<=0 {return cg_fail("A modifier needs nonzero extent along its axis");}
    let x=(load64(box+b)+load64(box+24+b))/2;let y=(load64(box+d)+load64(box+24+d))/2;
    let n=cad_cage_vertices(c);let points=cg_reserve(n);let i=0;
    while i<n && !cg_error {
        let p=cad_cage_point(c,i);let q=cfm_copy3(p);
        let t=lower+loop_round((upper-lower)*(load64(p+a)-start),span);
        let cos=t*1000;let sin=0;
        if twist {cos=cg_cos(t);sin=cg_sin(t);}
        let u=load64(p+b)-x;let v=load64(p+d)-y;
        store64(q+b,x+loop_round(cos*u-sin*v,1000000));
        store64(q+d,y+loop_round(sin*u+cos*v,1000000));
        if !cfm_point_ok(q) {return cg_fail("Axis deformation exceeds +/-5000 mm");}
        cg_push(points,q);i=i+1;
    }
    return cfm_result(c,points);
}
fn cad_taper(c,axis,start,end) {return cfm_axis(c,axis,start,end,0);}
fn cad_cage_twist(c,axis,millidegrees) {return cfm_axis(c,axis,0,millidegrees,1);}
fn cfm_step(c,row,depth,budget) {
    let kind=j_string(row,"kind");
    if m_eq(kind,"subdivide") {
        if depth {return cg_fail("A shape key cannot change topology");}
        return cad_cage_subdivide(c,cfm_integer(row,"levels"));
    }
    if m_eq(kind,"taper") {return cad_taper(c,cfm_integer(row,"axis"),cfm_integer(row,"start"),cfm_integer(row,"end"));}
    if m_eq(kind,"twist") {return cad_cage_twist(c,cfm_integer(row,"axis"),cfm_integer(row,"millidegrees"));}
    if m_eq(kind,"shape-key") {
        if depth {return cg_fail("A shape key cannot contain another key");}
        let target=cfm_stack(c,j_get(row,"steps"),depth+1,budget);
        if !target {return 0;}
        let key=cad_shape_key(c,target);
        return cad_shape_apply(c,key,cfm_integer(row,"weight"));
    }
    if m_eq(kind,"grab") || m_eq(kind,"inflate") || m_eq(kind,"smooth") {
        let center=cg_vector(j_get(row,"center"),0);let radius=cfm_um(row,"radius");
        if m_eq(kind,"grab") {return cad_grab(c,center,radius,cg_vector(j_get(row,"delta"),0));}
        if m_eq(kind,"inflate") {return cad_inflate(c,center,radius,cfm_um(row,"depth"));}
        return cad_smooth(c,center,radius,cfm_integer(row,"strength"));
    }
    return cg_fail("Unrecognised surface modifier");
}
fn cfm_stack(c,rows,depth,budget) {
    if j_kind(rows)!=3 {return cg_fail("Expected an array of surface modifiers");}
    let row=load64(rows+16);
    while row && c && cg_step() {
        let suppressed=j_get(row,"suppressed");
        if j_kind(row)!=4 || (suppressed && j_kind(suppressed)!=5) {return cg_fail("Invalid modifier or suppression flag");}
        store64(budget,load64(budget)+1);
        if load64(budget)>256 {return cg_fail("A stack supports at most 256 modifiers");}
        if !j_value(suppressed) {
            store64(budget+8,load64(budget+8)+cad_cage_vertices(c)+cad_cage_triangles(c));
            if load64(budget+8)>4000000 {return cg_fail("Surface stack exceeds the evaluation budget");}
            c=cfm_step(c,row,depth,budget);
        }
        row=load64(row+24);
    }
    if cg_error {return 0;}
    return c;
}
fn cad_modifiers(c,rows) {
    if !cfm_valid(c) {return 0;}
    return cfm_stack(c,rows,0,cg_zero_words(2));
}
