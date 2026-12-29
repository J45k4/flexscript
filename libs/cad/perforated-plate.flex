// A perforated panel is built as a continuous skin. Each cell has the
// same aperture, shared borders have no internal walls, and only the four
// outside edges of the entire grid are closed. All dimensions are in mm.
import "math.flex";

fn cpg_axis(config,key,pitch_key,n,length,span) {
    let list=j_get(config,key);let pitch=length/n;let p=0;
    if list {
        if j_kind(list)!=3 || cg_j_count(list)!=n || j_get(config,pitch_key) {
            return cg_fail("Choose pitch or one ordered centre for every plate row or column");
        }
        p=load64(list+16);
    }else if j_get(config,pitch_key) {pitch=cg_number(j_get(config,pitch_key));}
    if pitch<=0 || cg_error {return cg_fail("Plate pitch must be positive");}
    let positions=m_take((2*n+1)*8);store64(positions,0);store64(positions+16*n,length);
    let i=0;let previous=0;
    while i<n && cg_step() {
        let c=(length+(2*i+1-n)*pitch)/2;
        if list {c=cg_number(p);p=load64(p+24);}
        if 2*c<=span+200 || 2*(length-c)<=span+200 || (i && c-previous<=span+200) {
            return cg_fail("Plate openings must be ordered, separated and inside the panel");
        }
        if i {store64(positions+16*i,(previous+c)/2);}
        store64(positions+16*i+8,c);previous=c;i=i+1;
    }
    return positions;
}
fn cpg_pair(x,y,z) {return cg_v(cg_v(x,y,0),cg_v(x,y,z),0);}
fn cpg_wall(shape,p,q) {
    cg_face(shape,load64(p),load64(q),load64(q+8),load64(p+8));return 0;
}
fn cpg_cap(shape,a,b,c) {
    cg_face(shape,load64(a+8),load64(b+8),load64(c+8),0);
    cg_face(shape,load64(c),load64(b),load64(a),0);return 0;
}
// Sample the four arcs just once. A slot has two additional tangents.
fn cpg_rim(radius,dx,dy,steps) {
    let rim=cg_array();let q=0;
    while q<4 && !cg_error {
        let x=dx;let y=dy;
        if q==1 || q==2 {x=-dx;}if q>=2 {y=-dy;}
        let j=0;
        while j<=steps && !cg_error {
            let angle=q*90000+j*90000/steps;
            cg_push(rim,cg_v(x+radius*cg_cos(angle)/1000000,y+radius*cg_sin(angle)/1000000,0));j=j+1;
        }
        q=q+1;
    }
    return rim;
}
fn cpg_cell(out,xs,ys,z,rim,border) {
    let x0=load64(xs);let x1=load64(xs+16);let y0=load64(ys);let y1=load64(ys+16);
    let cx=load64(xs+8);let cy=load64(ys+8);let corners=cg_reserve(4);
    cg_push(corners,cpg_pair(x1,y1,z));cg_push(corners,cpg_pair(x0,y1,z));
    cg_push(corners,cpg_pair(x0,y0,z));cg_push(corners,cpg_pair(x1,y0,z));
    if cg_error {return 0;}
    let n=cg_count(rim)/4;let inner=cg_reserve(n*4);let i=0;
    while i<n*4 && !cg_error {
        let p=cg_at(rim,i);cg_push(inner,cpg_pair(cx+load64(p),cy+load64(p+8),z));i=i+1;
    }
    if !n {
        cpg_cap(out,cg_at(corners,0),cg_at(corners,1),cg_at(corners,2));
        cpg_cap(out,cg_at(corners,0),cg_at(corners,2),cg_at(corners,3));
    }
    let q=0;
    while q<4 && !cg_error {
        let next=(q+1)%4;let a=cg_at(corners,q);let b=cg_at(corners,next);
        if border&(1<<q) {cpg_wall(out,a,b);}
        if n {
            let j=1;let p=cg_at(inner,q*n);
            while j<n && !cg_error {
                let v=cg_at(inner,q*n+j);cpg_cap(out,a,v,p);cpg_wall(out,v,p);p=v;j=j+1;
            }
            if cg_error {return 0;}
            let v=cg_at(inner,next*n);cpg_cap(out,a,b,p);
            if load64(load64(v))!=load64(load64(p)) || load64(load64(v)+8)!=load64(load64(p)+8) {
                cpg_cap(out,b,v,p);cpg_wall(out,v,p);
            }
        }
        q=q+1;
    }
    return !cg_error;
}
fn cg_perforated_plate(config) {
    let size=cg_vector(j_get(config,"size"),0);let width=load64(size);let depth=load64(size+8);let z=load64(size+16);
    let cols=j_integer(config,"columns");let rows=j_integer(config,"rows");
    let diameter=cg_number(j_get(config,"diameter"));let length=diameter;
    if j_get(config,"slotLength") {length=cg_number(j_get(config,"slotLength"));}
    let segments=16;if j_get(config,"segments") {segments=j_integer(config,"segments");}
    if width<10000 || depth<10000 || z<10000 || diameter<10000 || length<diameter
        || (length>diameter && length-diameter<=200) || cg_error {
        return cg_fail("Expected positive panel dimensions and slot length at least its diameter");
    }
    if cols<1 || rows<1 || cols>cg_triangle_limit || rows>cg_triangle_limit
        || cols*rows>cg_triangle_limit/4 || segments<4 || segments%4 || segments>cg_triangle_limit/4 {
        return cg_fail("Plate needs a bounded grid and a positive multiple of four segments");
    }
    let sx=length;let sy=diameter;
    if m_eq(j_string(config,"axis"),"y") {sx=diameter;sy=length;}
    else if j_get(config,"axis") && !m_eq(j_string(config,"axis"),"x") {return cg_fail("Plate slot axis must be x or y");}
    let xs=cpg_axis(config,"xCenters","pitchX",cols,width,sx);if !xs || cg_error {return 0;}
    let ys=cpg_axis(config,"yCenters","pitchY",rows,depth,sy);if !ys || cg_error {return 0;}
    let cells=cols*rows;let skipped=cg_zero_words(cells);let holes=cells;
    let omit=j_get(config,"omit");
    if omit {
        if j_kind(omit)!=3 {return cg_fail("Expected a list of zero-based cell indices");}
        let entry=load64(omit+16);
        while entry && cg_step() {
            let k=j_value(entry);
            if j_kind(entry)!=1 || k<0 || k>=cells || load64(skipped+k*8) {return cg_fail("Invalid or duplicate omitted cell");}
            store64(skipped+k*8,1);holes=holes-1;entry=load64(entry+24);
        }
    }
    let edges=segments;if length>diameter {edges=edges+2;}
    let triangles=holes*(4*edges+8)+(cells-holes)*4+4*(cols+rows);
    let faces=triangles-holes*edges-2*(cols+rows);
    let vertices=2*(holes*edges+(rows+1)*(cols+1));
    if triangles>cg_triangle_limit || vertices>cg_vertex_limit {return cg_fail("Perforated plate exceeds the active mesh budget");}
    let rim=cpg_rim(diameter/2,(sx-diameter)/2,(sy-diameter)/2,segments/4);
    let out=cg_reserve(faces);let i=0;
    while i<cells && !cg_error {
        let x=i%cols;let y=i/cols;let border=0;
        if y==rows-1 {border=border|1;}if !x {border=border|2;}
        if !y {border=border|4;}if x==cols-1 {border=border|8;}
        let shape=rim;if load64(skipped+8*i) {shape=0;}
        if !cpg_cell(out,xs+16*x,ys+16*y,z,shape,border) {return 0;}
        i=i+1;
    }
    if cg_error || cg_count(out)!=faces {return cg_fail("Degenerate plate rim or wall");}
    return out;
}
