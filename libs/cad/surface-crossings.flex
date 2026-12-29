import "surface-curves.flex";

// Each face stores its bounding box and its three inward edge half-planes.
// Shared edges and vertices are allowed. Overlap in a face interior is not.
fn ct_contact_face_info(poly) {
    let info=m_take(104);store64(info,poly);let verts=load64(poly);let j=0;
    while j<3 {
        let p=cg_at(verts,j);let q=cg_at(verts,(j+1)%3);let k=0;
        while k<24 {
            let x=load64(p+k);
            if !j || x<load64(info+8+k) {store64(info+8+k,x);}
            if !j || x>load64(info+32+k) {store64(info+32+k,x);}
            k=k+8;
        }
        let inward=cg_normal(cg_cross(load64(poly+8),cg_sub(q,p)));
        if !inward {return cg_fail("Degenerate surface facet");}
        store64(info+56+j*16,inward);store64(info+64+j*16,cg_dot(inward,p));j=j+1;
    }
    return info;
}
fn ct_contact_inside(face,point,tolerance) {
    let i=0;while i<3 {
        if cg_dot(load64(face+56+i*16),point)-load64(face+64+i*16)<tolerance {return 0;}
        i=i+1;
    }
    return 1;
}
fn ct_contact_separated(face,vertices) {
    let i=0;
    while i<3 {
        let plane=face+56+i*16;let j=0;
        while j<3 && cg_dot(load64(plane),cg_at(vertices,j))-load64(plane+8)<=4 {j=j+1;}
        if j==3 {return 1;}i=i+1;
    }
    return 0;
}
fn ct_contact_face_crosses(face,other) {
    let poly=load64(face);let verts=load64(load64(other));let normal=load64(poly+8);let offset=load64(poly+16);
    let pos=0;let neg=0;let i=0;
    while i<3 {
        let a=cg_at(verts,i);let b=cg_at(verts,(i+1)%3);
        let da=cg_dot(normal,a)-offset;let db=cg_dot(normal,b)-offset;
        if da>4 {pos=1;}else if da< -4 {neg=1;}else if ct_contact_inside(face,a,5) {return 1;}
        if (da>4 && db< -4) || (da< -4 && db>4) {
            let t=f64_to_i64_round(f64_mul(f64_div(f64_from_i64(da),f64_from_i64(da-db)),f64_from_i64(1000000000)));let hit=cg_v(0,0,0);let k=0;
            while k<24 {store64(hit+k,cl_mix_coord(load64(a+k),load64(b+k),t,1000000000));k=k+8;}
            let corners=load64(poly);let j=0;
            while j<3 && cg_distance2(hit,cg_at(corners,j))>64 {j=j+1;}
            if j==3 && ct_contact_inside(face,hit,-3) {return 1;}
        }
        i=i+1;
    }
    if !pos && !neg {
        return !ct_contact_separated(face,verts) && !ct_contact_separated(other,load64(poly));
    }
    return 0;
}

// Hierarchy over bounding boxes, using an in-place array of face pointers.
// Bound the split imbalance even for a cluster plus one distant outlier.
fn ct_contact_tree(lo,hi) {
    let count=(hi-lo)/8;if count<1 || !cg_charge(count) {return 0;}
    let node=m_take(80);store64(node,lo);store64(node+56,hi);store64(node+64,0);store64(node+72,0);
    let at=lo;let k=0;
    while at<hi {
        let f=load64(at);k=8;
        while k<32 {
            if at==lo || load64(f+k)<load64(node+k) {store64(node+k,load64(f+k));}
            if at==lo || load64(f+k+24)>load64(node+k+24) {store64(node+k+24,load64(f+k+24));}
            k=k+8;
        }
        at=at+8;
    }
    if count<=6 {return node;}
    let axis=8;k=16;
    while k<32 {
        if load64(node+k+24)-load64(node+k)>load64(node+axis+24)-load64(node+axis) {axis=k;}
        k=k+8;
    }
    let pivot=load64(node+axis)+load64(node+axis+24);let mid=lo;at=lo;
    while at<hi {
        let f=load64(at);
        if load64(f+axis)+load64(f+axis+24)<pivot {
            store64(at,load64(mid));store64(mid,f);mid=mid+8;
        }
        at=at+8;
    }
    if mid-lo<count || hi-mid<count {mid=lo+(count/2)*8;}
    let left=ct_contact_tree(lo,mid);if !left {return 0;}
    let right=ct_contact_tree(mid,hi);if !right {return 0;}
    store64(node+64,left);store64(node+72,right);return node;
}
fn ct_contact_near(a,b) {
    let k=8;
    while k<32 {
        if load64(a+k)>load64(b+k+24)+4 || load64(b+k)>load64(a+k+24)+4 {return 0;}
        k=k+8;
    }
    return 1;
}
fn ct_contact_pairs(a,b,diagnostic) {
    if !cg_step() {return 0;}
    if !ct_contact_near(a,b) {return 1;}
    let left=load64(a+64);let right=load64(a+72);
    if a==b && left {
        return ct_contact_pairs(left,left,diagnostic) && ct_contact_pairs(right,right,diagnostic)
            && ct_contact_pairs(left,right,diagnostic);
    }
    if left && (!load64(b+64) || load64(a+56)-load64(a)>=load64(b+56)-load64(b)) {
        return ct_contact_pairs(left,b,diagnostic) && ct_contact_pairs(right,b,diagnostic);
    }
    if load64(b+64) {
        return ct_contact_pairs(a,load64(b+64),diagnostic) && ct_contact_pairs(a,load64(b+72),diagnostic);
    }
    let i=load64(a);
    while i<load64(a+56) {
        let j=load64(b);if a==b {j=i+8;}
        if !cg_charge((load64(b+56)-j)/8) {return 0;}
        let f=load64(i);
        while j<load64(b+56) {
            let g=load64(j);
            if ct_contact_near(f,g) && (ct_contact_face_crosses(f,g) || ct_contact_face_crosses(g,f)) {
                return cg_fail(diagnostic);
            }
            j=j+8;
        }
        i=i+8;
    }
    return 1;
}
fn ct_check_crossings(shape,diagnostic) {
    let n=cg_count(shape);if n<4 {return cg_fail("Expected a closed triangulated surface");}
    let saved=m_state();let faces=m_take(8*n);let i=0;
    while i<n && cg_step() {
        let f=cg_at(shape,i);
        if cg_count(load64(f))!=3 {return cg_fail("Expected triangular surface facets");}
        let info=ct_contact_face_info(f);if !info {return 0;}
        store64(faces+8*i,info);i=i+1;
    }
    let tree=ct_contact_tree(faces,faces+8*n);
    if !tree || !ct_contact_pairs(tree,tree,diagnostic) {return 0;}
    cg_release(saved);return 1;
}
