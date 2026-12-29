// Numeric JSON input for indexed surfaces and spatial batches. Parse
// directly into CAD buffers, without a separate JSON node per number.
// All lengths, delimiters, indices and coordinate ranges are checked.
import "surface.flex";

fn ci_skip(p) {
    let c=load8(p);
    while c==32 || c==9 || c==10 || c==13 {p=p+1;c=load8(p);}
    return p;
}
fn ci_number(p,dst,mm) {
    let c=load8(p);
    if c<=32 {p=ci_skip(p);c=load8(p);}
    let sign=1;
    if c==45 {sign= -1;p=p+1;c=load8(p);}
    if c<48 || c>57 {return 0;}
    let v=c-48;p=p+1;c=load8(p);
    if !v && c>=48 && c<=57 {return 0;}
    while c>=48 && c<=57 {
        v=v*10+c-48;if v>5000000000 {return 0;}
        p=p+1;c=load8(p);
    }
    if mm {
        if v>5000 {return 0;}
        if c==46 {
            p=p+1;c=load8(p);let places=0;
            while c>=48 && c<=57 {
                if places<6 {v=v*10+c-48;places=places+1;}
                else if c!=48 {return 0;}
                p=p+1;c=load8(p);
            }
            if !places {return 0;}
            while places<6 {v=v*10;places=places+1;}
            if v>5000000000 {return 0;}
        }else {v=v*1000000;}
    }
    store64(dst,sign*v);
    if c<=32 {p=ci_skip(p);}
    return p;
}
// [[ [x,y,z], ... ], [a,b,c, ... ]] with mm positions and zero-based
// triangle indices. The result is one body in the same layout as the
// slicer: XYZ in nm, vertex count, face records, face count, body count.
// Each face has three byte offsets into XYZ followed by its body number.
fn cad_read_indexed(text) {
    if !text {return cg_fail("Missing indexed mesh");}
    let p=ci_skip(text);
    if load8(p)!=91 {return cg_fail("Expected an indexed mesh array");}
    p=ci_skip(p+1);
    if load8(p)!=91 {return cg_fail("Expected mesh vertices");}
    if cg_vertex_limit<4 || cg_triangle_limit<4 {return cg_fail("Mesh exceeds geometry limits");}
    let limit=cg_vertex_limit;
    let vertices=ct_storage(limit*24);if !vertices {return 0;}
    let n=0;p=ci_skip(p+1);
    while load8(p)==91 {
        if n>=limit {return cg_fail("Too many mesh vertices");}
        let v=vertices+n*24;
        p=ci_number(p+1,v,1);
        if !p || load8(p)!=44 {return cg_fail("Invalid mesh X");}
        p=ci_number(p+1,v+8,1);
        if !p || load8(p)!=44 {return cg_fail("Invalid mesh Y");}
        p=ci_number(p+1,v+16,1);
        if !p || load8(p)!=93 {return cg_fail("Invalid mesh Z");}
        n=n+1;p=ci_skip(p+1);
        if load8(p)==44 {
            p=ci_skip(p+1);
            if load8(p)!=91 {return cg_fail("Expected another vertex");}
        }else if load8(p)!=93 {return cg_fail("Expected a vertex delimiter");}
    }
    if n<4 || load8(p)!=93 || !cg_charge(n) {return cg_fail("Expected at least four vertices");}
    p=ci_skip(p+1);
    if load8(p)!=44 {return cg_fail("Missing triangle array");}
    p=ci_skip(p+1);
    if load8(p)!=91 {return cg_fail("Expected flat triangle indices");}
    limit=cg_triangle_limit;
    let faces=ct_storage(limit*32);if !faces {return 0;}
    let count=0;let more=1;
    while more {
        if count>=limit {return cg_fail("Too many mesh triangles");}
        let f=faces+count*32;let k=0;
        while k<24 {
            p=ci_number(p+1,f+k,0);
            if !p || load64(f+k)<0 || load64(f+k)>=n {return cg_fail("Triangle index outside the vertex array");}
            store64(f+k,load64(f+k)*24);
            k=k+8;
            if k<24 && load8(p)!=44 {return cg_fail("Incomplete triangle");}
        }
        store64(f+24,0);count=count+1;more=load8(p)==44;
    }
    if count<4 || load8(p)!=93 || !cg_charge(count*3) {return cg_fail("Expected at least four triangles");}
    p=ci_skip(p+1);
    if load8(p)!=93 || load8(ci_skip(p+1)) {return cg_fail("Unexpected data after triangles");}
    let data=cg_zero_words(8);
    store64(data,vertices);store64(data+8,n);store64(data+16,faces);store64(data+24,count);
    store64(data+32,1);return data;
}
fn cm_read_indexed(text,tolerance) {
    if tolerance<0 {return cg_fail("Repair tolerance must be nonnegative");}
    let data=cad_read_indexed(text);if !data {return 0;}
    let n=load64(data+8);let points=m_take(8*n);
    if !ct_weld_batch(load64(data),n,points) {return 0;}
    let count=load64(data+24);let mesh=ct_mesh(count,0);
    let at=load64(mesh+16);let f=load64(data+16);let end=f+count*32;
    while f<end {
        store64(at,load64(points+load64(f)/3));
        store64(at+8,load64(points+load64(f+8)/3));
        store64(at+16,load64(points+load64(f+16)/3));
        at=at+24;f=f+32;
    }
    store64(mesh,count);return cm_repair(mesh,tolerance);
}
// Flat JSON sequence of [minX,minY,minZ,maxX,maxY,maxZ] words in nm.
// cad_overlap_batch applies the same ordering checks as for handmade rows.
fn cad_read_bounds(text,n) {
    if !text || n<1 || n>262144 || n>cg_vertex_limit {return cg_fail("Invalid box count");}
    if !cg_charge(n*6) {return 0;}
    let p=ci_skip(text);
    if load8(p)!=91 {return cg_fail("Expected a flat bounds array");}
    let boxes=cg_reserve(n);let dst=m_take(n*48);let i=0;
    while i<n {
        store64(load64(boxes+16)+i*8,dst);let stop=dst+48;
        while dst<stop {
            p=ci_number(p+1,dst,0);
            if !p {return cg_fail("Expected integer bounds in nm");}
            dst=dst+8;
            if (dst<stop || i+1<n) && load8(p)!=44 {return cg_fail("Missing box coordinates");}
        }
        i=i+1;
    }
    if load8(p)!=93 || load8(ci_skip(p+1)) {return cg_fail("Unexpected data after bounds");}
    store64(boxes,n);return boxes;
}
