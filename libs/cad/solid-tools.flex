// Shared data-only dispatch for standalone CSG nodes and native v4 history.
// Dimensions are decimal mm in documents, integer nm inside the kernel.
import "implicit.flex";
import "modifiers.flex";
import "bezier-patch.flex";
import "perforated-plate.flex";

fn cg_tool_generator(kind) {
    return m_eq(kind,"point-hull") || m_eq(kind,"implicit") || m_eq(kind,"repair-mesh")
        || m_eq(kind,"bezier-patch") || m_eq(kind,"perforated-plate");
}
fn cg_tool_unary(kind) {
    return m_eq(kind,"hull") || m_eq(kind,"cleanup") || m_eq(kind,"simplify")
        || m_eq(kind,"refine") || m_eq(kind,"warp") || m_eq(kind,"twist")
        || m_eq(kind,"bend") || m_eq(kind,"clearance")
        || m_eq(kind,"subdivide") || m_eq(kind,"surface-stack");
}
fn cg_tool_binary(kind) {
    return m_eq(kind,"union") || m_eq(kind,"subtract") || m_eq(kind,"intersect")
        || m_eq(kind,"minkowski-sum") || m_eq(kind,"minkowski-difference") || m_eq(kind,"hull-pair");
}
fn cg_read_points(rows) {
    let count=cg_j_count(rows);
    if j_kind(rows)!=3 || !count || count>cg_vertex_limit {return cg_fail("Expected an array of XYZ points");}
    let points=cg_reserve(count);let p=load64(rows+16);
    while p && !cg_error {cg_push(points,cg_vector(p,0));p=load64(p+24);}
    return points;
}
fn cg_implicit_node(row) {
    let kind=j_string(row,"field");let cells=j_integer(row,"cells");
    if m_eq(kind,"sphere") {
        let center=cg_vector(j_get(row,"center"),1);let radius=cg_number(j_get(row,"radius"));
        if cg_error {return 0;}
        return cg_implicit_sphere(center,radius,cells);
    }
    if m_eq(kind,"gyroid") || m_eq(kind,"gyroid_clipped") {
        let size=cg_vector(j_get(row,"size"),0);let period=cg_number(j_get(row,"period"));
        let band=cg_number(j_get(row,"band"));if cg_error {return 0;}
        if m_eq(kind,"gyroid_clipped") {return cg_gyroid_clipped(size,period,band,cells);}
        return cg_gyroid(size,period,band,cells);
    }
    if !m_eq(kind,"grid") {return cg_fail("Implicit field must be grid, sphere, gyroid or gyroid_clipped");}
    let lo=cg_vector(j_get(row,"min"),0);let hi=cg_vector(j_get(row,"max"),0);
    if cg_error {return 0;}
    let nx=j_integer(row,"nx");let ny=j_integer(row,"ny");let nz=j_integer(row,"nz");
    let field=cg_field(lo,hi,nx,ny,nz);if !field {return 0;}
    let samples=j_get(row,"values");let count=(nx+1)*(ny+1)*(nz+1);
    if j_kind(samples)!=3 || cg_j_count(samples)!=count {return cg_fail("Grid needs one integer sample per lattice point");}
    let p=load64(samples+16);let i=0;
    while p && cg_step() {
        let value=j_value(p);
        if j_kind(p)!=1 || value< -1000000000000 || value>1000000000000 {return cg_fail("Invalid grid sample");}
        store64(load64(field+40)+i*8,value);i=i+1;p=load64(p+24);
    }
    if j_get(row,"level") && j_kind(j_get(row,"level"))!=1 {return cg_fail("Grid level must be an integer");}
    return cg_isosurface(field,j_integer(row,"level"));
}
fn cg_tool_create(kind,row) {
    if m_eq(kind,"bezier-patch") {return cg_bezier_patch(row);}
    if m_eq(kind,"perforated-plate") {return cg_perforated_plate(row);}
    if m_eq(kind,"implicit") {return cg_implicit_node(row);}
    if m_eq(kind,"point-hull") {return cg_hull_points(cg_read_points(j_get(row,"points")));}
    if m_eq(kind,"repair-mesh") {
        let tolerance=0;
        if j_get(row,"tolerance") {tolerance=cg_number(j_get(row,"tolerance"));}
        return cg_repair(j_get(row,"vertices"),j_get(row,"triangles"),tolerance);
    }
    return cg_fail("Unknown solid generator");
}
fn cg_tool_modify(kind,shape,row) {
    if !cg_count(shape) || cg_error {return cg_fail("Solid modifier needs an earlier, nonempty body");}
    if m_eq(kind,"subdivide") {return cad_subdivide(shape,cfm_integer(row,"levels"));}
    if m_eq(kind,"surface-stack") {return cad_cage_solid(cad_modifiers(cad_cage(shape),j_get(row,"steps")));}
    if m_eq(kind,"hull") {return cg_hull(shape);}
    if m_eq(kind,"cleanup") {return cg_cleanup(shape);}
    if m_eq(kind,"simplify") {return cg_simplify(shape,cg_number(j_get(row,"tolerance")));}
    if m_eq(kind,"clearance") {return cg_clearance(shape,cg_number(j_get(row,"margin")));}
    if m_eq(kind,"refine") {return cg_refine(shape,cg_number(j_get(row,"maxEdge")));}
    if m_eq(kind,"warp") {return cg_warp(shape,cg_read_points(j_get(row,"vertices")));}
    if m_eq(kind,"twist") || m_eq(kind,"bend") {
        let angle=cg_number(j_get(row,"degrees"));let tolerance=cg_number(j_get(row,"tolerance"));
        if cg_error || angle%1000 {return cg_fail("Deformation angle needs whole millidegrees");}
        return rm_deform(shape,angle/1000,m_eq(kind,"bend"),tolerance);
    }
    return cg_fail("Unknown solid modifier");
}
fn cg_tool_combine(kind,a,b) {
    if m_eq(kind,"union") || m_eq(kind,"subtract") || m_eq(kind,"intersect") {return cg_boolean(a,b,kind);}
    if m_eq(kind,"minkowski-sum") {return cg_minkowski_sum(a,b);}
    if m_eq(kind,"minkowski-difference") {return cg_minkowski_difference(a,b);}
    if m_eq(kind,"hull-pair") {return cg_hull(cg_join_faces(cg_copy(a),b));}
    return cg_fail("Unknown binary solid tool");
}
