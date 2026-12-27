// Planar predicates use integer nanometres within the project coordinate limits.
import "frame.flex";

fn pc_turn(a,b,p) {
    return (load64(b)-load64(a))*(load64(p+8)-load64(a+8))-(load64(b+8)-load64(a+8))*(load64(p)-load64(a));
}
fn pc_between(a,b,x) {return (a<=x && x<=b) || (b<=x && x<=a);}
fn pc_on_box(a,b,p) {
    return pc_between(load64(a),load64(b),load64(p)) && pc_between(load64(a+8),load64(b+8),load64(p+8));
}
fn pc_crossing(a,b,c,d) {
    let u=pc_turn(a,b,c);let v=pc_turn(a,b,d);
    let w=pc_turn(c,d,a);let z=pc_turn(c,d,b);
    if !u && pc_on_box(a,b,c) || !v && pc_on_box(a,b,d) || !w && pc_on_box(c,d,a) || !z && pc_on_box(c,d,b) {return 1;}
    return ((u<0 && v>0)||(u>0 && v<0)) && ((w<0 && z>0)||(w>0 && z<0));
}
fn pc_inside(loop,p) {
    let inside=0;let i=0;let n=cg_count(loop);
    while i<n {
        let a=cg_at(loop,i);let b=cg_at(loop,(i+1)%n);
        if (load64(a+8)>load64(p+8))!=(load64(b+8)>load64(p+8)) {
            if (pc_turn(a,b,p)>0)==(load64(b+8)>load64(a+8)) {inside=!inside;}
        }
        i=i+1;
    }
    return inside;
}
fn pc_boundaries_clear(first,second) {
    let n=cg_count(first);let m=cg_count(second);let i=0;
    while i<n && !cg_error {
        let next=(i+1)%n;let a=cg_at(first,i);let b=cg_at(first,next);let j=0;
        if first==second {j=i+2;}
        while j<m && !cg_error {
            if !cg_step() {return 0;}
            let end=(j+1)%m;
            if !(first==second && end==i) && pc_crossing(a,b,cg_at(second,j),cg_at(second,end)) {
                return cg_fail("Sketch profile loops intersect or touch");
            }
            j=j+1;
        }
        i=i+1;
    }
    return !cg_error;
}
// Vertex layout: point, degree, first incident edge, second incident edge.
// A branch needs only its degree because it cannot bound a simple component.
fn pc_endpoint(vertices,p) {
    let i=0;
    while i<cg_count(vertices) {
        if !cg_step() {return 0;}
        let vertex=cg_at(vertices,i);let q=load64(vertex);
        let dx=load64(p)-load64(q);let dy=load64(p+8)-load64(q+8);
        if dx*dx+dy*dy<=1 {return vertex;}
        i=i+1;
    }
    let vertex=m_take(32);store64(vertex,p);store64(vertex+8,0);
    return cg_push(vertices,vertex);
}
fn pc_incident(vertex,edge) {
    let degree=load64(vertex+8);
    if degree<2 {store64(vertex+16+8*degree,edge);}
    store64(vertex+8,degree+1);
    return 1;
}
fn pc_add_segment(vertices,edges,row,a,b) {
    let start=pc_endpoint(vertices,a);let end=pc_endpoint(vertices,b);
    if !start || !end || start==end {return 0;}
    let edge=m_take(32);store64(edge,start);store64(edge+8,end);
    store64(edge+16,0);store64(edge+24,row);
    pc_incident(start,edge);pc_incident(end,edge);
    return cg_push(edges,edge);
}
fn pc_orient_contour(points) {
    let n=cg_count(points);
    if n<3 {return cg_fail("Degenerate sketch contour");}
    if !pc_boundaries_clear(points,points) {return 0;}
    // At the leftmost, then lowest vertex the turn is convex. This avoids
    // accumulating a shoelace sum that might overflow on a long contour.
    let index=0;let i=1;
    while i<n {
        let p=cg_at(points,i);let q=cg_at(points,index);
        if load64(p)<load64(q) || (load64(p)==load64(q) && load64(p+8)<load64(q+8)) {index=i;}
        i=i+1;
    }
    let turn=pc_turn(cg_at(points,(index+n-1)%n),cg_at(points,index),cg_at(points,(index+1)%n));
    if !turn {return cg_fail("Degenerate sketch contour");}
    if turn>0 {return points;}
    let reversed=cg_array();i=n;
    while i>0 && !cg_error {i=i-1;cg_push(reversed,cg_at(points,i));}
    return reversed;
}
fn pc_trace_contours(edges,loops) {
    let i=0;
    while i<cg_count(edges) && !cg_error {
        let first=cg_at(edges,i);let edge=first;let start=load64(first);let from=start;
        let points=cg_array();
        while edge && !load64(edge+16) && load64(from+8)==2 && !cg_error {
            store64(edge+16,1);cg_push(points,load64(from));
            let to=load64(edge+8);if from==to {to=load64(edge);}
            if to==start {
                let contour=pc_orient_contour(points);
                if contour {cg_push(loops,cg_v(contour,load64(first+24),0));}
                edge=0;
            }else if load64(to+8)!=2 {edge=0;}
            else {
                let next=load64(to+16);if next==edge {next=load64(to+24);}
                from=to;edge=next;
            }
        }
        i=i+1;
    }
    return !cg_error;
}
// Concave prism caps are split into convex faces before entering the BSP.
fn pc_cap_triangle(faces,bottom,top,a,b,c) {
    cg_face(faces,cg_at(bottom,c),cg_at(bottom,b),cg_at(bottom,a),0);
    cg_face(faces,cg_at(top,a),cg_at(top,b),cg_at(top,c),0);
    return !cg_error;
}
// Paired flat cap triangles share two oriented supporting planes. Retain the
// original point pointers for welding and the diagonal chosen in sketch space.
fn pc_flat_triangle(faces,plane,a,b,c) {
    let ring=cg_reserve(3);store64(ring,3);
    store64(ring+32,a);store64(ring+40,b);store64(ring+48,c);
    return cg_push(faces,cg_v(ring,load64(plane+8),load64(plane+16)));
}
fn pc_cap_pair(faces,bottom,top,planes,a,b,c) {
    if !load64(planes) {
        let prev=load64(faces);
        pc_cap_triangle(faces,bottom,top,a,b,c);
        if load64(faces)==prev+2 {
            store64(planes,cg_at(faces,prev));store64(planes+8,cg_at(faces,prev+1));
        }
    }else if cg_charge(6) {
        pc_flat_triangle(faces,load64(planes),cg_at(bottom,c),cg_at(bottom,b),cg_at(bottom,a));
        pc_flat_triangle(faces,load64(planes+8),cg_at(top,a),cg_at(top,b),cg_at(top,c));
    }
    return !cg_error;
}
// A long profile may have hundreds of samples. Bucket the dominant
// coordinate once, then test only live vertices in an ear's bounding box.
fn pc_cap_index(data,n) {
    if n<64 || !cg_charge(n*2) {return 0;}
    let x0=load64(load64(data));let x1=x0;let y0=load64(load64(data)+8);let y1=y0;
    let i=1;
    while i<n {
        let v=load64(data+i*8);let x=load64(v);let y=load64(v+8);
        if x<x0 {x0=x;}else if x>x1 {x1=x;}
        if y<y0 {y0=y;}else if y>y1 {y1=y;}
        i=i+1;
    }
    let axis=0;let base=x0;let span=x1-x0;
    if y1-y0>span {axis=8;base=y0;span=y1-y0;}
    let bins=n/4;let width=span/bins+1;
    let index=m_take(24+bins*8+n*16);
    store64(index,axis);store64(index+8,base);store64(index+16,width);
    i=0;while i<bins {store64(index+24+i*8,0);i=i+1;}
    let entry=index+24+bins*8;i=0;
    while i<n {
        let v=load64(data+i*8);let at=index+24+(load64(v+axis)-base)/width*8;
        store64(entry,i);store64(entry+8,load64(at));store64(at,entry);entry=entry+16;i=i+1;
    }
    return index;
}
fn pc_ear_indexed(index,data,next,p,q,r,x0,x1,y0,y1) {
    let lo=x0;let hi=x1;if load64(index) {lo=y0;hi=y1;}
    let base=load64(index+8);let width=load64(index+16);
    let at=index+24+(lo-base)/width*8;let end=index+24+(hi-base)/width*8;
    let tested=0;
    while at<=end {
        let entry=load64(at);
        while entry {
            let j=load64(entry);entry=load64(entry+8);tested=tested+1;
            if load64(next+j*8)>=0 {
                let s=load64(data+j*8);let x=load64(s);let y=load64(s+8);
                if x>=x0 && x<=x1 && y>=y0 && y<=y1 && s!=p && s!=q && s!=r
                    && pc_turn(p,q,s)>=0 && pc_turn(q,r,s)>=0 && pc_turn(r,p,s)>=0 {
                    cg_charge(tested);return 1;
                }
            }
        }
        at=at+8;
    }
    cg_charge(tested);return 0;
}
fn pc_ear_contains(data,next,p,q,r,start,end,index) {
    // Test only reflex/collinear vertices in the candidate triangle's box.
    // A convex vertex strictly inside an ear also encloses a reflex neighbour.
    let x0=load64(p);let x1=x0;let y0=load64(p+8);let y1=y0;
    if load64(q)<x0 {x0=load64(q);}else {x1=load64(q);}
    if load64(r)<x0 {x0=load64(r);}else if load64(r)>x1 {x1=load64(r);}
    if load64(q+8)<y0 {y0=load64(q+8);}else {y1=load64(q+8);}
    if load64(r+8)<y0 {y0=load64(r+8);}else if load64(r+8)>y1 {y1=load64(r+8);}
    if index {return pc_ear_indexed(index,data,next,p,q,r,x0,x1,y0,y1);}
    let tested=0;let j=start;let previous=r;
    while j!=end {
        let s=load64(data+j*8);let x=load64(s);let y=load64(s+8);
        j=load64(next+j*8);tested=tested+1;
        if x>=x0 && x<=x1 && y>=y0 && y<=y1 && s!=p && s!=q && s!=r
            && pc_turn(previous,s,load64(data+j*8))<=0
            && pc_turn(p,q,s)>=0 && pc_turn(q,r,s)>=0 && pc_turn(r,p,s)>=0 {
            cg_charge(tested);return 1;
        }
        previous=s;
    }
    cg_charge(tested);return 0;
}
fn pc_prism_caps(points,bottom,top,faces) {
    let n=cg_count(points);let i=0;let concave=0;
    if n<3 || cg_error {return cg_fail("Degenerate extrusion cap");}
    let data=load64(points+16);
    while i<n && !concave {
        if pc_turn(load64(data+((i+n-1)%n)*8),load64(data+i*8),load64(data+((i+1)%n)*8))<=0 {concave=1;}
        i=i+1;
    }
    if !concave {
        let cap=cg_poly(bottom);if !cap {return cg_fail("Degenerate extrusion cap");}
        cg_flip(cap);cg_push(faces,cap);cg_push(faces,cg_poly(top));return !cg_error;
    }
    let next=m_take(n*8);i=0;
    while i<n {store64(next+i*8,(i+1)%n);i=i+1;}
    let index=pc_cap_index(data,n);
    let planes=cg_zero_words(2);let left=n;let a=0;let skipped=0;
    while left>3 && !cg_error {
        if !cg_step() {return 0;}
        let b=load64(next+a*8);let c=load64(next+b*8);
        let p=load64(data+a*8);let q=load64(data+b*8);let r=load64(data+c*8);
        let turn=pc_turn(p,q,r);
        let span=cg_abs(load64(r)-load64(p))+cg_abs(load64(r+8)-load64(p+8));
        let ear=turn>span*4 && !pc_ear_contains(data,next,p,q,r,load64(next+c*8),a,index);
        if ear {
            pc_cap_pair(faces,bottom,top,planes,a,b,c);
            store64(next+a*8,c);store64(next+b*8,-1);left=left-1;skipped=0;
        }else {
            skipped=skipped+1;if skipped>=left {return cg_fail("Cannot triangulate sketch contour");}
            a=b;
        }
    }
    let b=load64(next+a*8);
    return pc_cap_pair(faces,bottom,top,planes,a,b,load64(next+b*8));
}
