// A closed solid spanning two bicubic Bézier patches. The upper and
// lower control nets share the same (u,v) orientation. Net rows vary
// along v and each row's four XYZ points vary along u.
import "surface-crossings.flex";
import "topology.flex";

fn cbp_net(rows) {
    if j_kind(rows)!=3 || cg_j_count(rows)!=4 {return cg_fail("A bicubic patch needs four rows of controls");}
    let net=cg_reserve(16);let row=load64(rows+16);
    while row && !cg_error {
        if j_kind(row)!=3 || cg_j_count(row)!=4 {return cg_fail("Each patch row needs four XYZ controls");}
        let p=load64(row+16);
        while p && !cg_error {cg_push(net,cg_vector(p,0));p=load64(p+24);}
        row=load64(row+24);
    }
    return net;
}
// With v fixed, a tensor product is a single cubic curve in u.
fn cbp_curve(net,v) {
    let curve=cg_reserve(4);let i=0;
    while i<4 && !cg_error {
        cg_push(curve,cl_bezier(cg_at(net,i),cg_at(net,i+4),cg_at(net,i+8),cg_at(net,i+12),v));i=i+1;
    }
    return curve;
}
fn cbp_point(curve,u) {
    return cl_bezier(cg_at(curve,0),cg_at(curve,1),cg_at(curve,2),cg_at(curve,3),u);
}
fn cbp_quad(out,a,b,c,d) {
    let before=cg_count(out);
    cg_face(out,a,b,c,0);cg_face(out,a,c,d,0);
    if cg_count(out)!=before+2 {return cg_fail("Patch has a collapsed cell");}
    return 1;
}
fn cbp_wall(out,a,b) {
    return cbp_quad(out,load64(a+8),load64(b+8),load64(b),load64(a));
}
fn cg_bezier_patch(row) {
    let upper=cbp_net(j_get(row,"controls"));if !upper || cg_error {return 0;}
    let lower=0;let thickness=0;
    if j_get(row,"bottom") {
        if j_get(row,"thickness") {return cg_fail("Choose a bottom patch or a thickness");}
        lower=cbp_net(j_get(row,"bottom"));if !lower || cg_error {return 0;}
    }else {
        thickness=cg_number(j_get(row,"thickness"));
        if thickness<=100 || cg_error {return cg_fail("Patch thickness must exceed the weld tolerance");}
    }
    let nu=16;let nv=16;
    if j_get(row,"uSegments") {nu=j_integer(row,"uSegments");}
    if j_get(row,"vSegments") {nv=j_integer(row,"vSegments");}
    if nu<1 || nv<1 || nu>cg_triangle_limit || nv>cg_triangle_limit {
        return cg_fail("Expected positive patch segment counts within the mesh budget");
    }
    let count=4*(nu*nv+nu+nv);
    if count>cg_triangle_limit || 2*(nu+1)*(nv+1)>cg_vertex_limit {return cg_fail("Patch exceeds the active mesh budget");}
    let out=cg_reserve(count);let prev=0;let i=0;
    while i<=nv && !cg_error {
        let v=i*1000000/nv;let top=cbp_curve(upper,v);let bottom=0;
        if lower {bottom=cbp_curve(lower,v);}
        let current=cg_reserve(nu+1);let j=0;
        while j<=nu && cg_charge(12) {
            let u=j*1000000/nu;let a=cbp_point(top,u);let b=0;
            if lower {b=cbp_point(bottom,u);}
            else {
                b=cg_v(load64(a),load64(a+8),load64(a+16)-thickness);
                if load64(b+16)< -5000000000 {return cg_fail("Patch exceeds +/-5000 mm");}
            }
            if cg_abs(load64(a)-load64(b))<=100 && cg_abs(load64(a+8)-load64(b+8))<=100
                && cg_abs(load64(a+16)-load64(b+16))<=100 {return cg_fail("Patch skins touch");}
            let d=cg_v(a,b,0);cg_push(current,d);
            if i && j && !cg_error {
                let p=cg_at(prev,j-1);let q=cg_at(prev,j);let s=cg_at(current,j-1);
                if !cbp_quad(out,load64(p),load64(q),a,load64(s))
                    || !cbp_quad(out,load64(p+8),load64(s+8),b,load64(q+8)) {return 0;}
                if i==1 && !cbp_wall(out,p,q) {return 0;}
                if j==nu && !cbp_wall(out,q,d) {return 0;}
                if i==nv && !cbp_wall(out,d,s) {return 0;}
                if j==1 && !cbp_wall(out,s,p) {return 0;}
            }
            j=j+1;
        }
        prev=current;i=i+1;
    }
    if cg_error || !ct_check_crossings(out,"Bicubic patch intersects itself") {return 0;}
    // Both mirrored and unmirrored control orders are useful. Orient the
    // complete shell outwards after checking the skins and side walls.
    let mark=m_state();let mesh=ct_mesh(count,0);i=0;
    while i<count && cg_step() {
        let ring=load64(cg_at(out,i));ct_triangle(mesh,cg_at(ring,0),cg_at(ring,1),cg_at(ring,2));i=i+1;
    }
    if cg_error {return 0;}
    let volume=ct_volume(mesh,cg_shape_bounds(out));cg_release(mark);
    if !volume {return cg_fail("Bicubic patch encloses no volume");}
    if volume<0 {i=0;while i<count && !cg_error {cg_flip(cg_at(out,i));i=i+1;}}
    return out;
}
