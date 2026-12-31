// Loop subdivision on triangle cages. Every edge receives one new ID in
// first-use order. A UV corner can split without opening a geometric seam.
import "cage.flex";

fn cfm_next(k) {if k%3==2 {return k-2;}return k+1;}
fn cfm_prev(k) {if !(k%3) {return k+2;}return k-1;}
fn cfm_corner(c,k) {return load64(cad_cage_face(c,k/3)+8*(k%3));}

// Entries are directed corner numbers + 1. Zero is a boundary half-edge.
fn cfm_twins(c,count) {
    let n=cad_cage_triangles(c)*3;let mask=cg_table_size(n)-1;
    // At the XL triangle budget the half-edge array can occupy 24 MiB.
    // Use the same large, bounded allocation as indexed triangle buffers.
    let bins=cg_zero_words(mask+1);let twins=ct_storage(8*n);
    if !twins || !cg_charge(n) {return 0;}
    let k=0;
    while k<n {store64(twins+8*k,0);k=k+1;}
    k=0;
    while k<n && cg_step() {
        let a=cfm_corner(c,k);let b=cfm_corner(c,cfm_next(k));
        let low=a;let high=b;
        if a>b {low=b;high=a;}
        let key=(low<<24)|high;
        let slot=bins+8*((low*73856093+high*19349663)&mask);let entry=load64(slot);
        while entry && load64(entry)!=key && cg_step() {entry=load64(entry+16);}
        if cg_error {return 0;}
        if !entry {
            store64(slot,cg_v(key,k,load64(slot)));
            store64(count,load64(count)+1);
        }else {
            let other=load64(entry+8);
            if load64(twins+other*8) || cfm_corner(c,other)==a ||
                cfm_corner(c,cfm_prev(other))==cfm_corner(c,cfm_prev(k)) {
                return cg_fail("Loop subdivision needs consistently oriented manifold edges");
            }
            store64(twins+k*8,other+1);store64(twins+other*8,k+1);
        }
        k=k+1;
    }
    if cg_error {return 0;}
    return twins;
}
// Walk the complete fan in order. A boundary fan starts on an unmatched
// outgoing edge and ends on an unmatched incoming edge. Disjoint fans fail.
fn cfm_loop_points(c,twins,points) {
    let n=cad_cage_vertices(c);let info=cg_zero_words(n*2);let k=0;
    while k<cad_cage_triangles(c)*3 && cg_step() {
        let row=info+16*cfm_corner(c,k);
        if !load64(row) || !load64(twins+8*k) {store64(row,k+1);}
        store64(row+8,load64(row+8)+1);k=k+1;
    }
    let i=0;
    while i<n && cg_step() {
        let start=load64(info+16*i)-1;let count=load64(info+16*i+8);
        if start<0 {return cg_fail("Loop subdivision found an unused vertex");}
        let boundary=!load64(twins+8*start);
        let x=0;let y=0;let z=0;let seen=0;let last=start;k=start;
        while seen<count && k>=0 && (!seen || k!=start) && cg_step() {
            last=k;
            let q=cad_cage_point(c,cfm_corner(c,cfm_next(k)));
            x=x+load64(q);y=y+load64(q+8);z=z+load64(q+16);
            seen=seen+1;
            k=load64(twins+8*cfm_prev(k))-1;
        }
        if seen!=count || (boundary && k>=0) || (!boundary && (k!=start || count<3)) {
            return cg_fail("Loop subdivision found a disconnected vertex fan");
        }
        let p=cad_cage_point(c,i);
        if boundary {
            let a=cad_cage_point(c,cfm_corner(c,cfm_next(start)));
            let b=cad_cage_point(c,cfm_corner(c,cfm_prev(last)));
            let v=m_take(24);let j=0;
            while j<24 {
                store64(v+j,loop_round(6*load64(p+j)+load64(a+j)+load64(b+j),8));j=j+8;
            }
            cg_push(points,v);
        }else {
            let w=loop_weight(count);
            cg_push(points,cg_v(loop_vertex(load64(p),count,x,w),loop_vertex(load64(p+8),count,y,w),
                loop_vertex(load64(p+16),count,z,w)));
        }
        i=i+1;
    }
    return !cg_error;
}
fn cfm_split_uv(src,dst) {
    let i=0;
    while i<16 {
        let a=load64(src+i);let b=load64(src+i+16);let c=load64(src+i+32);
        let ab=(a+b+1)/2;let bc=(b+c+1)/2;let ca=(c+a+1)/2;let d=dst+i;
        store64(d,a);store64(d+16,ab);store64(d+32,ca);
        store64(d+48,ab);store64(d+64,b);store64(d+80,bc);
        store64(d+96,ca);store64(d+112,bc);store64(d+128,c);
        store64(d+144,ab);store64(d+160,bc);store64(d+176,ca);
        i=i+8;
    }
    return 1;
}
fn cfm_loop(c) {
    let n=cad_cage_triangles(c);let count=cg_zero_words(1);
    let twins=cfm_twins(c,count);if !twins {return 0;}
    let nv=cad_cage_vertices(c)+load64(count);
    if nv>cg_vertex_limit {return cg_fail("Loop subdivision exceeds the vertex budget");}
    let points=cg_reserve(nv);
    if !cfm_loop_points(c,twins,points) {return 0;}
    let ids=m_take(24*n);let k=0;
    while k<3*n && cg_step() {
        let other=load64(twins+8*k)-1;
        if other<0 || other>k {
            let a=cad_cage_point(c,cfm_corner(c,k));
            let b=cad_cage_point(c,cfm_corner(c,cfm_next(k)));
            let v=m_take(24);
            if other<0 {
                let j=0;
                while j<24 {store64(v+j,loop_round(load64(a+j)+load64(b+j),2));j=j+8;}
            }else {
                let left=cad_cage_point(c,cfm_corner(c,cfm_prev(k)));
                let right=cad_cage_point(c,cfm_corner(c,cfm_prev(other)));
                let j=0;
                while j<24 {
                    store64(v+j,loop_edge(load64(a+j)+load64(b+j),load64(left+j)+load64(right+j)));
                    j=j+8;
                }
                store64(ids+other*8,cg_count(points));
            }
            store64(ids+k*8,cg_count(points));cg_push(points,v);
        }
        k=k+1;
    }
    let uv=0;
    if load64(c+16) {uv=ct_storage(192*n);if !uv {return 0;}}
    let faces=cg_reserve(4*n);let i=0;
    while i<n && !cg_error {
        let t=cad_cage_face(c,i);let e=ids+24*i;
        let ab=load64(e);let bc=load64(e+8);let ca=load64(e+16);
        cg_push_face(faces,cg_v(load64(t),ab,ca));cg_push_face(faces,cg_v(ab,load64(t+8),bc));
        cg_push_face(faces,cg_v(ca,bc,load64(t+16)));cg_push_face(faces,cg_v(ab,bc,ca));
        if uv {cfm_split_uv(load64(c+16)+48*i,uv+192*i);}
        i=i+1;
    }
    if cg_error {return 0;}
    return cg_v(points,faces,uv);
}
fn cad_cage_subdivide(c,levels) {
    if !cfm_valid(c) {return 0;}
    if levels<0 || levels>10 || cad_cage_triangles(c)>(cg_triangle_limit>>(2*levels)) {
        return cg_fail("Loop subdivision exceeds the triangle budget");
    }
    while levels>0 && c {c=cfm_loop(c);levels=levels-1;}
    return c;
}
fn cad_subdivide(shape,levels) {
    if cg_error {return 0;}
    if !cg_count(shape) {return cg_fail("Loop subdivision needs a solid");}
    if !levels {return shape;}
    return cad_cage_solid(cad_cage_subdivide(cad_cage(shape),levels));
}
