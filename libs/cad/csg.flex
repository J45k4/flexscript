// Polygon BSP CSG over tessellated solids, with explicit work/depth limits.
import "primitives.flex";
global cg_exchange_facets=0;
fn cg_tree() {
    let node=m_take(32);
    store64(node,0);
    store64(node+8,cg_array());
    store64(node+16,0);
    store64(node+24,0);
    return node;
}
// Split coordinates are integer nanometres. A span over the entire 10 m
// working range can overflow a signed 64-bit product.
fn cg_lerp_nm(a,b,da,den) {
    let span=b-a;
    if !span {return a;}
    if cg_exchange_facets && cg_abs(span)<=3000000000 && cg_abs(da)<=3000000000 {return a+span*da/den;}
    // Both faces sharing this edge must round to the same point, even when
    // they traverse it in opposite directions or land on a half nanometre.
    if span<0 {a=b;span= -span;da=den-da;}
    if span<=3000000000 && cg_abs(da)<=3000000000 {return a+(span*da+den/2)/den;}
    return a+f64_to_i64_round(f64_div(f64_mul(f64_from_i64(span),f64_from_i64(da)),f64_from_i64(den)));
}
fn cg_crossing_point(a,b,da,db) {
    let den=da-db;
    return cg_v(cg_lerp_nm(load64(a),load64(b),da,den),
        cg_lerp_nm(load64(a+8),load64(b+8),da,den),
        cg_lerp_nm(load64(a+16),load64(b+16),da,den));
}
// Classify in nm, but keep six extra places for the intersection ratio.
// Rounding both distances before interpolating an oblique cut can move a
// common face across a mating surface. An authored offset plane without
// a ring and the legacy exchange path retain their original distances.
fn cg_plane_weight(n,p) {
    return (load64(n)*load64(p)+load64(n+8)*load64(p+8)+load64(n+16)*load64(p+16))/1000;
}
// A clipped vertex ring retains an original point on its generating
// plane. A rounded endpoint of the clip is only an approximation to it.
fn cg_plane_anchor(ring) {
    if load64(ring+24) {return load64(ring+24);}
    return cg_at(ring,0);
}
fn cg_plane_crossing(plane,a,b,da,db) {
    let n=load64(plane+8);let ring=load64(plane);
    let oblique=(load64(n) && (load64(n+8) || load64(n+16))) || (load64(n+8) && load64(n+16));
    if !cg_exchange_facets && oblique && cg_count(ring) {
        let origin=cg_plane_weight(n,cg_plane_anchor(ring));
        let u=cg_plane_weight(n,a)-origin;let v=cg_plane_weight(n,b)-origin;
        if (da>0 && u>0 && v<0) || (da<0 && u<0 && v>0) {return cg_crossing_point(a,b,u,v);}
    }
    return cg_crossing_point(a,b,da,db);
}
fn cg_split(plane,poly,coplanar_front,coplanar_back,front,back) {
    if !cg_step() {
        return 0;
    }
    let normal=load64(plane+8);
    let vertices=load64(poly);
    // A polygon defines its own splitter plane. Integer plane normalization can
    // move a nearly degenerate vertex a few nm off that plane; re-splitting the
    // defining polygon then makes no progress and can exhaust the depth limit.
    if vertices==load64(plane) {
        if cg_dot(normal,load64(poly+8))>0 {cg_push_face(coplanar_front,poly);}
        else {cg_push_face(coplanar_back,poly);}
        return 0;
    }
    let count=cg_count(vertices);let points=load64(vertices+16);
    let nx=load64(normal);let ny=load64(normal+8);let nz=load64(normal+16);let offset=load64(plane+16);
    let type=0;let i=0;
    if !cg_charge(count) {return 0;}
    while i<count {
        let point=load64(points+i*8);
        let d=(nx*load64(point)+ny*load64(point+8)+nz*load64(point+16))/1000000000-offset;
        if d>2 {type=type|1;}
        else if d< -2 {type=type|2;}
        i=i+1;
    }
    if cg_error {return 0;}
    if type==0 {
        if cg_dot(normal,load64(poly+8))>0 {
            cg_push_face(coplanar_front,poly);
        }
        else {
            cg_push_face(coplanar_back,poly);
        }
    }
    else if type==1 {
        cg_push_face(front,poly);
    }
    else if type==2 {
        cg_push_face(back,poly);
    }
    else {
        // Only polygons crossing the plane need per-edge distances. Each end
        // from the previous edge becomes the start of the next one.
        let f=cg_reserve(count+1);let b=cg_reserve(count+1);
        let a=load64(points);let da=(nx*load64(a)+ny*load64(a+8)+nz*load64(a+16))/1000000000-offset;
        i=0;
        while i<count && !cg_error {
            let z=load64(points+((i+1)%count)*8);let db=(nx*load64(z)+ny*load64(z+8)+nz*load64(z+16))/1000000000-offset;
            if da>= -2 {cg_push(f,a);}
            if da<=2 {cg_push(b,a);}
            if (da>2 && db< -2) || (da< -2 && db>2) {
                let v=cg_plane_crossing(plane,a,z,da,db);
                cg_push(f,v);
                cg_push(b,v);
            }
            a=z;da=db;i=i+1;
        }
        // Preserve the generating plane. Rounding intersection coordinates
        // to nm must not tilt the plane of a narrow fragment.
        let anchor=cg_plane_anchor(vertices);store64(f+24,anchor);store64(b+24,anchor);
        if load64(f)>=3 {cg_push_face(front,cg_v(f,load64(poly+8),load64(poly+16)));}
        if load64(b)>=3 {cg_push_face(back,cg_v(b,load64(poly+8),load64(poly+16)));}
    }
    return 0;
}
fn cg_build(node,polys,depth) {
    if cg_error || !cg_count(polys) {
        return 0;
    }
    if depth>512 {
        return cg_fail("CSG tree is too deep; reduce sphere/cylinder segments");
    }
    if !load64(node) {
        let first=cg_at(polys,0);
        let plane=m_take(24);
        store64(plane,load64(first));
        store64(plane+8,load64(first+8));
        store64(plane+16,load64(first+16));
        store64(node,plane);
    }
    let front=cg_array();
    let back=cg_array();
    let i=0;
    while i<cg_count(polys) && !cg_error {
        cg_split(load64(node),cg_at(polys,i),load64(node+8),load64(node+8),front,back);
        i=i+1;
    }
    if cg_count(front) {
        if !load64(node+16) {
            store64(node+16,cg_tree());
        }
        cg_build(load64(node+16),front,depth+1);
    }
    if cg_count(back) {
        if !load64(node+24) {
            store64(node+24,cg_tree());
        }
        cg_build(load64(node+24),back,depth+1);
    }
    return 0;
}
fn cg_clip(node,polys,depth) {
    if cg_error || !node || !load64(node) || !cg_count(polys) {
        return polys;
    }
    if depth>512 {
        cg_fail("CSG clipping depth exceeded");
        return cg_array();
    }
    let front=cg_array();
    let back=cg_array();
    let i=0;
    while i<cg_count(polys) && !cg_error {
        cg_split(load64(node),cg_at(polys,i),front,back,front,back);
        i=i+1;
    }
    if load64(node+16) {
        front=cg_clip(load64(node+16),front,depth+1);
    }
    if load64(node+24) {
        back=cg_clip(load64(node+24),back,depth+1);
    }
    else {
        back=cg_array();
    }
    return cg_join_faces(front,back);
}
fn cg_clip_to(node,other) {
    if !node || cg_error {
        return 0;
    }
    store64(node+8,cg_clip(other,load64(node+8),0));
    cg_clip_to(load64(node+16),other);
    cg_clip_to(load64(node+24),other);
    return 0;
}
fn cg_invert(node) {
    if !node || cg_error {
        return 0;
    }
    let polys=load64(node+8);
    let i=0;
    while i<cg_count(polys) {
        cg_flip(cg_at(polys,i));
        i=i+1;
    }
    if load64(node) {
        let p=m_take(24);
        let old=load64(node);
        store64(p,load64(old));
        let n=load64(old+8);
        store64(p+8,cg_v(-load64(n),-load64(n+8),-load64(n+16)));
        store64(p+16,-load64(old+16));
        store64(node,p);
    }
    cg_invert(load64(node+16));
    cg_invert(load64(node+24));
    let front=load64(node+16);
    store64(node+16,load64(node+24));
    store64(node+24,front);
    return 0;
}
fn cg_collect(node,out) {
    if !node || cg_error {
        return out;
    }
    cg_join_faces(out,load64(node+8));
    cg_collect(load64(node+16),out);
    cg_collect(load64(node+24),out);
    return out;
}
fn cg_tree_from(polys) {
    let tree=cg_tree();cg_build(tree,cg_copy(polys),0);return tree;
}
fn cg_tree_copy(tree) {
    if !tree || !cg_step() {return 0;}
    let out=m_take(32);
    store64(out,load64(tree));
    store64(out+8,cg_copy(load64(tree+8)));
    store64(out+16,cg_tree_copy(load64(tree+16)));
    store64(out+24,cg_tree_copy(load64(tree+24)));
    return out;
}
fn cg_intersect_trees(left,right) {
    cg_invert(left);
    cg_clip_to(right,left);
    cg_invert(right);
    cg_clip_to(left,right);
    cg_clip_to(right,left);
    cg_build(left,cg_collect(right,cg_array()),0);
    cg_invert(left);
    return cg_collect(left,cg_array());
}
// Axis-aligned extent of a nonempty polygon soup, in nanometres. A strictly
// separated tool must never split the operand along its infinite BSP planes.
fn cg_shape_bounds(shape) {
    let box=m_take(48);let k=0;
    while k<24 {store64(box+k,5000000001);store64(box+24+k,-5000000001);k=k+8;}
    let i=0;
    while i<cg_count(shape) && !cg_error {
        let verts=load64(cg_at(shape,i));let points=load64(verts+16);
        let n=load64(verts);let j=0;if !cg_charge(n) {return box;}
        while j<n {
            let v=load64(points+j*8);let x=load64(v);let y=load64(v+8);let z=load64(v+16);
            if x<load64(box) {store64(box,x);}
            if y<load64(box+8) {store64(box+8,y);}
            if z<load64(box+16) {store64(box+16,z);}
            if x>load64(box+24) {store64(box+24,x);}
            if y>load64(box+32) {store64(box+32,y);}
            if z>load64(box+40) {store64(box+40,z);}
            j=j+1;
        }
        i=i+1;
    }
    return box;
}
fn cg_separate_bounds(a,b) {
    let k=0;
    while k<24 {
        if load64(a+24+k)<load64(b+k) || load64(b+24+k)<load64(a+k) {return 1;}
        k=k+8;
    }
    return 0;
}
// A cutter can hit one side of a part while its splitter planes pass
// through the opposite side. Partition whole faces before clipping. Use
// the BSP as a classifier only: collecting its own polygons would introduce
// splits from the part's *own* planes on every subsequent subtraction.
fn cg_face_outside(verts,box) {
    let mask=63;let i=0;let points=load64(verts+16);
    while i<load64(verts) && mask {
        let v=load64(points+i*8);let sides=0;
        let x=load64(v);let y=load64(v+8);let z=load64(v+16);
        if x<load64(box)-1000 {sides=sides|1;}
        if y<load64(box+8)-1000 {sides=sides|2;}
        if z<load64(box+16)-1000 {sides=sides|4;}
        if x>load64(box+24)+1000 {sides=sides|8;}
        if y>load64(box+32)+1000 {sides=sides|16;}
        if z>load64(box+40)+1000 {sides=sides|32;}
        mask=mask&sides;i=i+1;
    }
    return mask;
}
fn cg_flip_all(faces) {
    let i=0;
    while i<cg_count(faces) && !cg_error {cg_flip(cg_at(faces,i));i=i+1;}
    return faces;
}
// Limit the classifier, never the returned faces, to the other operand's
// extent. Inside this convex cell the clipped boundary partitions exactly
// the same space as the original solid. Padding keeps coincident contact
// planes strictly inside the cell. Keep the original supporting plane.
fn cg_clip_cell(face,box) {
    let ring=load64(face);let plane=0;
    while plane<6 && !cg_error {
        let k=(plane%3)*8;let sign=1;
        if plane>=3 {sign= -1;}
        let offset=load64(box+plane*8)*sign-1000;
        let points=load64(ring+16);let n=load64(ring);let i=0;
        while i<n && load64(load64(points+8*i)+k)*sign>=offset {i=i+1;}
        if i<n {
            let clipped=cg_array();
            let a=load64(points+(n-1)*8);let da=load64(a+k)*sign-offset;
            i=0;
            while i<n && !cg_error {
                let b=load64(points+i*8);let db=load64(b+k)*sign-offset;
                if (da<0 && db>0) || (da>0 && db<0) {
                    cg_push(clipped,cg_crossing_point(a,b,da,db));
                }
                if db>=0 {cg_push(clipped,b);}
                a=b;da=db;i=i+1;
            }
            if cg_count(clipped)<3 {return 0;}
            ring=clipped;
        }
        plane=plane+1;
    }
    if ring!=load64(face) {store64(ring+24,cg_plane_anchor(load64(face)));}
    return cg_v(ring,load64(face+8),load64(face+16));
}
// A read-only BSP needs just one plane and two children per node. The
// collision evaluator above still retains its editable, complete trees.
fn cg_classifier(polys,depth) {
    if !cg_count(polys) || cg_error {return 0;}
    if depth>512 {return cg_fail("CSG tree is too deep; reduce sphere/cylinder segments");}
    let plane=cg_at(polys,0);let front=cg_array();let back=cg_array();
    let on=cg_array();let i=1;
    while i<load64(polys) && !cg_error {
        cg_split(plane,cg_at(polys,i),on,on,front,back);i=i+1;
    }
    let left=cg_classifier(front,depth+1);
    let right=cg_classifier(back,depth+1);
    return cg_v(plane,left,right);
}
// Keep the requested side of each boundary. Aligned and opposite faces
// follow different children. For the second operand (side=0), keep a
// coplanar patch only when both sides agree, so common walls appear once.
fn cg_classify(node,polys,inside,side,out) {
    if !cg_count(polys) || cg_error {return 0;}
    let front=cg_array();let back=cg_array();let on=0;
    let aligned=front;let opposed=back;
    if side<0 {aligned=back;opposed=front;}
    if !side {on=cg_array();aligned=on;opposed=on;}
    let i=0;
    while i<load64(polys) && !cg_error {
        cg_split(load64(node),cg_at(polys,i),aligned,opposed,front,back);
        i=i+1;
    }
    let left=load64(node+8);let right=load64(node+16);
    if cg_count(on) && left && right {
        let clipped=cg_array();cg_classify(left,on,inside,0,clipped);
        cg_join_faces(back,clipped);
    }else if cg_count(on) {
        if !left && !inside {cg_join_faces(back,on);}
        else if !right && inside {cg_join_faces(front,on);}
    }
    if left {cg_classify(left,front,inside,side,out);}
    else if !inside {cg_join_faces(out,front);}
    if right {cg_classify(right,back,inside,side,out);}
    else if inside {cg_join_faces(out,back);}
    return 0;
}
fn cg_classify_tree(shape,candidates,box) {
    if cg_count(candidates)==cg_count(shape) {return cg_classifier(shape,0);}
    let local=cg_array();let i=0;
    while i<cg_count(candidates) && !cg_error {
        cg_push_face(local,cg_clip_cell(cg_at(candidates,i),box));i=i+1;
    }
    // A region entirely inside or outside the solid has no local boundary.
    // The full tree disambiguates those two cases.
    if !cg_count(local) {return cg_classifier(shape,0);}
    return cg_classifier(local,0);
}
fn cg_partition_faces(shape,box,near,kept) {
    let i=0;
    while i<cg_count(shape) && !cg_error {
        let face=cg_at(shape,i);
        if !cg_face_outside(load64(face),box) {cg_push_face(near,face);}
        else if kept {cg_push_face(kept,face);}
        i=i+1;
    }
}
// Legacy AP214 preserves the original BSP face ordering and subdivision.
// Keep that serialization contract local to the v1 STEP exporter. Both
// paths still share the plane predicates, clipping and topology checks.
fn cg_exchange_boolean(a,b,operation) {
    let left=cg_tree_from(a);
    let right=cg_tree_from(b);
    if m_eq(operation,"union") {
        cg_clip_to(left,right);
        cg_clip_to(right,left);
        cg_invert(right);
        cg_clip_to(right,left);
        cg_invert(right);
        cg_build(left,cg_collect(right,cg_array()),0);
    }
    else if m_eq(operation,"subtract") {
        cg_invert(left);
        cg_clip_to(left,right);
        cg_clip_to(right,left);
        cg_invert(right);
        cg_clip_to(right,left);
        cg_invert(right);
        cg_build(left,cg_collect(right,cg_array()),0);
        cg_invert(left);
    }
    else {return cg_intersect_trees(left,right);}
    return cg_collect(left,cg_array());
}
// A classifier owns its temporary clipping polygons. The retained faces
// come entirely from the other operand, using only the signed distances
// to the classifier's planes. Recycle the tree as soon as the pass ends.
fn cg_classify_operand(shape,candidates,box,source,inside,side,out) {
    let arena=m_state();m_fresh();
    let node=cg_classify_tree(shape,candidates,box);
    let temporary=m_state();m_restore(arena);
    if node {cg_classify(node,source,inside,side,out);}
    m_free_state(temporary);
    return 0;
}
fn cg_boolean(a,b,operation) {
    let add=m_eq(operation,"union");let cut=m_eq(operation,"subtract");
    if !cg_count(a) {
        if add {return cg_copy(b);}
        return cg_array();
    }
    if !cg_count(b) {
        if !add && !cut {return cg_array();}
        return cg_copy(a);
    }
    if cg_exchange_facets {return cg_exchange_boolean(a,b,operation);}
    let box_a=cg_shape_bounds(a);let box_b=cg_shape_bounds(b);
    if cg_error {return cg_array();}
    if cg_separate_bounds(box_a,box_b) {
        if add {return cg_join_faces(cg_copy(a),cg_copy(b));}
        if cut {return cg_copy(a);}
        return cg_array();
    }
    let near=cg_array();let tools=cg_array();let out=cg_array();
    let keep_a=0;let keep_b=0;
    if add || cut {keep_a=out;}
    if add {keep_b=out;}
    cg_partition_faces(a,box_b,near,keep_a);
    cg_partition_faces(b,box_a,tools,keep_b);
    if cg_count(near) && !cg_error {
        let side=1;if !add {side= -1;}
        cg_classify_operand(b,tools,box_a,near,!add && !cut,side,out);
    }
    if cg_count(tools) && !cg_error {
        let walls=cg_array();
        cg_classify_operand(a,near,box_b,tools,!add,0,walls);
        if cut {walls=cg_flip_all(cg_copy(walls));}
        cg_join_faces(out,walls);
    }
    return out;
}
