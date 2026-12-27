// Public CAD operations, units and topology. No native geometry dependency.
import "cad";
import "cad/profile.flex";

// Dense fixtures also triangulate, validate and encode one or more STLs.
// Allow for restricted interpreter overhead without changing CAD budgets.
fn solid_batch_begin() {
    cad_begin();
    cg_deadline=m_now()+30000;
    return 0;
}
fn test_solid_deadline() {
    cad_begin();
    cg_deadline=m_now()-1;
    m_assert(!cg_charge(256) && cg_error,"Stop geometry work after the deadline");
    cad_begin();
    m_assert(cg_charge(256) && !cg_error,"A new build resets the deadline");
    return 0;
}
fn solid_check_mesh(mesh,volume) {
    m_assert(!cg_error,cg_error);
    m_assert(!j_get(mesh,"error") && j_value(j_get(mesh,"closed")),"Expected a closed solid");
    let part=load64(j_get(mesh,"parts")+16);
    let actual=cg_number_bounded(j_get(part,"volume_mm3"),1000000);
    if volume {m_assert(cg_abs(actual-volume)<=10,"Solid volume differs by more than 0.000010 mm^3");}
    let bytes=cg_stl(mesh);
    m_assert(!cg_error,cg_error);
    m_assert(bytes && load64(bytes+8)==84+50*j_integer(mesh,"triangles"),"Invalid binary STL");
    return j_integer(mesh,"triangles");
}
fn solid_check(shape,volume) {return solid_check_mesh(cad_mesh(shape,"a","Test","#123456"),volume);}

// Shuffled boxes exercise the compact line index at the origin and the
// lattice index far away. Every individual box has correctly paired edges.
fn solid_ordered_edges(shift) {
    solid_batch_begin();
    let parts=cg_array();let box=cad_box(4,4,4);let i=0;
    while i<12 {
        cg_join(parts,cad_move(box,shift+8*((i*5)%12),0,0));
        i=i+1;
    }
    m_assert(solid_check(cad_cleanup(parts),768000000)==144,"Accept separated boxes in face order");
    // The last box shares only part of an edge with the box at x=40.
    solid_batch_begin();
    cg_join(parts,cad_move(box,shift+41,4,4));
    let mesh=cad_mesh(parts,"overlap","Overlap","#123456");
    m_assert(!cg_error && j_integer(mesh,"triangles")==156 && j_value(j_get(mesh,"closed")),"Paired, touching boxes");
    m_assert(!cg_stl(mesh) && !cg_error,"Reject a partial edge overlap in the STL facets");
    solid_batch_begin();
    m_assert(!cad_cleanup(parts) && cg_error && m_eq(cg_error,"Surface has overlapping edge segments"),
        "Reject a partial edge overlap when cleaning a surface");
    return 0;
}
fn test_solid_face_order() {
    solid_ordered_edges(0);solid_ordered_edges(2000);
    solid_batch_begin();
    // The skipped first row must neither enter the pass nor displace the last face.
    let box=cm_index(cad_box(3,4,5));let mesh=ct_mesh(13,0);let a=cg_at(cg_mesh_vertices,0);
    ct_triangle(mesh,a,a,a);
    cg_compute_copy(load64(mesh+16)+24,load64(box+16),12*24);store64(mesh,13);
    let graph=cm_graph(mesh,0);
    m_assert(graph && !cg_error && cg_count(load64(graph+8))==12,"Check only active faces after a degenerate row");
    return 0;
}

