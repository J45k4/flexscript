// Three-dimensional convex hulls and Minkowski morphology. Convex support
// queries avoid materializing a Cartesian product of the two vertex sets.
import "surface.flex";
import "convex.flex";

fn hg_plus(a,b) {return cg_v(load64(a)+load64(b),load64(a+8)+load64(b+8),load64(a+16)+load64(b+16));}
fn hg_negative(a) {return cg_v(-load64(a),-load64(a+8),-load64(a+16));}
fn hg_in_range(p) {
    return cg_abs(load64(p))<=5000000000 && cg_abs(load64(p+8))<=5000000000 && cg_abs(load64(p+16))<=5000000000;
}
fn hg_projection(p,n) {
    return (load64(p)*load64(n)+load64(p+8)*load64(n+8)+load64(p+16)*load64(n+16))/1000000000;
}
fn hg_support(points,n) {
    let count=cg_count(points);
    if !count || !cg_charge(count) {return 0;}
    let data=load64(points+16);let point=load64(data);let best=hg_projection(point,n);let i=1;
    while i<count {
        let p=load64(data+i*8);let d=hg_projection(p,n);
        if d>best {best=d;point=p;}
        i=i+1;
    }
    return point;
}
// Start with an extreme pair, then the points farthest from the line and
// plane. A planar/linear input has no solid envelope.
fn hg_simplex(points) {
    let n=cg_count(points);
    if n<4 {return cg_fail("A solid hull needs at least four points");}
    let list=load64(points+16);
    if !cg_charge(3*(n-1)) {return 0;}
    let x0=load64(list);let x1=x0;let y0=x0;let y1=x0;let z0=x0;let z1=x0;
    let j=1;
    while j<n {
        let p=load64(list+j*8);
        if load64(p)<load64(x0) {x0=p;}
        if load64(p)>load64(x1) {x1=p;}
        if load64(p+8)<load64(y0+8) {y0=p;}
        if load64(p+8)>load64(y1+8) {y1=p;}
        if load64(p+16)<load64(z0+16) {z0=p;}
        if load64(p+16)>load64(z1+16) {z1=p;}
        j=j+1;
    }
    let a=x0;let b=x1;let span=load64(x1)-load64(x0);let c=0;let d=0;
    let width=load64(y1+8)-load64(y0+8);
    if width>span {span=width;a=y0;b=y1;}
    width=load64(z1+16)-load64(z0+16);
    if width>span {span=width;a=z0;b=z1;}
    if span<=100 || cg_error {return cg_fail("Coincident hull points");}
    let u=cg_normal(cg_sub(b,a));let best=0;let i=0;
    // For spans <= 1 m neither vector needs scaling in cg_cross.
    // Avoid allocating two temporary vectors per candidate.
    let x=load64(u);let y=load64(u+8);let z=load64(u+16);
    if !cg_charge(n) {return 0;}
    while i<n {
        let p=load64(list+i*8);let height=0;
        if span<=1000000000 {
            let dx=load64(p)-load64(a);let dy=load64(p+8)-load64(a+8);let dz=load64(p+16)-load64(a+16);
            height=cg_abs(y*dz-z*dy)+cg_abs(z*dx-x*dz)+cg_abs(x*dy-y*dx);
        }else {
            let cross=cg_cross(u,cg_sub(p,a));
            height=cg_abs(load64(cross))+cg_abs(load64(cross+8))+cg_abs(load64(cross+16));
        }
        if height>best {best=height;c=p;}
        i=i+1;
    }
    if !c || cg_error {return cg_fail("Collinear hull points");}
    let normal=cg_triangle_normal(a,b,c);
    if !normal {return cg_fail("Collinear hull points");}
    let offset=hg_projection(a,normal);best=0;i=0;
    if !cg_charge(n) {return 0;}
    while i<n {
        let p=load64(list+i*8);let h=cg_abs(hg_projection(p,normal)-offset);
        if h>best {best=h;d=p;}
        i=i+1;
    }
    if best<=100 || cg_error {return cg_fail("Coplanar hull points");}
    let out=cg_array();cg_push(out,a);cg_push(out,b);cg_push(out,c);cg_push(out,d);return out;
}
// For nearly coplanar tests, the rounded plane equation loses the sign of
// the oriented volume. Evaluate the determinant in base 10^6. Each digit
// product sum fits i64 over the entire +/-5 m working range.
fn hg_det(a,b,c) {
    return load64(a)*(load64(b+8)*load64(c+16)-load64(b+16)*load64(c+8))
        +load64(a+8)*(load64(b+16)*load64(c)-load64(b)*load64(c+16))
        +load64(a+16)*(load64(b)*load64(c+8)-load64(b+8)*load64(c));
}
fn hg_digits(p,a) {
    let q=m_take(48);let k=0;
    while k<24 {
        let span=load64(p+k)-load64(a+k);let high=span/1000000;
        store64(q+k,span-high*1000000);store64(q+24+k,high);k=k+8;
    }
    return q;
}
// Exact sign of (b-a) cross (c-a) dot (p-a). With offsets up to
// 1 m each cross component fits i64. Split it at bit 31 before the
// dot product. The three low products sum to <= 6.45e18 in magnitude,
// the three high products to < 2.8e18. Arithmetic shifts propagate
// the signed carry. Larger spans retain the full decimal expansion.
fn hg_plane_side(a,b,c,p) {
    let ux=load64(b)-load64(a);let vx=load64(c)-load64(a);let wx=load64(p)-load64(a);
    if !(ux|vx|wx) {return 0;}
    let uy=load64(b+8)-load64(a+8);let vy=load64(c+8)-load64(a+8);let wy=load64(p+8)-load64(a+8);
    if !(uy|vy|wy) {return 0;}
    let uz=load64(b+16)-load64(a+16);let vz=load64(c+16)-load64(a+16);let wz=load64(p+16)-load64(a+16);
    if !(uz|vz|wz) {return 0;}
    if cg_abs(ux)>1000000000 || cg_abs(uy)>1000000000 || cg_abs(uz)>1000000000
        || cg_abs(vx)>1000000000 || cg_abs(vy)>1000000000 || cg_abs(vz)>1000000000
        || cg_abs(wx)>1000000000 || cg_abs(wy)>1000000000 || cg_abs(wz)>1000000000 {
        return hg_orientation(hg_digits(b,a),hg_digits(c,a),hg_digits(p,a));
    }
    let x=uy*vz-uz*vy;let y=uz*vx-ux*vz;let z=ux*vy-uy*vx;
    let lo=(x&2147483647)*wx+(y&2147483647)*wy+(z&2147483647)*wz;
    let hi=(x>>31)*wx+(y>>31)*wy+(z>>31)*wz+(lo>>31);
    if hi {return hi;}
    return lo&2147483647;
}
fn hg_visible(plane,p) {
    let d=hg_projection(p,load64(plane+8))-load64(plane+16);
    if d>100 {return 1;}if d< -100 {return 0;}
    return hg_above(plane,p);
}
fn hg_above(plane,p) {
    let ring=load64(load64(plane)+16);let a=load64(ring);let b=load64(ring+8);let c=load64(ring+16);
    if p==a || p==b || p==c {return 0;}
    return hg_plane_side(a,b,c,p)>0;
}
fn hg_sign(u,v,w) {return hg_orientation(u,v,w)>0;}
fn hg_orientation(u,v,w) {
    let d0=hg_det(u,v,w);
    let d1=hg_det(u+24,v,w)+hg_det(u,v+24,w)+hg_det(u,v,w+24)+d0/1000000;
    let d2=hg_det(u,v+24,w+24)+hg_det(u+24,v,w+24)+hg_det(u+24,v+24,w)+d1/1000000;
    let d3=hg_det(u+24,v+24,w+24)+d2/1000000;
    if d3 {return d3;}
    if d2%1000000 {return d2%1000000;}
    if d1%1000000 {return d1%1000000;}
    return d0%1000000;
}
// A working triangle carries its three neighbours in AB, BC, CA order,
// an outside list, its farthest point and height, a visit tag and a queue link.
// The first three fields are the ordinary polygon header. An inline
// triangle ring and the rejection threshold follow the queue link.
// The creation queue also enumerates the final surface.
fn hg_facet(a,b,c,inside) {
    let normal=cm_normal(a,b,c);
    if !normal {return cg_fail("Degenerate hull horizon");}
    let face=m_take(152);let ring=face+88;
    store64(ring,3);store64(ring+8,3);store64(ring+16,ring+32);store64(ring+24,0);
    store64(ring+32,a);store64(ring+40,b);store64(ring+48,c);
    store64(face,ring);store64(face+8,normal);store64(face+24,0);store64(face+32,0);store64(face+40,0);
    store64(face+48,0);store64(face+56,0);store64(face+64,0);store64(face+72,0);store64(face+80,0);
    store64(face+16,hg_projection(a,normal));
    if inside && hg_visible(face,inside) {cg_flip(face);}
    // The dot product is divided with truncation toward zero. Store
    // the first numerator that can reach the -100 nm orientation band.
    // If even INT64_MIN passes, use that as the inclusive lower bound.
    let low=load64(face+16)-100;let threshold=0x8000000000000000;
    if low>0 {threshold=low*1000000000;}
    else if low> -9223372036 {threshold=(low-1)*1000000000+1;}
    store64(face+144,threshold);return face;
}
fn hg_queue(queue,faces) {
    let n=load64(faces);if !n {return 0;}
    let v=load64(faces+16);let p=load64(queue+8);
    if p {store64(p+80,load64(v));}else {store64(queue,load64(v));}
    let i=1;p=load64(v);
    while i<n {
        let q=load64(v+i*8);store64(p+80,q);p=q;i=i+1;
    }
    store64(queue+8,p);return 0;
}
fn hg_seed(a,b,c,d) {
    let faces=cg_reserve(4);
    cg_push(faces,hg_facet(a,b,c,d));cg_push(faces,hg_facet(b,a,d,c));
    cg_push(faces,hg_facet(c,b,d,a));cg_push(faces,hg_facet(a,c,d,b));
    if cg_error {return 0;}
    let i=0;
    while i<4 {
        let f=cg_at(faces,i);let v=load64(load64(f)+16);let k=0;
        while k<24 {
            let from=load64(v+k);let to=load64(v+(k+8)%24);let j=0;
            while j<4 && !load64(f+24+k) {
                let other=cg_at(faces,j);let t=load64(load64(other)+16);let h=0;
                while h<24 {
                    if load64(t+h)==to && load64(t+(h+8)%24)==from {store64(f+24+k,other);}
                    h=h+8;
                }
                j=j+1;
            }
            if !load64(f+24+k) {return cg_fail("Inconsistent hull seed");}
            k=k+8;
        }
        i=i+1;
    }
    return faces;
}
// A point outside the current hull belongs to one visible face only.
// The scratch link in a welded point is free once it becomes a hull vertex.
// Accumulate the number of tested planes across orphaned points. A
// batch never spans more than 256 tests, even for an unusually large
// horizon. The caller charges the final partial batch.
fn hg_assign(faces,p,pending) {
    let list=load64(faces+16);let count=load64(faces);let i=0;
    let x=load64(p);let y=load64(p+8);let z=load64(p+16);
    while i<count {
        let f=load64(list+i*8);let n=load64(f+8);
        let dot=x*load64(n)+y*load64(n+8)+z*load64(n+16);
        pending=pending+1;
        if pending==256 {if !cg_charge(256) {return 0;}pending=0;}
        if dot>=load64(f+144) {
            let h=dot/1000000000-load64(f+16);
            if h>100 || hg_above(f,p) {
                store64(p+40,load64(f+48));store64(f+48,p);
                if !load64(f+56) || h>load64(f+64) {store64(f+56,p);store64(f+64,h);}
                return pending;
            }
        }
        i=i+1;
    }
    return pending;
}
// Visit the connected region visible from eye. Boundary half-edges keep
// their winding. Each edge creates one triangle linked to the retained
// neighbour, then to the two new triangles at its ends.
fn hg_expand(start,eye,partition,removed,rim) {
    store64(removed,0);store64(rim,0);
    store64(start+72,-1);cg_push(removed,start);
    let i=0;
    while i<cg_count(removed) && cg_charge(3) {
        let f=load64(load64(removed+16)+8*i);let v=load64(load64(f)+16);let k=0;
        while k<24 && !cg_error {
            let other=load64(f+24+k);
            if load64(other+72)!= -1 {
                if load64(other+72)!=start && hg_visible(other,eye) {
                    store64(other+72,-1);cg_push(removed,other);
                }else {
                    store64(other+72,start);
                    let a=load64(v+k);let b=load64(v);if k<16 {b=load64(v+k+8);}
                    let face=hg_facet(a,b,eye,0);if !face {return 0;}
                    let link=other+24;
                    while link<other+48 && load64(link)!=f {link=link+8;}
                    if link==other+48 {return cg_fail("Missing hull neighbour");}
                    store64(link,face);store64(face+24,other);
                    store64(a+40,face);cg_push(rim,face);
                }
            }
            k=k+8;
        }
        i=i+1;
    }
    if cg_count(rim)<3 {return cg_fail("Invalid hull horizon");}
    i=0;
    while i<cg_count(rim) && !cg_error {
        // Rim keys belong only to this expansion. These facets were
        // made without a flip and have their ring inline at +88.
        let face=load64(load64(rim+16)+8*i);let b=load64(face+128);let next=load64(b+40);
        store64(b+40,0);
        if !next || load64(next+40) || load64(next+136)!=eye {return cg_fail("Disconnected hull horizon");}
        store64(face+32,next);store64(next+40,face);i=i+1;
    }
    if partition {
        let pending=0;i=0;
        while i<cg_count(removed) && !cg_error {
            let p=load64(load64(load64(removed+16)+8*i)+48);
            while p && !cg_error {
                let next=load64(p+40);
                if p!=eye {pending=hg_assign(rim,p,pending);}
                p=next;
            }
            i=i+1;
        }
        if pending {cg_charge(pending);}
    }
    // The eye becomes a hull vertex only after its old outside list
    // has been consumed. Clear its scratch link for the next horizon.
    store64(eye+40,0);
    return rim;
}
// Some initial simplex vertices can finish in the interior of a supporting
// face (particularly for a box tool). Remove artificial diagonals and
// interior vertices before these faces become input to another BSP.
fn hg_before(a,b,x,y) {
    return load64(a+x)<load64(b+x) || (load64(a+x)==load64(b+x) && load64(a+y)<load64(b+y));
}
// A small positive turn is significant even on a flat cap. Discarding a
// slightly convex corner on just one side of a crease would open the shell.
fn hg_turn(a,b,c,x,y) {
    let u=load64(b+x)-load64(a+x);let v=load64(b+y)-load64(a+y);
    let s=load64(c+x)-load64(a+x);let t=load64(c+y)-load64(a+y);
    if cg_abs(u)+cg_abs(v)+cg_abs(s)+cg_abs(t)<=3000000000 {return u*t>v*s;}
    let n=cg_zero_words(6);let sign=1;
    if (x+8)%24!=y {sign= -1;}
    store64(n+24-x-y,sign);
    return hg_sign(hg_digits(b,a),hg_digits(c,a),n);
}
fn hg_convex_corner(ring,p,x,y) {
    let end=load64(ring+16)+load64(ring)*8;
    return hg_turn(load64(end-16),load64(end-8),p,x,y);
}
fn hg_chain(points,start,stop,step,x,y,ring) {
    let n=load64(ring);let item=start;let data=load64(points+16);
    while item!=stop && !cg_error {
        let p=load64(data+item*8);
        while load64(ring)>n && cg_step() && !hg_convex_corner(ring,p,x,y) {
            store64(ring,load64(ring)-1);
        }
        cg_push(ring,p);item=item+step;
    }
    return !cg_error;
}
fn hg_outline(points,normal) {
    let axis=ct_axis(normal);let x=(axis+8)%24;let y=(axis+16)%24;
    if load64(normal+axis)<0 {let tmp=x;x=y;y=tmp;}
    let data=load64(points+16);let count=cg_count(points);let i=1;
    while i<count && !cg_error {
        let p=load64(data+i*8);let j=i;
        while j>0 && hg_before(p,load64(data+(j-1)*8),x,y) && cg_step() {
            store64(data+j*8,load64(data+(j-1)*8));j=j-1;
        }
        store64(data+j*8,p);i=i+1;
    }
    let ring=cg_reserve(count+1);cg_push(ring,load64(data));
    hg_chain(points,1,count,1,x,y,ring);
    hg_chain(points,count-2,-1,-1,x,y,ring);
    if cg_count(ring)<4 || cg_error {return cg_fail("Degenerate planar hull boundary");}
    store64(ring,cg_count(ring)-1);
    return ring;
}
// Only merge adjacent flat triangles. Nearby planes can bound genuinely
// different facets on shallow point clouds. Check the third vertex of the
// neighbour exactly in that case. Minkowski cells use the weld tolerance
// for their shared split points.
fn hg_combine_plane(f,g,approximate) {
    if !cc_same_plane(f,g) {return 0;}
    if approximate {return 1;}
    let k=0;while k<24 && load64(g+24+k)!=f {k=k+8;}
    if k==24 {return 0;}
    let p=load64(load64(load64(g)+16)+(k+16)%24);
    let list=load64(load64(f)+16);let a=load64(list);let b=load64(list+8);let c=load64(list+16);
    return !hg_plane_side(a,b,c,p);
}
fn hg_planar_faces(queue,approximate) {
    let out=cg_array();let face=load64(queue);let members=cg_reserve(8);
    while face && cg_step() {
        if load64(face+72)!= -1 {
            store64(members,0);cg_push(members,face);store64(face+72,-1);let j=0;
            while j<cg_count(members) && cg_charge(3) {
                let f=load64(load64(members+16)+j*8);let k=0;
                while k<24 {
                    let g=load64(f+24+k);
                    if load64(g+72)!= -1 && hg_combine_plane(f,g,approximate) {
                        cg_push(members,g);store64(g+72,-1);
                    }
                    k=k+8;
                }
                j=j+1;
            }
            let polygon=face;
            if cg_count(members)>1 && !cg_error {
                let points=cg_reserve(load64(members)+2);j=0;
                while j<cg_count(members) && !cg_error {
                    let member=load64(load64(members+16)+8*j);
                    let v=load64(load64(member)+16);let k=0;
                    while k<3 {
                        let p=load64(v+k*8);
                        if load64(p+40)!=points {store64(p+40,points);cg_push(points,p);}
                        k=k+1;
                    }
                    j=j+1;
                }
                if cg_error {return 0;}
                let ring=hg_outline(points,load64(face+8));if !ring {return 0;}
                polygon=cg_v(ring,load64(face+8),load64(face+16));
            }
            cg_push(out,polygon);
        }
        face=load64(face+80);
    }
    return out;
}
// Quickhull reassigns only points orphaned by a removed face. For a sum,
// use support(A+B,n) = support(A,n)+support(B,n) on demand instead of
// enumerating the Cartesian product.
fn hg_hull(points,tool) {
    let indexed=!tool && points && points==cg_mesh_vertices;
    if !indexed {cg_vertex_index(cg_table_size(cg_count(points)*2+cg_count(tool)*2));}
    let i=0;
    if !tool && !indexed {
        while i<cg_count(points) && !cg_error {cg_weld(cg_at(points,i));i=i+1;}
        points=cg_mesh_vertices;
    }
    let base=hg_simplex(points);if !base {return 0;}
    let seed=cg_reserve(4);i=0;
    while i<4 && !cg_error {
        let p=cg_at(base,i);
        if tool {
            p=hg_plus(p,cg_at(tool,0));
            if !hg_in_range(p) {return cg_fail("Hull exceeds +/-5000 mm");}
            p=cg_weld(p);
        }
        cg_push(seed,p);i=i+1;
    }
    if cg_error || (tool && cg_count(cg_mesh_vertices)!=4) {return cg_fail("Hull points coincide within the weld tolerance");}
    let a=cg_at(seed,0);let b=cg_at(seed,1);let c=cg_at(seed,2);let d=cg_at(seed,3);
    let initial=hg_seed(a,b,c,d);if cg_error {return 0;}
    store64(a+40,0);store64(b+40,0);store64(c+40,0);store64(d+40,0);
    let queue=cg_v(0,0,0);hg_queue(queue,initial);
    if !tool {
        i=0;let pending=0;let list=load64(points+16);
        while i<load64(points) && !cg_error {
            let p=load64(list+8*i);
            if p!=a && p!=b && p!=c && p!=d {pending=hg_assign(initial,p,pending);}
            i=i+1;
        }
        if pending {cg_charge(pending);}
    }
    let face=load64(queue);let removed=cg_reserve(8);let rim=cg_reserve(8);
    while face && cg_step() {
        if load64(face+72)!= -1 {
            let eye=load64(face+56);
            if tool {
                let normal=load64(face+8);let p=hg_support(points,normal);let q=hg_support(tool,normal);
                if cg_error || !p || !q {return 0;}
                let point=hg_plus(p,q);
                if !hg_in_range(point) {return cg_fail("Hull exceeds +/-5000 mm");}
                if hg_projection(point,normal)-load64(face+16)>5 {
                    let vertex=cg_weld(point);if !vertex {return 0;}
                    if hg_projection(vertex,normal)-load64(face+16)>5 && hg_visible(face,vertex) {eye=vertex;}
                }
            }
            if eye {
                hg_expand(face,eye,!tool,removed,rim);
                if cg_error {return 0;}
                hg_queue(queue,rim);
            }
        }
        face=load64(face+80);
    }
    if cg_error {return 0;}
    return hg_planar_faces(queue,tool);
}
fn cg_hull_points(points) {
    let n=cg_count(points);let i=0;
    if !cg_charge(n) {return 0;}
    while i<n {
        if !hg_in_range(load64(load64(points+16)+i*8)) {return cg_fail("Hull points must be within +/-5000 mm");}
        i=i+1;
    }
    return hg_hull(points,0);
}
// An untransformed prism is a planar region times an interval. Taking
// its convex envelope commutes with that product. For short packed
// outlines, walk the bottom ring once and reuse paired top coordinates.
fn hg_prism_hull(source) {
    let count=load64(source+8)/2;let pool=load64(source);
    if !pool || count<3 || count>256 || count*2>cg_vertex_limit {return 0;}
    let points=cg_reserve(count);cg_vertex_index(cg_table_size(count*2));
    let i=0;
    while i<count && !cg_error {
        let p=pool+i*64;
        if !hg_in_range(p) || !hg_in_range(p+32) {return cg_fail("Hull points must be within +/-5000 mm");}
        cg_weld(p);cg_push(points,p);i=i+1;
    }
    // A close pair needs the general weld order from the original faces.
    if cg_error || cg_count(cg_mesh_vertices)!=count {return 0;}
    let ring=hg_outline(points,cg_normal(cg_sub(pool+32,pool)));
    if !ring {return 0;}
    let n=cg_count(ring);let out=cg_reserve(n+2);let top=cg_reserve(n);
    let base=cg_poly(ring);if !base {return 0;}
    cg_flip(base);cg_push(out,base);i=0;
    while i<n && !cg_error {
        let a=cg_at(ring,i);let b=cg_at(ring,(i+1)%n);
        cg_push(top,a+32);cg_face(out,a,b,b+32,a+32);i=i+1;
    }
    cg_push(out,cg_poly(top));
    if cg_count(out)!=n+2 {return 0;}
    return out;
}
fn cg_hull(shape) {
    if !cg_exchange_facets && shape && load64(shape+24) {
        let prism=hg_prism_hull(load64(shape+24));
        if prism || cg_error {return prism;}
    }
    return cg_hull_points(cm_vertex_set(shape));
}
fn hg_convex(body,points) {
    let i=0;
    while i<cg_count(body) && !cg_error {
        let face=cg_at(body,i);let n=load64(face+8);let p=hg_support(points,n);
        if !p || hg_projection(p,n)-load64(face+16)>100 {return 0;}
        i=i+1;
    }
    return !cg_error;
}
// Traverse just the inside (or outside for erosion) leaves of a BSP clipped
// to the source box. The cells are convex and have disjoint interiors.
fn hg_partition(tree,cell,invert,out,depth) {
    if !cg_count(cell) || cg_error {return 0;}
    if depth>512 {return cg_fail("Minkowski decomposition is too deep");}
    let plane=load64(tree);let n=load64(plane+8);let d=load64(plane+16);
    let left=load64(tree+8);let right=load64(tree+16);
    if left || invert {
        let front=cc_clip(cell,hg_negative(n),-d);
        if left {hg_partition(left,front,invert,out,depth+1);}
        else if cg_count(front) {cg_push(out,cm_vertex_set(front));}
    }
    if (right || !invert) && !cg_error {
        let back=cc_clip(cell,n,d);
        if right {hg_partition(right,back,invert,out,depth+1);}
        else if cg_count(back) {cg_push(out,cm_vertex_set(back));}
    }
    return !cg_error;
}
fn hg_cells(body,points,invert) {
    let cells=cg_array();
    if !invert && hg_convex(body,points) {cg_push(cells,points);return cells;}
    let box=cg_shape_bounds(body);
    let cell=cg_box_bounds(box,box+24);let tree=cg_classifier(body,0);
    if tree {hg_partition(tree,cell,invert,cells,0);}
    return cells;
}
// Take only the exterior boundary of convex cells. A face wholly outside
// any supporting half-space cannot be covered, even when the cells' axis-
// aligned boxes overlap. Aligned common faces belong to the first cell.
fn hg_outside(face,cell,first,out) {
    let ring=load64(face);let points=load64(ring+16);let count=load64(ring);
    let slice=0;let i=0;
    while i<cg_count(cell) && cg_charge(count) {
        let plane=cg_at(cell,i);let n=load64(plane+8);let d=load64(plane+16);
        let x=load64(n);let y=load64(n+8);let z=load64(n+16);
        let side=0;let j=0;
        while j<count {
            let p=load64(points+j*8);
            let delta=(x*load64(p)+y*load64(p+8)+z*load64(p+16))/1000000000-d;
            // Adjacent cells share planes only to the 100 nm welding precision.
            if delta>100 {side=side|1;}
            else if delta< -100 {side=side|2;}
            j=j+1;
        }
        if side==1 || (!side && first && cg_dot(n,load64(face+8))>0) {return cg_push(out,face);}
        if side==3 {
            if !slice {slice=cg_array();}
            cg_push(slice,plane);
        }
        i=i+1;
    }
    if !slice || cg_error {return 0;}
    let current=face;let inside=cg_reserve(1);i=0;
    while i<cg_count(slice) && current && !cg_error {
        store64(inside,0);
        cg_split(cg_at(slice,i),current,inside,inside,out,inside);
        current=cg_at(inside,0);i=i+1;
    }
    return 0;
}
fn hg_exterior(shapes) {
    let boxes=cg_array();let count=cg_count(shapes);let i=0;
    while i<count && !cg_error {
        cg_push(boxes,cg_shape_bounds(cg_at(shapes,i)));i=i+1;
    }
    let out=cg_array();i=0;
    while i<count && !cg_error {
        let shape=cg_at(shapes,i);let box=cg_at(boxes,i);let j=0;
        while j<count && cg_count(shape) && cg_step() {
            let other=cg_at(boxes,j);
            if j!=i && !cg_separate_bounds(box,other) {
                let cutter=cg_at(shapes,j);let kept=cg_array();let k=0;
                while k<cg_count(shape) && !cg_error {
                    let p=cg_at(shape,k);
                    if cg_face_outside(load64(p),other) {cg_push(kept,p);}
                    else {hg_outside(p,cutter,i<j,kept);}
                    k=k+1;
                }
                shape=kept;
            }
            j=j+1;
        }
        cg_join(out,shape);i=i+1;
    }
    return out;
}
fn hg_combine(a,b) {
    let shapes=cg_array();let i=0;
    while i<cg_count(a) && !cg_error {
        let j=0;
        while j<cg_count(b) && !cg_error {
            cg_push(shapes,hg_hull(cg_at(a,i),cg_at(b,j)));j=j+1;
        }
        i=i+1;
    }
    if cg_count(shapes)>1 {return hg_exterior(shapes);}
    if !cg_count(shapes) {return cg_array();}
    return cg_at(shapes,0);
}
// Fragmentation along internal cell walls is an implementation detail.
// Coalesce it within the existing weld tolerance and require valid fans.
fn hg_finish(shape) {
    if !cg_count(shape) || cg_error {return shape;}
    return cg_simplify(shape,100);
}
fn cg_minkowski_sum(a,b) {
    if !cg_count(a) || !cg_count(b) {return cg_array();}
    let left=hg_cells(a,cm_vertex_set(a),0);
    let right=hg_cells(b,cm_vertex_set(b),0);
    let body=hg_combine(left,right);
    if cg_count(left)==1 && cg_count(right)==1 {return body;}
    return hg_finish(body);
}
// On a supporting plane of A with outward normal n, choose a point v of
// B maximizing n.v. Every feasible translation on that shifted plane must
// lie on the corresponding face of A translated by -v. Clip each such
// polygon against the other shifted planes. Keep coordinates in binary64
// nanometres until all clips are done. Rounding after every cut can send
// nearly parallel planes to different ends of a short edge.
fn hg_real(p) {
    return cg_v(f64_from_i64(load64(p)),f64_from_i64(load64(p+8)),f64_from_i64(load64(p+16)));
}
fn hg_dot_real(n,p) {
    return f64_add(f64_mul(load64(n),load64(p)),f64_add(f64_mul(load64(n+8),load64(p+8)),f64_mul(load64(n+16),load64(p+16))));
}
fn hg_support_plane(face,tool) {
    let ring=load64(face);let origin=cg_at(ring,0);let normal=cg_v(0,0,0);let i=2;
    let a=hg_real(cg_sub(cg_at(ring,1),origin));
    while i<cg_count(ring) && cg_step() {
        let b=hg_real(cg_sub(cg_at(ring,i),origin));let k=0;
        while k<24 {
            let u=(k+8)%24;let v=(k+16)%24;
            let cross=f64_sub(f64_mul(load64(a+u),load64(b+v)),f64_mul(load64(a+v),load64(b+u)));
            store64(normal+k,f64_add(load64(normal+k),cross));k=k+8;
        }
        a=b;i=i+1;
    }
    let length=f64_sqrt(hg_dot_real(normal,normal));
    if !length || cg_error {return cg_fail("Degenerate supporting plane");}
    i=0;while i<24 {store64(normal+i,f64_div(load64(normal+i),length));i=i+8;}
    let best=0;let offset=0;let delta=m_take(24);i=0;
    if !cg_charge(cg_count(tool)) {return 0;}
    while i<cg_count(tool) {
        let p=cg_at(tool,i);
        store64(delta,f64_from_i64(load64(origin)-load64(p)));
        store64(delta+8,f64_from_i64(load64(origin+8)-load64(p+8)));
        store64(delta+16,f64_from_i64(load64(origin+16)-load64(p+16)));
        let d=hg_dot_real(normal,delta);
        if !best || f64_lt(d,offset) {best=p;offset=d;}
        i=i+1;
    }
    return cg_v(normal,offset,best);
}
fn hg_real_mix(a,b,t) {return f64_add(a,f64_mul(f64_sub(b,a),t));}
fn hg_cut_face(ring,plane,epsilon) {
    let n=cg_count(ring);if n<3 || !cg_charge(n) {return 0;}
    let normal=load64(plane);let d=load64(plane+8);
    let a=cg_at(ring,n-1);let da=f64_sub(hg_dot_real(normal,a),d);
    if f64_lt(da&0x7fffffffffffffff,epsilon) {da=0;}
    let clipped=0;let i=0;
    while i<n && !cg_error {
        let b=cg_at(ring,i);let db=f64_sub(hg_dot_real(normal,b),d);
        if f64_lt(db&0x7fffffffffffffff,epsilon) {db=0;}
        if f64_gt(da,0) || f64_gt(db,0) {
            if !clipped {
                clipped=cg_reserve(n+1);let k=0;
                while k<i && !cg_error {cg_push(clipped,cg_at(ring,k));k=k+1;}
            }
            if f64_lt(f64_mul(da,db),0) {
                let t=f64_div(da,f64_sub(da,db));
                cg_push(clipped,cg_v(hg_real_mix(load64(a),load64(b),t),
                    hg_real_mix(load64(a+8),load64(b+8),t),hg_real_mix(load64(a+16),load64(b+16),t)));
            }
        }
        if clipped && !f64_gt(db,0) {cg_push(clipped,b);}
        a=b;da=db;i=i+1;
    }
    if clipped {return clipped;}
    return ring;
}
fn hg_erode_convex(body,tool) {
    if cg_error || !cg_count(tool) {return cg_fail("Missing points on the erosion tool");}
    let count=cg_count(body);let planes=cg_reserve(count);let i=0;
    while i<count && !cg_error {cg_push(planes,hg_support_plane(cg_at(body,i),tool));i=i+1;}
    // At 5 metres binary64 spacing is under 0.000001 nm. Treat residuals
    // below 0.0001 nm as on-plane, well below final coordinate rounding.
    let epsilon=f64_div(f64_from_i64(1),f64_from_i64(10000));
    let out=cg_array();cg_vertex_index(cg_table_size(count*3));i=0;
    while i<count && !cg_error {
        let face=cg_at(body,i);let source=load64(face);let vertex=load64(cg_at(planes,i)+16);
        let ring=cg_reserve(cg_count(source));let k=0;
        while k<cg_count(source) && !cg_error {
            cg_push(ring,hg_real(cg_sub(cg_at(source,k),vertex)));k=k+1;
        }
        k=0;
        while k<count && cg_count(ring)>=3 && !cg_error {
            if i!=k {ring=hg_cut_face(ring,cg_at(planes,k),epsilon);}
            k=k+1;
        }
        if cg_count(ring)>=3 && !cg_error {
            let vertices=cg_reserve(cg_count(ring));let prev=0;k=0;
            while k<cg_count(ring) && !cg_error {
                let p=cg_at(ring,k);
                let q=cg_weld(cg_v(f64_to_i64_round(load64(p)),f64_to_i64_round(load64(p+8)),f64_to_i64_round(load64(p+16))));
                if q!=prev && q!=cg_at(vertices,0) {cg_push(vertices,q);}
                prev=q;k=k+1;
            }
            if cg_count(vertices)>=3 {
                let normal=load64(face+8);
                cg_push(out,cg_v(vertices,normal,hg_projection(cg_at(vertices,0),normal)));
            }
        }
        i=i+1;
    }
    if cg_count(out)<4 {return cg_array();}
    return out;
}
// Erosion A minus B is the set of translations x with x+B contained in A.
// For convex A shift each supporting plane by the support value of B.
// Otherwise subtract the dilation of the in-box complement by reflected B.
fn cg_minkowski_difference(a,b) {
    if !cg_count(a) || !cg_count(b) {return cg_fail("Minkowski difference needs two solids");}
    let aa=cg_shape_bounds(a);let bb=cg_shape_bounds(b);
    let lo=cg_sub(aa,bb);let hi=cg_sub(aa+24,bb+24);let k=0;
    if !hg_in_range(lo) || !hg_in_range(hi) {return cg_fail("Minkowski difference exceeds +/-5000 mm");}
    while k<24 {if load64(hi+k)<=load64(lo+k) {return cg_array();}k=k+8;}
    let points=cm_vertex_set(a);let tool=cm_vertex_set(b);
    if hg_convex(a,points) {return hg_erode_convex(a,tool);}
    let result=cg_box_bounds(lo,hi);
    let outside=hg_cells(a,points,1);let tools=hg_cells(b,tool,0);let reflected=cg_array();
    let i=0;
    while i<cg_count(tools) && !cg_error {
        let cell=cg_at(tools,i);let reflected_cell=cg_array();let j=0;
        while j<cg_count(cell) && !cg_error {
            cg_push(reflected_cell,hg_negative(cg_at(cell,j)));j=j+1;
        }
        cg_push(reflected,reflected_cell);i=i+1;
    }
    return hg_finish(cg_boolean(result,hg_combine(outside,reflected),"subtract"));
}
fn cg_clearance(shape,margin) {
    if !margin {return cg_copy(shape);}
    if margin< -5000000000 || margin>5000000000 {return cg_fail("Invalid clearance");}
    let r=cg_abs(margin);let tool=cg_box_bounds(cg_v(-r,-r,-r),cg_v(r,r,r));
    if margin<0 {return cg_minkowski_difference(shape,tool);}
    return cg_minkowski_sum(shape,tool);
}
