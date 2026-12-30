// Section order follows the feature history. Each closed profile supplies
// its outer contour and the same number of ordered, continuous hole loops.
import "project-revolve.flex";
import "surface-crossings.flex";
import "project-loft-rails.flex";

fn pc_loft_section(nodes,ref,sources) {
    let sketch=pc_find(nodes,j_string(ref,"sketchId"));
    let frame=pc_profile_frame(nodes,sketch,sources);if !frame {return 0;}
    let region=cad_project_profile(nodes,sketch,ref);if !region {return 0;}
    if j_get(ref,"offset") {
        let o=pc_world(frame,0,0,cg_number(j_get(ref,"offset")));
        frame=pc_frame(o,load64(frame+8),load64(frame+16),load64(frame+24),load64(frame+32));
    }
    let rings=cg_array();let center=cg_v(0,0,0);let h=0;
    while h<cg_count(region) && !cg_error {
        let points=load64(cg_at(region,h));let ring=cg_array();let i=0;
        if cg_count(points)<3 {return cg_fail("Loft section needs a closed contour");}
        while i<cg_count(points) && !cg_error {
            let uv=cg_at(points,i);let world=pc_world(frame,load64(uv),load64(uv+8),0);
            cg_push(ring,cg_v(world,uv,0));
            if !h {
                let k=0;
                while k<24 {store64(center+k,load64(center+k)+load64(world+k));k=k+8;}
            }
            i=i+1;
        }
        cg_push(rings,ring);h=h+1;
    }
    if cg_error || !cg_count(rings) {return cg_fail("Loft profile is empty");}
    let k=0;let count=cg_count(cg_at(rings,0));
    while k<24 {store64(center+k,load64(center+k)/count);k=k+8;}
    let section=m_take(40);store64(section,rings);store64(section+8,frame);store64(section+16,center);
    store64(section+24,0);store64(section+32,ref);return section;
}
fn pc_loft_parameters(ring) {
    let total=0;let i=0;let count=cg_count(ring);
    while i<count {
        let a=cg_at(ring,i);let b=cg_at(ring,(i+1)%count);
        store64(a+16,total);let length=cg_distance(load64(a),load64(b));
        if !length {return cg_fail("Loft profile has a collapsed edge");}
        total=total+length;i=i+1;
    }
    i=0;while i<count {
        let row=cg_at(ring,i);let ratio=f64_div(f64_from_i64(load64(row+16)),f64_from_i64(total));
        store64(row+16,f64_to_i64_round(f64_mul(ratio,f64_from_i64(1000000000))));i=i+1;
    }
    return 1;
}
fn pc_loft_sample(ring,next,t) {
    let n=cg_count(ring);let a=cg_at(ring,(next+n-1)%n);let b=cg_at(ring,next%n);
    let lower=load64(a+16);let upper=1000000000;if next<n {upper=load64(b+16);}
    if t-lower<1000 {return load64(a);}
    let p=load64(a);let q=load64(b);let out=cg_v(0,0,0);let k=0;
    while k<24 {
        store64(out+k,cl_mix_coord(load64(p+k),load64(q+k),t-lower,upper-lower));k=k+8;
    }
    return out;
}
fn pc_loft_cap(out,section,reverse) {
    let rings=load64(section);let outlines=cg_array();let h=0;
    while h<cg_count(rings) && !cg_error {
        let ring=cg_at(rings,h);let uv=cg_array();let i=0;
        while i<cg_count(ring) && !cg_error {cg_push(uv,load64(cg_at(ring,i)+8));i=i+1;}
        cg_push(outlines,uv);h=h+1;
    }
    let outline=pc_revolve_cap_outline(outlines);if !outline || cg_error {return 0;}
    let triangles=cs_triangles(outline);let frame=load64(section+8);let i=0;
    while i<cg_count(triangles) && !cg_error {
        let tri=cg_at(triangles,i);let vertices=cg_array();let j=0;
        while j<3 {
            let k=j;if reverse {k=2-j;}
            let p=load64(tri+k*8);cg_push(vertices,pc_world(frame,load64(p),load64(p+8),0));j=j+1;
        }
        cg_push_face(out,cg_poly(vertices));i=i+1;
    }
    return !cg_error;
}
fn pc_loft_validate(shape) {return ct_check_crossings(shape,"Loft surface intersects itself");}
fn cl_direction(section,delta) {
    let frame=load64(section+8);let d=cg_dot(load64(frame+24),delta);
    if load64(frame+32) {d=-d;}
    if !d {return cg_fail("Loft profile is edge-on to the loft direction");}
    let sign=1;if d<0 {sign=-1;}
    if load64(section+24) && sign!=load64(section+24) {return cg_fail("Loft reverses through an intermediate section");}
    store64(section+24,sign);return 1;
}
// Match a section to the start seam of its predecessor. Preserve the
// original two-section nearest-point convention, including mirrored frames.
fn cl_orient(sections,h) {
    let oriented=cg_array();let i=0;
    while i<cg_count(sections) && !cg_error {
        let s=cg_at(sections,i);let ring=cg_at(load64(s),h);let n=cg_count(ring);
        let reverse=load64(s+24)!=load64(cg_at(sections,0)+24);
        let seam=0;if !h {seam=j_get(load64(s+32),"startVertex");}
        let start=0;
        if seam {
            start=j_value(seam);
            if j_kind(seam)!=1 || start<0 || start>=n {return cg_fail("Loft startVertex is outside its profile");}
        }else if i {
            let from=load64(cg_at(cg_at(oriented,i-1),0));
            let best=-1;let j=0;
            while j<n && cg_step() {
                let k=j;if reverse {k=n-1-j;}
                let p=load64(cg_at(ring,k));
                let dist=cg_distance(from,p);
                if best<0 || dist<best {best=dist;start=k;}
                j=j+1;
            }
        }
        let ordered=cg_array();let j=0;
        while j<n && !cg_error {
            let k=(start+j)%n;if reverse {k=(start+n-j)%n;}
            cg_push(ordered,cg_at(ring,k));j=j+1;
        }
        if !pc_loft_parameters(ordered) {return 0;}
        cg_push(oriented,ordered);i=i+1;
    }
    return oriented;
}
// Merge the normalized perimeters once across every station. Adjacent spans
// therefore use identical vertices at their common section, including when
// the two outer profiles have completely different corner counts.
fn cl_columns(rings,rails) {
    let cols=cg_array();let n=cg_count(rings);let next=cg_zero_words(n);let r=0;
    while !cg_error {
        let pos=1000000000;let i=0;
        if r<cg_count(rails) {pos=load64(cg_at(rails,r));}
        while i<n && cg_step() {
            let p=cg_at(cg_at(rings,i),load64(next+i*8));
            if p && load64(p+16)<pos {pos=load64(p+16);}
            i=i+1;
        }
        if cg_error {return 0;}
        if pos==1000000000 {return cols;}
        let column=cg_array();i=0;
        while i<n && !cg_error {
            let ring=cg_at(rings,i);let slot=next+8*i;let k=load64(slot);let p=cg_at(ring,k);
            if p && load64(p+16)-pos<1000 {
                cg_push(column,load64(p));store64(slot,k+1);
            }else {cg_push(column,pc_loft_sample(ring,k,pos));}
            i=i+1;
        }
        if r<cg_count(rails) && load64(cg_at(rails,r))-pos<1000 {
            store64(cg_at(rails,r)+16,column);r=r+1;
        }
        cg_push(cols,cg_v(pos,column,0));
    }
    return 0;
}
fn cl_slice(cols,rails,span,t,smooth) {
    let slice=cg_array();let offsets=0;let i=0;
    if t && t!=1000000 && cg_count(rails) {offsets=cl_rail_offsets(rails,span,t,smooth);}
    while i<cg_count(cols) && !cg_error {
        let col=cg_at(cols,i);
        let p=cl_station(load64(col+8),span,t,smooth);
        if offsets {p=cl_guided(p,load64(col),offsets);}
        let k=0;
        while k<24 {
            if cg_abs(load64(p+k))>5000000000 {return cg_fail("Loft exceeds +/-5000 mm");}
            k=k+8;
        }
        cg_push(slice,p);i=i+1;
    }
    return slice;
}
fn cl_band(out,left,right,forward) {
    // Choose the same physical diagonal on a non-planar side when the
    // sections are reversed. Flipping triangle winding alone changes its shape.
    if !forward {let swap=left;left=right;right=swap;}
    let i=0;let n=cg_count(left);
    while i<n && !cg_error {
        let j=(i+1)%n;let p=cg_at(left,i);let q=cg_at(left,j);
        let r=cg_at(right,i);let s=cg_at(right,j);let before=cg_count(out);
        cg_face(out,p,q,s,0);cg_face(out,p,s,r,0);
        if cg_count(out)!=before+2 {return cg_fail("Degenerate loft band");}
        i=i+1;
    }
    return !cg_error;
}
fn pc_loft(nodes,feature,sources) {
    let refs=j_get(feature,"profiles");let n=cg_j_count(refs);
    if j_kind(refs)!=3 || n<2 || n>cg_vertex_limit {return cg_fail("Loft needs at least two profiles within the mesh budget");}
    let op=j_string(feature,"operation");
    if !m_eq(op,"newBody") && !m_eq(op,"join") && !m_eq(op,"cut") {return cg_fail("Loft operation must be newBody, join or cut");}
    let mode=j_string(feature,"interpolation");let smooth=m_eq(mode,"smooth");
    if j_get(feature,"interpolation") && !smooth && !m_eq(mode,"ruled") {return cg_fail("Choose ruled or smooth loft interpolation");}
    let curved=smooth || cg_j_count(j_get(feature,"guides"));
    let steps=1;if curved {steps=8;}
    if j_get(feature,"steps") {steps=j_integer(feature,"steps");}
    if steps<1 || (curved && steps<2) || steps>cg_triangle_limit/(6*(n-1)) {return cg_fail("Invalid loft step count for the mesh budget");}
    let sections=cg_array();let ref=pc_first(refs);let prev=0;
    while ref && !cg_error {
        let section=pc_loft_section(nodes,ref,sources);if !section {return 0;}
        if prev {
            if cg_count(load64(prev))!=cg_count(load64(section)) {return cg_fail("Loft sections must have the same number of holes");}
            let delta=cg_sub(load64(section+16),load64(prev+16));
            if cg_distance2(load64(prev+16),load64(section+16))<10000 {return cg_fail("Adjacent loft profiles must not share a centre");}
            if !cl_direction(prev,delta) || !cl_direction(section,delta) {return 0;}
        }
        cg_push(sections,section);prev=section;ref=load64(ref+24);
    }
    if cg_error {return 0;}
    let first=cg_at(sections,0);let last=cg_at(sections,n-1);let loops=cg_count(load64(first));
    let guides=cl_guides(feature,n,loops);if !guides || cg_error {return 0;}
    let solid=cg_array();let h=0;
    while h<loops && !cg_error {
        let rails=cg_at(guides,h);let rings=cl_orient(sections,h);if !rings || cg_error {return 0;}
        let cols=cl_columns(rings,rails);if !cols || cg_error {return 0;}
        let faces=2*cg_count(cols)*steps*(n-1)+cg_count(solid);
        if faces>cg_triangle_limit {return cg_fail("Loft exceeds the active mesh budget");}
        let left=cl_slice(cols,rails,0,0,smooth);let span=0;
        while span<n-1 && !cg_error {
            let k=1;
            while k<=steps && !cg_error {
                let right=cl_slice(cols,rails,span,k*1000000/steps,smooth);
                if !cl_band(solid,left,right,(load64(first+24)>0)==(h==0)) {return 0;}
                left=right;k=k+1;
            }
            span=span+1;
        }
        h=h+1;
    }
    if !pc_loft_cap(solid,first,load64(first+24)>0) || !pc_loft_cap(solid,last,load64(last+24)<0) {return 0;}
    if !pc_loft_validate(solid) {return 0;}
    return solid;
}