fn test_solid_boolean() {
    cad_begin();
    let a=cad_box(10,12,14);let same=cad_box(10,12,14);let tool=cad_move(cad_box(2,2,2),1,2,3);
    solid_check(cad_union(a,same),1680000000);
    solid_check(cad_intersect(a,same),1680000000);
    m_assert(!cg_count(cad_subtract(a,same)) && !cg_error,"Self difference is empty");
    solid_check(cad_intersect(a,tool),8000000);
    solid_check(cad_subtract(a,tool),1672000000);
    solid_check(cad_union(a,cad_move(same,10,0,0)),3360000000);
    m_assert(!cg_count(cad_intersect(a,cad_move(same,10,0,0))),"Face contact has no volume");
    let saved=cad_mesh(a,"saved","Original","#123456");
    let fresh=solid_check(cad_subtract(a,cad_move(same,100,0,0)),1680000000);
    m_assert(fresh==12,"A remote tool must not subdivide a box");
    solid_check(tool,8000000);
    solid_check_mesh(saved,1680000000);
    solid_check_mesh(j_parse(j_encode(saved)),1680000000);
    cg_j_set(saved,"triangles",j_number(4));m_assert(!cg_stl(saved),"Reject inconsistent facet counts");
    let edge=cad_union(a,cad_move(same,10,12,0));
    m_assert(!cg_stl(cad_mesh(edge,"edge","Edge","#123456")),"Four incident faces must not print as a manifold");
    cad_begin();
    let corner=cad_union(a,cad_move(same,10,12,14));
    m_assert(!cg_stl(cad_mesh(corner,"corner","Corner","#123456")),"A bow-tie vertex must not pass the STL gate");
    cad_begin();
    m_assert(!cad_refine(corner,50) && cg_error,"An unchanged mesh must still pass vertex fan validation");
    cad_begin();
    // Two individually closed shells share only part of an edge. Neither
    // endpoint of one coincides with any vertex of the other.
    let shifted=cad_move(cad_box(4,4,4),-1,12,14);
    let partial=cg_join(cg_copy(a),shifted);
    m_assert(!cg_stl(cad_mesh(partial,"partial","Partial","#123456")),"Reject partial edge contacts");
    m_assert(!cad_cleanup(partial) && cg_error,"Cleanup must not hide coincident edge segments");
    cad_begin();
    let rows=cg_zero_words(16);
    let start=cg_v(-7,-12,-29);let mid=cg_v(-1,-3,-8);let end=cg_v(5,6,13);
    m_assert(ct_add_interval(rows,15,start,mid) && ct_add_interval(rows,15,end,mid),"Allow adjacent slanted segments");
    m_assert(!ct_add_interval(rows,15,cg_v(3,3,6),cg_v(-5,-9,-22)),"Recognize reversed overlapping lattice edges");
    cad_begin();
    let p=cg_v(-4500000000,0,0);let q=cg_v(4500000000,0,0);
    let data=cg_array();cg_push(data,cg_v(0,0,0));cg_push(data,cg_v(1000000000,150,0));
    let tree=cg_kd_build(data,0,1,0);let splits=cg_array();let query=m_take(88);
    cg_prepare_edge(query,p,q,splits);cg_edge_query_prepared(tree,query);
    m_assert(cg_count(splits)==1 && !load64(load64(cg_at(splits,0)+8)),"Long edges retain the unscaled weld distance");
    // Interleaved off-edge points force multiple partitions. Neither
    // endpoint belongs to the result, even if it is a distinct vector.
    let points=cg_array();let i=0;
    while i<65 {
        let x=(i*17%65-32)*1000000;
        cg_push(points,cg_v(x,0,0));cg_push(points,cg_v(x,101,0));
        i=i+1;
    }
    let branches=cg_kd_build(points,0,cg_count(points)-1,0);let found=cg_array();
    cg_prepare_edge(query,cg_v(-32000000,0,0),cg_v(32000000,0,0),found);
    cg_edge_query_prepared(branches,query);
    m_assert(cg_count(found)==63 && !cg_error,"Find all interior vertices across spatial buckets");
    cg_triangle_limit=400000;
    m_assert(!cg_stl(j_parse("{\"closed\":true,\"triangles\":340000}")) && cg_error,"Reject oversized STL before arena allocation");
    cad_begin();
    return 0;
}
fn test_solid_indexed_surfaces() {
    solid_batch_begin();
    let loop=cg_read_points(j_parse("[[0,0,0],[6,0,0],[6,2,0],[2,2,0],[2,4,0],[0,4,0]]"));
    let planes=j_parse("[\"XY\",\"XZ\",\"YZ\"]");let item=load64(planes+16);
    while item {
        let plane=pc_reference_frame(j_value(item));
        let shape=pc_prism(loop,plane,-7000000,3000000);
        // The hull fills half the 4 x 2 mm notch. Taking the outline must
        // leave the paired coordinates and the original solid intact.
        m_assert(solid_check(cad_hull(shape),60000000)==16,"Hull of a concave extrusion");
        solid_check(shape,48000000);
        let clean=cad_cleanup(shape);
        solid_check(cad_hull(clean),60000000);
        let fast=cad_mesh(clean,"a","Test","#123456");
        let generic=cad_mesh(cg_copy(clean),"a","Test","#123456");
        m_assert(m_eq(j_encode(fast),j_encode(generic)),"Indexed surface preserves mesh order");
        item=load64(item+24);
    }
    let edited=cad_cleanup(cad_box(3,4,5));
    cg_flip(cg_at(edited,3));
    let bodies=cg_array();cg_push(bodies,cg_solid("a","Box","#123456",edited));
    let checked=cg_tessellate_faces(bodies,1);
    m_assert(!cg_error && !j_value(j_get(checked,"closed")),"Revalidate changed surface winding");
    let part=load64(j_get(checked,"parts")+16);
    m_assert(cg_j_count(j_get(part,"face_spans"))==12,"Rebuild face ranges after a changed ring");
    return 0;
}
fn test_solid_orientation() {
    solid_batch_begin();
    // The six products nearly cancel. The determinant is exactly -1,
    // including across the boundary between the two integer paths.
    let a=cg_v(0,0,0);let n=999999999;
    while n<=1000000001 {
        let b=cg_v(n,n-1,1);let c=cg_v(n-1,n-2,1);let p=cg_v(n,n-1,2);
        m_assert(hg_plane_side(a,b,c,p)<0 && hg_plane_side(a,c,b,p)>0,"One cubic nanometre");
        m_assert(!hg_plane_side(a,b,c,cg_v(1,1,0)),"Exact coplanar orientation");
        n=n+1;
    }
    let b=cg_v(1000000000,1000000000,-1000000000);
    let c=cg_v(-1000000000,1000000000,1000000000);
    let p=cg_v(1000000000,-1000000000,1000000000);
    m_assert(hg_plane_side(a,b,c,p)>0 && hg_plane_side(a,b,p,c)<0,"Large determinant of both signs");
    return 0;
}
fn test_solid_snapshot() {
    solid_batch_begin();
    let shape=cad_cleanup(cad_sphere(8,24));
    let tag=load64(shape+24);let source=load64(tag+16);let n=load64(tag+8);
    m_assert(!cg_error && ct_pristine(shape,source,n),"Indexed surface has a checked snapshot");
    let before=j_encode(cad_mesh(shape,"a","Test","#123456"));
    let v=load64(load64(source+16));let id=load64(v+24);let x=load64(v);
    store64(v+24,n);
    m_assert(!ct_pristine(shape,source,n),"Reject a changed vertex ID");
    store64(v+24,id);store64(v,x+1000);
    m_assert(!ct_pristine(shape,source,n),"Reject a moved corner even when all rings share it");
    let after=j_encode(cad_mesh(shape,"a","Test","#123456"));
    let fresh=j_encode(cad_mesh(cg_copy(shape),"a","Test","#123456"));
    m_assert(!cg_error && !m_eq(before,after) && m_eq(after,fresh),"Rebuild coordinates, bounds and volume");
    store64(v,x);
    m_assert(ct_pristine(shape,source,n),"Restoring the original point restores the ordered snapshot");
    cg_flip(cg_at(shape,1));
    m_assert(!ct_pristine(shape,source,n),"Reject a changed face");
    let changed=cad_mesh(shape,"a","Test","#123456");
    m_assert(!cg_error && !j_value(j_get(changed,"closed")),"Check changed winding even without face spans");
    return 0;
}
fn test_solid_hulls_and_clearance() {
    cad_begin();
    let box=cad_box(10,12,14);let tool=cad_box(1,2,3);
    solid_check(cad_hull(box),1680000000);
    solid_check(cad_hull_pair(tool,cad_move(tool,3,0,0)),24000000);
    solid_check(cad_minkowski_sum(box,tool),2618000000);
    solid_check(cad_minkowski_difference(box,tool),990000000);
    m_assert(!cg_count(cad_minkowski_difference(tool,box)) && !cg_error,"Oversize tool has no feasible position");
    // Rounding at every half-space cut used to leave a hole where three
    // oblique faces meet. The independent intersection is 44.8405115 mm³.
    let socket=cg_read_points(j_parse("[[10,-3,-5.11],[-7,5,-8],[7.3,-5.58,-7.83],[-10,4.3,-4.9],[2,6,-5],[9.18,5.8,-1.5],[6.1,-0.46,-6.154]]"));
    let pin=cg_read_points(j_parse("[[1,0,-0.4],[0,0,0],[-1,-0.1,0.8],[-1,0,0]]"));
    solid_check(cad_minkowski_difference(cad_hull_points(socket),cad_hull_points(pin)),44840512);
    solid_check(cad_clearance(box,250),1903125000);
    let notch=cad_union(cad_box(10,4,4),cad_box(4,10,4));
    solid_check(cad_hull(notch),328000000);
    solid_check(cad_clearance(notch,1000),648000000);
    solid_check(cad_clearance(notch,-1000),56000000);
    let hole=cad_subtract(cad_box(10,10,4),cad_move(cad_box(4,4,6),3,3,-1));
    solid_check(cad_clearance(hole,1000),840000000);
    solid_check(cad_clearance(hole,-1000),56000000);
    // A very shallow pyramid on a 30 x 30 x .02 mm slab. Its 4 nm rise
    // contributes exactly .0012 mm^3 despite nearly parallel face normals.
    let slab=cg_read_points(j_parse("[[0,0,0],[30,0,0],[30,30,0],[0,30,0],[0,0,0.02],[30,0,0.02],[30,30,0.02],[0,30,0.02],[15,15,0.020004],[30,30,0.02]]"));
    m_assert(solid_check(cad_hull_points(slab),18001200)==14,"Preserve shallow creases and ignore duplicate points");
    solid_batch_begin();
    let round=cad_hull(cad_sphere(25,48));
    m_assert(solid_check(round,0)>2000,"A dense convex cloud fits the default work budget");
    let plane=cg_read_points(j_parse("[[0,0,0],[1,0,0],[0,1,0],[1,1,0]]"));
    m_assert(!cad_hull_points(plane) && cg_error,"A planar cloud is not a solid");
    return 0;
}
fn test_solid_repair() {
    cad_begin();
    let points=j_parse("[[0,0,0],[6,0,0],[0,1,0],[0,0,1],[0,0,0]]");
    let tris=j_parse("[0,2,1,1,2,3,0,1,3,2,4,3,1,3,4,0,4,1]");
    let tetra=cad_repair(points,tris,0);
    m_assert(solid_check(tetra,1000000)==4,"Deduplicate cyclic repeats and weld coincident positions");
    m_assert(solid_check(cad_simplify(tetra,5000),1000000)==4,"A tetrahedron cannot contract");
    solid_check(cad_cleanup(tetra),1000000);
    cad_begin();
    m_assert(!cad_repair(points,j_parse("[0,1,2,1,2,3,1,3,0,2,3,5]"),0) && cg_error,"Reject out-of-range indices");
    cad_begin();
    m_assert(!cad_repair(points,j_parse("[0,2,1,1,2,3,0,1,3,0,1,3]"),0) && cg_error,"Do not cap an open mesh");
    cad_begin();
    let joined=j_parse("[[0,0,0],[6,0,0],[0,1,0],[0,0,1],[-6,0,0],[0,-1,0],[0,0,-1]]");
    let bow=j_parse("[0,2,1,1,2,3,0,1,3,2,0,3,0,4,5,4,6,5,0,6,4,5,6,0]");
    m_assert(!cad_repair(joined,bow,1) && cg_error,"Reject two shells sharing one vertex");
    return 0;
}
fn test_solid_vertex_cycles() {
    cad_begin();
    // Both tetrahedra pair every edge but their fans at vertex 0 are separate.
    let points=j_parse("[[0,0,0],[6,0,0],[0,1,0],[0,0,1],[-6,0,0],[0,-1,0],[0,0,-1]]");
    let bow=j_parse("[0,2,1,1,2,3,0,1,3,2,0,3,0,4,5,4,6,5,0,6,4,5,6,0]");
    let mesh=cm_read(points,bow);
    m_assert(!cm_graph(mesh,0) && cg_error && m_eq(cg_error,"Disconnected surface vertex fan"),
        "A graph must reject separate cycles before editing");
    cad_begin();
    store64(mesh,4);
    m_assert(cm_graph(mesh,0) && !cg_error,"Ignore vertices with no surviving triangles");
    let row=load64(mesh+16);let a=load64(row);let b=load64(row+8);let c=load64(row+16);
    ct_triangle(mesh,a,b,c);
    m_assert(!cm_graph(mesh,0) && cg_error,"A duplicate directed edge must not overwrite a neighbour");
    cad_begin();
    store64(mesh,4);store64(row,b);store64(row+8,a);
    m_assert(!cm_graph(mesh,0) && cg_error,"Reject a reversed triangle");
    cad_begin();
    mesh=cm_index(cad_box(3,4,5));let count=load64(mesh);
    store64(mesh,count-1);
    m_assert(!cm_graph(mesh,0) && cg_error,"An open chain must not pass as a vertex cycle");
    cad_begin();store64(mesh,count);cg_work_limit=count*4;
    m_assert(!cm_graph(mesh,0) && cg_error,"Charge for the incident triangles before returning a graph");
    cad_begin();cg_work_limit=count*7;
    m_assert(!cm_graph(mesh,0) && cg_error,"Charge for the overlap check after pairing");
    cad_begin();
    m_assert(cm_graph(mesh,0) && !cg_error,"A failed check leaves its input reusable");
    return 0;
}
fn test_solid_stl_cycles() {
    cad_begin();
    // At 4000 mm the last point rounds to the first in binary STL.
    // The second part uses both indices in one fan and shares the first
    // part's vertices, but needs a fresh cycle and interval check.
    let mesh=j_parse("{\"closed\":true,\"triangles\":8,\"vertices\":[[4000,0,0],[4002,0,0],[4000,1,0],[4000,0,1],[4000.0001,0,0]],\"parts\":[{\"triangles\":[0,2,1,1,2,3,0,1,3,2,0,3]},{\"triangles\":[4,2,1,1,2,3,0,1,3,2,0,3]}]}");
    m_assert(cg_stl_valid(mesh) && !cg_error,"Validate each quantized part independently");
    let work=cg_work;
    cad_begin();cg_work_limit=work-1;
    m_assert(!cg_stl_valid(mesh) && cg_error && cg_work>cg_work_limit,"Never accept a partially checked STL");
    cad_begin();
    let second=load64(load64(j_get(mesh,"parts")+16)+24);
    cg_j_set(second,"triangles",j_parse("[4,1,2,1,2,3,0,1,3,2,0,3]"));
    m_assert(!cg_stl_valid(mesh) && !cg_stl(mesh) && !cg_error,"Reject reversed winding in a later part");
    cg_j_set(second,"triangles",j_parse("[4,2,1,1,2,3,0,1,3,2,0,3,0,2,1]"));
    cg_j_int(mesh,"triangles",9);
    m_assert(!cg_stl_valid(mesh) && !cg_error,"Reject a third incident face after rounding");
    // At vertex 0 the first three neighbours form a cycle, but the
    // fourth starts an open chain. Report the unpaired edges first.
    let broken=j_parse("{\"triangles\":4,\"vertices\":[[0,0,0],[1,1,1],[2,4,8],[3,9,27],[4,16,64]],\"parts\":[{\"triangles\":[0,1,2,0,3,1,0,4,1,0,2,3]}]}");
    m_assert(!cg_stl_valid(broken) && !cg_error,"An open edge takes priority over a short cycle");
    let part=load64(j_get(broken,"parts")+16);
    m_assert(!cad_repair(j_get(broken,"vertices"),j_get(part,"triangles"),0)
        && cg_error && m_eq(cg_error,"Surface must have exactly two opposite triangles per edge"),
        "Repair keeps the unpaired edge diagnostic");
    return 0;
}
fn test_solid_vertex_index() {
    cad_begin();cg_vertex_index(16);
    // Both pairs admit a midpoint within 100 nm of either vertex. The
    // second pair spans the cell boundary at -2048 nm.
    let first=cg_weld(cg_v(0,0,0));cg_weld(cg_v(180,0,0));
    let seam=cg_weld(cg_v(-2138,0,0));cg_weld(cg_v(-1958,0,0));
    store64(first+40,123);let i=4;
    while i<129 {
        cg_weld(cg_v(i*1000000,-i*1000,i*5000));i=i+1;
    }
    m_assert(!cg_error && cg_count(cg_mesh_vertices)==129 && cg_mesh_bin_mask+1>=129,"Grow the index with unique vertices");
    m_assert(cg_weld(cg_v(90,0,0))==first && load64(first+40)==123,"Keep weld order and marks when rehashing");
    m_assert(cg_weld(cg_v(-2048,0,0))==seam,"Keep the earliest weld across a cell boundary");
    i=0;
    while i<129 {
        let p=cg_at(cg_mesh_vertices,i);
        m_assert(cg_weld(p)==p && cg_welded_index(p)==i,"Keep indexed vertex pointers and IDs");
        i=i+1;
    }
    m_assert(!cg_error && cg_count(cg_mesh_vertices)==129,"Lookups must not insert duplicates");
    return 0;
}
fn test_solid_index_budget() {
    cad_begin();cg_vertex_index(16);let i=0;
    while i<16 {cg_weld(cg_v(i*1000000,0,0));i=i+1;}
    let bins=cg_mesh_bins;let first=cg_at(cg_mesh_vertices,0);
    m_assert(cg_weld(cg_v(0,0,0))==first && cg_mesh_bins==bins,"A duplicate must not resize a full index");
    let next=cg_v(16000000,0,0);cg_vertex_limit=16;
    m_assert(!cg_weld(next) && cg_error && cg_mesh_bins==bins,"Respect the vertex limit before growing");
    cad_begin();
    cg_work_limit=cg_work+15;
    m_assert(!cg_weld(next) && cg_error,"Charge for the entire rehash");
    m_assert(cg_mesh_bins==bins && cg_mesh_bin_mask==15 && cg_count(cg_mesh_vertices)==16,"Reject growth before relinking");
    cad_begin();
    m_assert(cg_weld(cg_v(0,0,0))==first && cg_weld(next) && !cg_error,"Retry with the intact index");
    m_assert(cg_count(cg_mesh_vertices)==17 && cg_weld(next)==cg_at(cg_mesh_vertices,16),"Publish a vertex only after a successful insert");
    return 0;
}
fn test_solid_refine_budget() {
    solid_batch_begin();
    let points=j_parse("[[8,0,0],[0,8,0],[-8,0,0],[0,-8,0],[0,0,8],[0,0,-8]]");
    let tris=j_parse("[0,1,4,1,2,4,2,3,4,3,0,4,1,0,5,2,1,5,3,2,5,0,3,5]");
    let octahedron=cad_repair(points,tris,0);
    // Both limits allow the vertex cycles and geometric overlap checks
    // but leave no room for probing a second table to pair these edges.
    cg_work_limit=56500;
    let refined=cad_refine(octahedron,1);
    m_assert(!cg_error && cg_count(refined)==2048 && cg_count(cg_mesh_vertices)==1026,"Refine shared edges within the work budget");
    let mesh=cad_mesh(refined,"a","Octahedron","#123456");
    m_assert(!cg_error && j_value(j_get(mesh,"closed")) && j_integer(mesh,"triangles")==2048,"Refinement must stay closed");
    // The independently indexed float32 edges should also use the grid.
    cg_work_limit=cg_work+25000;
    let bytes=cg_stl(mesh);
    m_assert(!cg_error && bytes && load64(bytes+8)==84+50*2048,"Validate the refined STL within its own budget");
    return 0;
}
fn test_solid_unchanged_subdivision() {
    solid_batch_begin();
    // The longest diagonals are exactly 5 mm. Keep a long unchanged
    // prefix before introducing a split on the final component.
    let boxes=cg_array();let i=0;
    while i<11 {
        cg_join(boxes,cad_move(cad_box(3,4,3),i*8,0,0));i=i+1;
    }
    let mesh=rm_source(boxes);let n=load64(mesh);
    m_assert(!cg_error && n==132,"Expected eleven closed boxes");
    let start=cg_work;
    m_assert(rm_subdivide(mesh,5000000,0)==mesh && !cg_error,"Reuse triangles at the exact edge limit");
    let work=cg_work-start;
    m_assert(work>=n*3,"Charge for the edges of an unchanged mesh");
    let warp=rm_deformation(load64(mesh+32),1000,0,5000000);
    m_assert(rm_subdivide(mesh,0,warp)==mesh && !cg_error,"An unchanged CPU warp keeps the indexed triangles");

    solid_batch_begin();cg_work_limit=work-1;
    m_assert(!rm_subdivide(mesh,5000000,0) && cg_error,"Stop an unchanged pass at the work limit");
    cad_begin();cg_deadline=m_now()-1;
    m_assert(!rm_subdivide(mesh,5000000,0) && cg_error,"An unchanged pass must still check its deadline");

    solid_batch_begin();cg_join(boxes,cad_move(cad_box(4,4,3),88,0,0));
    mesh=rm_source(boxes);let split=rm_subdivide(mesh,5000000,0);
    m_assert(!cg_error && split!=mesh && load64(split)==n+16,"Split both long diagonals of the last box");
    let src=load64(mesh+16);let dst=load64(split+16);i=0;
    while i<n*24 {
        m_assert(load64(src+i)==load64(dst+i),"Preserve the order and vertices of preceding faces");
        i=i+8;
    }
    m_assert(solid_check(cm_finish(split,-1),444000000)==n+16,"Keep the refined components closed");
    solid_batch_begin();cg_triangle_limit=n+12;
    m_assert(!cad_refine(boxes,5) && cg_error,"A late split still respects the triangle limit");
    return 0;
}
fn test_solid_mapped_subdivision() {
    cad_begin();
    let mesh=rm_source(cad_box(3,4,3));let n=load64(mesh);let mid=cg_count(cg_mesh_vertices);
    // Simulate a mapped batch with exact chords except for the very last
    // directed edge. The first mid entries are the vertex targets.
    let warp=rm_deformation(load64(mesh+32),90000,0,1000);
    let mapped=cg_zero_words((mid+n*3)*3);store64(warp+40,mapped);
    let last=mapped+(mid+n*3-1)*24;
    store64(last,1000);
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==n,"Allow a right angle and exact chord tolerance");
    store64(last,1001);
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==n-1,"Check the closing edge of the final triangle");
    // Even when every mapped midpoint coincides with its chord, the
    // vertical span of a two-turn twist must be subdivided.
    store64(last,0);store64(warp+16,720000);
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==4 && !cg_error,"Only the four cap triangles precede the first turn");

    // Force the horizontal and vertical edges into the same CPU slot.
    // Only the horizontal edge has already passed in reverse.
    store64(warp+40,0);store64(warp+48,cg_zero_words(mid));
    let seen=cg_v(cg_zero_words(1),0,0);
    let a=cg_at(cg_mesh_vertices,0);let b=cg_at(cg_mesh_vertices,1);let c=cg_at(cg_mesh_vertices,4);
    m_assert(!rm_needs_split(b,a,0,warp,0,seen) && !rm_needs_split(a,b,0,warp,0,seen),"Reverse edge agrees");
    m_assert(rm_needs_split(a,c,0,warp,0,seen) && !cg_error,"An edge hash collision must not hide a split");
    return 0;
}
fn test_solid_mapped_angles() {
    cad_begin();
    let mesh=rm_source(cad_box(3,4,3));let n=load64(mesh);let mid=cg_count(cg_mesh_vertices);
    let warp=rm_deformation(load64(mesh+32),-90000,0,1000);
    let input=m_take(mid*24);let angles=rm_pack_vertices(warp,input,mid);let i=0;
    while i<mid {
        let p=cg_at(cg_mesh_vertices,i);
        m_assert(load64(angles+i*8)==rm_angle(warp,p) && !cg_distance2(input+i*24,p),"Pair each signed angle with its vertex");
        i=i+1;
    }
    let mapped=cg_zero_words((mid+n*3)*3);store64(warp+40,mapped);
    let actual=mapped+mid*24;let first=load64(load64(mesh+16));
    // Signed division rounds -3/2 toward zero. The first delta is exactly 1000.
    store64(mapped+load64(first+24)*24,-3);store64(actual,999);
    let work=cg_work;
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==n && cg_work-work==3*n,"Accept an exact negative right angle and signed midpoint");
    store64(actual,1000);
    m_assert(!rm_unchanged_prefix(mesh,0,warp,mid),"Split when the first chord is one nanometre over");
    store64(mapped+load64(first+24)*24,0);store64(actual,0);
    let last=actual+(n*3-1)*24;store64(last+8,600);store64(last+16,800);
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==n,"Use the full chord distance at equality");
    store64(last+16,801);
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==n-1,"Check the final mapped midpoint in all dimensions");
    store64(last+8,0);store64(last+16,0);
    store64(actual,4000000000);
    m_assert(!rm_unchanged_prefix(mesh,0,warp,mid),"Reject a large delta before squaring it");
    store64(warp+32,5000000000);
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==n,"Retain long-distance rounding for large tolerances");
    store64(actual,0);store64(warp+32,1000);
    m_assert(!rm_unchanged_prefix(mesh,1000,warp,mid),"A mapped batch still respects a length limit");
    store64(warp+16,-90001);angles=rm_pack_vertices(warp,input,mid);
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==4 && !cg_error,"A new batch replaces the angle cache");
    cad_begin();cg_work_limit=11;
    m_assert(rm_unchanged_prefix(mesh,0,warp,mid)==3 && cg_error,"Charge all mapped edges before testing a face");
    cad_begin();cg_work=255;cg_deadline=m_now()-1;
    m_assert(!rm_unchanged_prefix(mesh,0,warp,mid) && cg_error,"Mapped scans respect the deadline");
    cad_begin();
    store64(warp+16,1000);store64(warp+40,rm_batch(warp,mesh));
    m_assert(!load64(warp+40) && load64(warp+48) && load64(warp+112)!=angles,"CPU fallback stages fresh targets and angles");
    i=0;
    while i<mid {
        let p=cg_at(cg_mesh_vertices,i);
        m_assert(load64(load64(warp+112)+i*8)==rm_angle(warp,p) && !cg_distance2(rm_vertex_target(warp,i),rm_map(warp,p)),
            "CPU targets use the new signed angles");
        i=i+1;
    }
    return 0;
}
fn test_solid_rotation_cache() {
    cad_begin();
    let mesh=rm_source(cad_box(4,4,36));
    let warp=rm_deformation(load64(mesh+32),360000,0,1000);
    let expected=m_take(24);let i=0;
    // 0 and 257 millidegrees collide. Revisit zero after replacement,
    // then cover reversed angles and full turns with the same table.
    while i<8 {
        let z=0;if i%4==1 {z=25700;}else if i%4==3 {z=36000000;}
        if i==4 {store64(warp+16,-360000);}
        let p=cg_v(3000000,4000000,z);let result=rm_map(warp,p);
        rm_map_to(expected,p,2000000,2000000,0,36000000,load64(warp+16),0);
        m_assert(load64(result)==load64(expected) && load64(result+8)==load64(expected+8)
            && load64(result+16)==load64(expected+16),"Cached angles match the scalar warp");
        i=i+1;
    }
    return 0;
}
fn test_solid_deform() {
    solid_batch_begin();let beam=cad_box(30,8,4);
    let refined=cad_refine(beam,5);m_assert(solid_check(refined,960000000)>12,"Refine long edges");
    let i=0;
    while i<cg_count(refined) {
        let ring=load64(cg_at(refined,i));let j=0;
        while j<3 {
            m_assert(cg_distance(cg_at(ring,j),cg_at(ring,(j+1)%3))<=5000000,"Conforming edge exceeds the limit");
            j=j+1;
        }
        i=i+1;
    }
    m_assert(solid_check(cad_simplify(refined,1),960000000)==12,"Remove planar subdivision");
    let points=cad_surface_points(beam);let targets=cg_array();i=0;
    while i<cg_count(points) {
        let p=cg_at(points,i);
        cg_push(targets,cg_v(load64(p)+load64(p+16),load64(p+8),load64(p+16)));i=i+1;
    }
    solid_check(cad_warp(beam,targets),960000000);
    solid_check(cad_bend(beam,-90,100),0);
    let block=cad_box(12,6,24);
    let coarse=solid_check(cad_twist(block,90,100),0);
    let fine=solid_check(cad_twist(block,90,20),0);
    m_assert(fine>coarse && coarse>12,"Tighter chord error adds triangles");
    m_assert(!cad_warp(beam,cg_array()) && cg_error,"Reject incomplete vertex maps");
    cad_begin();cg_triangle_limit=32;
    m_assert(!cad_refine(beam,1) && cg_error,"Respect the face budget");
    return 0;
}
fn test_solid_fields() {
    solid_batch_begin();let field=cg_field(cg_v(0,0,0),cg_v(2000000,2000000,2000000),2,2,2);
    let z=0;
    while z<=2 {
        let y=0;
        while y<=2 {
            let x=0;
            while x<=2 {
                let v=1;if x==1 && y==1 && z==1 {v= -1;}
                m_assert(cg_field_set(field,x,y,z,v),"Set field sample");x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    solid_check(cad_isosurface(field,0),0);
    solid_check(cad_implicit_sphere(10,8),0);
    solid_batch_begin();solid_check(cad_gyroid(20,20,650,10),0);
    cad_begin();cg_field_set(field,0,0,0,-1);
    m_assert(!cad_isosurface(field,0) && cg_error,"Require exterior samples on the boundary");
    cad_begin();
    m_assert(!cad_isosurface(cg_field(cg_v(0,0,0),cg_v(2000000,2000000,2000000),2,2,2),0) && cg_error,"Reject missing samples");
    return 0;
}
fn test_solid_clipped_gyroid() {
    // Both ends of a grid edge can be outside a thin band.
    // These two cuts are only a quarter of a cell apart. Try all axes
    // and both orientations, including exact equality at the grid nodes.
    let axis=0;
    while axis<3 {
        solid_batch_begin();
        let field=cg_field(cg_v(0,0,0),cg_v(4000000,4000000,4000000),4,4,4);
        let i=0;
        while i<125 {
            let x=i%5;let y=i/5%5;let z=i/25;let u=x;
            if axis==1 {u=4-y;}else if axis==2 {u=z;}
            cg_field_set(field,x,y,z,(2*u-3)*100);i=i+1;
        }
        solid_check(im_band(field,25),4000000);
        solid_check(im_band(field,100),16000000);axis=axis+1;
    }
    solid_batch_begin();
    let sheet=cad_gyroid_clipped(20,20,150,8);
    m_assert(solid_check(sheet,0)==4224,"Thin sheet preserves both crossings");
    let bounds=cg_shape_bounds(sheet);let k=0;
    while k<24 {
        m_assert(!load64(bounds+k) && load64(bounds+24+k)==20000000,"Sheet meets the box planes");
        k=k+8;
    }
    solid_batch_begin();
    let row=j_parse("{\"field\":\"gyroid_clipped\",\"size\":[20,20,20],\"period\":20,\"band\":0.15,\"cells\":8}");
    let from_json=cg_implicit_node(row);
    m_assert(!cg_error && cg_count(from_json)==cg_count(sheet),"Clipped field from JSON");
    let a=load64(sheet+24);let b=load64(from_json+24);
    m_assert(load64(load64(a+16)+40)==load64(load64(b+16)+40),"Same volume from JSON");
    cad_begin();m_assert(!cad_gyroid_clipped(20,20,650,7) && cg_error,"Reject undersampled period");
    cad_begin();m_assert(!cad_gyroid_clipped(20,20,0,10) && cg_error,"Reject empty band");
    cad_begin();m_assert(!cad_gyroid_clipped(20,20,650,65) && cg_error,"Reject oversized grid");
    cad_begin();m_assert(!cg_gyroid_clipped(cg_v(10000000,21000000,10000000),20000000,650000,8)
        && cg_error,"Check sampling on every axis");
    return 0;
}
fn test_solid_document() {
    let source=j_parse("{\"units\":\"mm\",\"nodes\":[{\"id\":\"a\",\"type\":\"box\",\"size\":[10,12,14]},{\"id\":\"b\",\"type\":\"box\",\"size\":[1,2,3]},{\"id\":\"c\",\"type\":\"minkowski-sum\",\"a\":\"a\",\"b\":\"b\"},{\"id\":\"d\",\"type\":\"simplify\",\"source\":\"c\",\"tolerance\":0.001}],\"parts\":[{\"id\":\"part\",\"name\":\"Box\",\"node\":\"d\"}]}");
    solid_check_mesh(cg_mesh(source),2618000000);
    return 0;
}
// Triangulating a 64-sided cap gives its anchor more neighbours
// than fit in the initial trial buffer. The original source must
// survive a failed edit as well as a successful retry.
fn test_solid_large_fan() {
    solid_batch_begin();let source=cad_cylinder(20,30,64);
    let mark=m_mark();cg_work_limit=cg_work+1;
    m_assert(!cg_simplify(source,0) && cg_error,"Diagnose a low edit budget");
    m_assert(m_eq(cg_error,"Geometry work limit exceeded; reduce segments or split the design"),"Preserve the edit error");
    m_reset(mark);solid_batch_begin();
    let result=cg_simplify(source,0);
    m_assert(cg_count(result)==252 && !cg_error,"Preserve the vertices around a large convex fan");
    solid_check(result,0);solid_batch_begin();solid_check(source,0);
    return 0;
}
// Compare the precomputed hull cutoff with direct signed division at
// both sides of zero, including fractional remainders at the boundary.
// Both poles exceed the private neighbour table. Two disjoint
// rings meeting at the poles pair every edge but violate the link test.
fn test_solid_spilled_fans() {
    solid_batch_begin();cg_vertex_index(1024);
    let top=cg_weld(cg_v(0,0,10000000));let bottom=cg_weld(cg_v(0,0,-10000000));
    let i=0;
    while i<257 {
        let angle=i*360000/257;
        cg_weld(cg_v(cg_cos(angle)/100,cg_sin(angle)/100,0));i=i+1;
    }
    m_assert(cg_count(cg_mesh_vertices)==259,"Distinct ring vertices");
    let split=0;
    while split<2 {
        let mesh=ct_mesh(514,0);i=0;
        while i<257 {
            let j=(i+1)%257;
            if split && i==126 {j=0;}
            if split && i==256 {j=127;}
            let a=cg_at(cg_mesh_vertices,i+2);let b=cg_at(cg_mesh_vertices,j+2);
            ct_triangle(mesh,top,a,b);ct_triangle(mesh,bottom,b,a);i=i+1;
        }
        m_assert(cm_paired(mesh)==!split && !cg_error,"A large link must still be a single cycle");
        split=split+1;
    }
    return 0;
}
fn test_solid_hull_cutoffs() {
    cad_begin();let i=0;
    while i<9 {
        let d=i+96;if !i {d= -5000000000;}if i==8 {d=5000000000;}
        let f=hg_facet(cg_v(0,0,d),cg_v(1000000,0,d),cg_v(0,1000000,d),0);
        let limit=load64(f+144);let x=limit-2;
        while x<=limit+2 {
            m_assert((x>=limit)==(x/1000000000-d>= -100),"Truncation at the hull tolerance");
            x=x+1;
        }
        i=i+1;
    }
    return 0;
}
fn main() {
    test_solid_hull_cutoffs();
    test_solid_large_fan();test_solid_spilled_fans();
    test_solid_deadline();test_solid_face_order();test_solid_orientation();test_solid_snapshot();
    test_solid_boolean();test_solid_indexed_surfaces();test_solid_hulls_and_clearance();test_solid_repair();
    test_solid_vertex_cycles();test_solid_stl_cycles();test_solid_vertex_index();test_solid_index_budget();test_solid_refine_budget();
    test_solid_unchanged_subdivision();test_solid_mapped_subdivision();test_solid_mapped_angles();test_solid_rotation_cache();
    test_solid_deform();test_solid_fields();test_solid_clipped_gyroid();test_solid_document();
    return 0;
}
