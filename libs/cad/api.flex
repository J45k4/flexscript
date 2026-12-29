// Convenient imperative CAD API. Public dimensions and angles use integer mm/deg.
// Use cg_number(j_new(6,"1.25")) with cg_* when sub-mm values are needed.
import "mesh.flex";
import "mesh-input.flex";
fn cad_begin() {
    return cg_begin();
}
fn cad_begin_with_budget(name) {cg_begin();return cg_mesh_budget(name,0);}
fn cad_bezier_patch(config) {return cg_bezier_patch(config);}
fn cad_perforated_plate(config) {return cg_perforated_plate(config);}
fn cad_indexed_mesh(vertices,triangles) {
    let node=j_object();j_add(node,"vertices",cg_json_copy(vertices));j_add(node,"triangles",cg_json_copy(triangles));
    return cf_solid(node);
}
fn cad_coordinate(value) {
    if value< -5000 || value>5000 {
        cg_fail("CAD coordinates must be within +/-5000");
        return 0;
    }
    return value*1000000;
}
fn cad_box(x,y,z) {
    return cg_box(cg_v(cad_coordinate(x),cad_coordinate(y),cad_coordinate(z)));
}
fn cad_cylinder(radius,height,segments) {
    if segments<12 || segments>64 || segments%2 {
        cg_fail("Use an even segment count from 12 to 64");
        return cg_array();
    }
    return cg_cylinder(cad_coordinate(radius),cad_coordinate(height),segments);
}
fn cad_sphere(radius,segments) {
    if segments<12 || segments>64 || segments%2 {
        cg_fail("Use an even segment count from 12 to 64");
        return cg_array();
    }
    return cg_sphere(cad_coordinate(radius),segments);
}
fn cad_move(shape,x,y,z) {
    return cg_transform(shape,cg_v(cad_coordinate(x),cad_coordinate(y),cad_coordinate(z)),cg_v(0,0,0));
}
fn cad_rotate(shape,x,y,z) {
    return cg_transform(shape,cg_v(0,0,0),cg_v(cad_coordinate(x),cad_coordinate(y),cad_coordinate(z)));
}
fn cad_union(a,b) {
    return cg_boolean(a,b,"union");
}
fn cad_subtract(a,b) {
    return cg_boolean(a,b,"subtract");
}
fn cad_intersect(a,b) {
    return cg_boolean(a,b,"intersect");
}
fn cad_part(parts,shape,id,name,color) {
    let part=m_take(32);
    store64(part,id);
    store64(part+8,name);
    store64(part+16,color);
    store64(part+24,shape);
    cg_push(parts,part);
    return part;
}
fn cad_mesh(shape,id,name,color) {
    let parts=cg_array();
    cad_part(parts,shape,id,name,color);
    return cg_tessellate(parts);
}

// Surface tools. Dimensions are integer mm. Fine tolerances and signed
// clearances are in micrometres, angles in degrees. Point arrays use cg_v
// coordinates in nm to preserve sub-mm detail across a custom warp.
fn cad_hull(shape) {return cg_hull(shape);}
fn cad_hull_points(points) {return cg_hull_points(points);}
fn cad_hull_pair(a,b) {return cg_tool_combine("hull-pair",a,b);}
fn cad_minkowski_sum(a,b) {return cg_minkowski_sum(a,b);}
fn cad_minkowski_difference(a,b) {return cg_minkowski_difference(a,b);}
fn cad_um(value) {
    if value< -5000000 || value>5000000 {return cg_fail("Distance exceeds 5000 mm");}
    return value*1000;
}
fn cad_clearance(shape,margin_um) {return cg_clearance(shape,cad_um(margin_um));}
fn cad_cleanup(shape) {return cg_cleanup(shape);}
fn cad_simplify(shape,tolerance_um) {return cg_simplify(shape,cad_um(tolerance_um));}
fn cad_repair(vertices,indices,tolerance_um) {return cg_repair(vertices,indices,cad_um(tolerance_um));}
fn cad_repair_indexed(text,tolerance_um) {return cm_read_indexed(text,cad_um(tolerance_um));}
fn cad_refine(shape,edge_mm) {return cg_refine(shape,cad_coordinate(edge_mm));}
fn cad_surface_points(shape) {return cg_surface_points(shape);}
fn cad_warp(shape,targets) {return cg_warp(shape,targets);}
fn cad_twist(shape,degrees,chord_um) {return cg_twist(shape,cad_coordinate(degrees)/1000,cad_um(chord_um));}
fn cad_bend(shape,degrees,chord_um) {return cg_bend(shape,cad_coordinate(degrees)/1000,cad_um(chord_um));}
fn cad_implicit_sphere(radius,cells) {return cg_implicit_sphere(cg_v(0,0,0),cad_coordinate(radius),cells);}
fn cad_gyroid(size,period,band_thousandths,cells) {
    let length=cad_coordinate(size);let pitch=cad_coordinate(period);
    if band_thousandths<=0 || band_thousandths>=1500 {return cg_fail("Gyroid band must be 1 to 1499 thousandths");}
    return cg_gyroid(cg_v(length,length,length),pitch,band_thousandths*1000,cells);
}
fn cad_gyroid_clipped(size,period,band_thousandths,cells) {
    let length=cad_coordinate(size);let pitch=cad_coordinate(period);
    if band_thousandths<=0 || band_thousandths>=1500 {return cg_fail("Gyroid band must be 1 to 1499 thousandths");}
    return cg_gyroid_clipped(cg_v(length,length,length),pitch,band_thousandths*1000,cells);
}
fn cad_isosurface(field,level) {return cg_isosurface(field,level);}
