// An editable surface keeps persistent zero-based vertex IDs even when two
// points coincide (a shut eyelid or a UV seam). Only the explicit conversion
// back to a CAD solid welds positions and requires a closed, positive volume.
// Cage: array of XYZ points in nm, array of oriented index triples, optional
// per-corner UV buffer in millionths. All storage belongs to the CAD arena.
import "refine.flex";
import "../math/loop.flex";

fn cad_cage_points(c) {if !c {return 0;}return load64(c);}
fn cad_cage_faces(c) {if !c {return 0;}return load64(c+8);}
fn cad_cage_point(c,i) {return cg_at(cad_cage_points(c),i);}
fn cad_cage_face(c,i) {return cg_at(cad_cage_faces(c),i);}
fn cad_cage_vertices(c) {return cg_count(cad_cage_points(c));}
fn cad_cage_triangles(c) {return cg_count(cad_cage_faces(c));}
fn cfm_point_ok(p) {
    if !p {return 0;}
    let i=0;
    while i<24 {
        let v=load64(p+i);
        if v< -5000000000 || v>5000000000 {return 0;}
        i=i+8;
    }
    return 1;
}
fn cfm_valid(c) {
    if cg_error {return 0;}
    if !c || cad_cage_vertices(c)<3 || cad_cage_vertices(c)>cg_vertex_limit ||
        !cad_cage_triangles(c) || cad_cage_triangles(c)>cg_triangle_limit {
        return cg_fail("Surface needs indexed points and triangles within the CAD budget");
    }
    return 1;
}
fn cfm_copy3(p) {return cg_v(load64(p),load64(p+8),load64(p+16));}
fn cfm_result(c,points) {
    if cg_error {return 0;}
    if !c || cg_count(points)!=cad_cage_vertices(c) {return cg_fail("The surface vertex count changed");}
    return cg_v(points,load64(c+8),load64(c+16));
}
// Copy caller inputs. Faces reference IDs, never addresses or spatial hashes.
fn cad_cage_indexed(points,faces) {
    let nv=cg_count(points);let nf=cg_count(faces);
    if !cfm_valid(cg_v(points,faces,0)) {return 0;}
    let out=cg_reserve(nv);let tris=cg_reserve(nf);let i=0;
    while i<nv && !cg_error {
        let p=cg_at(points,i);
        if !cfm_point_ok(p) {return cg_fail("Surface vertex outside +/-5000 mm");}
        cg_push(out,cfm_copy3(p));i=i+1;
    }
    i=0;
    while i<nf && !cg_error {
        let t=cg_at(faces,i);
        if !t {return cg_fail("Missing surface triangle");}
        let a=load64(t);let b=load64(t+8);let d=load64(t+16);
        if a<0 || b<0 || d<0 || a>=nv || b>=nv || d>=nv || a==b || b==d || d==a {
            return cg_fail("Expected three different vertex IDs per triangle");
        }
        cg_push_face(tris,cfm_copy3(t));i=i+1;
    }
    if cg_error {return 0;}
    return cg_v(out,tris,0);
}
fn cad_cage(shape) {
    if !shape || !cg_count(shape) || cg_error {return cg_fail("A cage needs a solid");}
    let mesh=rm_source(shape);if !mesh {return 0;}
    let faces=cg_reserve(load64(mesh));let p=load64(mesh+16);
    let end=p+24*load64(mesh);
    while p<end && !cg_error {
        cg_push_face(faces,cg_v(load64(load64(p)+24),load64(load64(p+8)+24),load64(load64(p+16)+24)));
        p=p+24;
    }
    if cg_error {return 0;}
    return cg_v(cg_mesh_vertices,faces,0);
}
fn cad_cage_solid(c) {
    if !cfm_valid(c) {return 0;}
    let count=cad_cage_vertices(c);let n=cad_cage_triangles(c);
    cg_vertex_index(cg_table_size(2*count));
    let i=0;
    while i<count && cg_step() {
        let p=cad_cage_point(c,i);
        if !cfm_point_ok(p) {return cg_fail("Surface vertex outside +/-5000 mm");}
        if !cg_weld(p) || cg_count(cg_mesh_vertices)!=i+1 {return cg_fail("Coincident vertices cannot form a solid");}
        i=i+1;
    }
    if cg_error {return 0;}
    let mesh=ct_mesh(n,0);i=0;
    while i<n && cg_step() {
        let t=cad_cage_face(c,i);
        let a=cg_at(cg_mesh_vertices,load64(t));let b=cg_at(cg_mesh_vertices,load64(t+8));let d=cg_at(cg_mesh_vertices,load64(t+16));
        if !a || !b || !d || !cg_triangle_normal(a,b,d) {return cg_fail("Degenerate surface triangle");}
        ct_triangle(mesh,a,b,d);i=i+1;
    }
    if cg_error {return 0;}
    let result=cm_finish(mesh,-1);
    if cg_error || cg_count(result)!=n {return cg_fail("Solid conversion would remove surface faces");}
    return result;
}
// Compare connectivity, including order and winding. Two independent sculpts
// of one base may be combined; merely having equal point counts is insufficient.
fn cfm_matches(a,b) {
    if !a || !b || cad_cage_vertices(a)!=cad_cage_vertices(b) || cad_cage_triangles(a)!=cad_cage_triangles(b) {return 0;}
    if load64(a+8)==load64(b+8) {return 1;}
    let i=0;
    while i<cad_cage_triangles(a) && cg_step() {
        let p=cad_cage_face(a,i);let q=cad_cage_face(b,i);
        if load64(p)!=load64(q) || load64(p+8)!=load64(q+8) || load64(p+16)!=load64(q+16) {return 0;}
        i=i+1;
    }
    return !cg_error;
}
fn cfm_bounds(c) {
    let box=m_take(48);let p=cad_cage_point(c,0);
    bytes_copy(box,p,24);bytes_copy(box+24,p,24);
    let i=1;
    while i<cad_cage_vertices(c) && cg_step() {
        p=cad_cage_point(c,i);let j=0;
        while j<24 {
            let v=load64(p+j);
            if v<load64(box+j) {store64(box+j,v);}
            if v>load64(box+24+j) {store64(box+24+j,v);}
            j=j+8;
        }
        i=i+1;
    }
    return box;
}
