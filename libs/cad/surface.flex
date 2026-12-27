// Indexed surface editing. The same weld tolerance and edge rules are used
// by the CAD preview, modifiers and the print/export gate.
import "topology.flex";
import "compute.flex";
import "batch.flex";

// Grow the spatial index only on unanticipated complexity. Typical
// polygons have a few vertices, so use a contiguous initial allocation
// and visit the input once. Preserve the order of the welded points.
fn cm_bulk_points(shape,n) {
    let capacity=n*2;if capacity>cg_vertex_limit {capacity=cg_vertex_limit;}
    cg_vertex_index(cg_table_size(capacity*2));cg_mesh_vertices=cg_reserve(capacity);
    let list=load64(cg_mesh_vertices+16);let pool=m_take(48*capacity);let used=0;
    let start=load64(shape+16);let end=start+n*8;
    while start<end && !cg_error {
        let ring=load64(load64(start));let at=load64(ring+16);let stop=at+load64(ring)*8;
        while at<stop && !cg_error {
            let v=load64(at);let x=load64(v);let y=load64(v+8);let z=load64(v+16);
            let slot=cg_mesh_bins+cg_bin(cg_cell(x),cg_cell(y),cg_cell(z))*8;
            let q=load64(slot);
            // We need the set, not a particular matching vertex. A hit
            // in the first bucket is conclusive even on a cell seam.
            if !q || ((cg_abs(load64(q)-x)>100)|(cg_abs(load64(q+8)-y)>100)|(cg_abs(load64(q+16)-z)>100)) {
                if used>=capacity || (q && load64(q+32)) ||
                    ((((x+2148)&4095)<200) | (((y+2148)&4095)<200) | (((z+2148)&4095)<200)) {
                    store64(cg_mesh_vertices,used);
                    if !cg_weld(v) {return 0;}
                    used=load64(cg_mesh_vertices);
                }else {
                    if !cg_step() {return 0;}
                    q=pool+48*used;
                    store64(q,x);store64(q+8,y);store64(q+16,z);store64(q+24,used);
                    store64(q+32,load64(slot));store64(q+40,0);store64(slot,q);
                    store64(list+8*used,q);used=used+1;
                }
            }
            at=at+8;
        }
        start=start+8;
    }
    store64(cg_mesh_vertices,used);return cg_mesh_vertices;
}
fn cm_vertex_set(shape) {
    if cg_count(shape)>=64 && cg_count(shape)<=8192 && cg_vertex_limit>0 {
        return cm_bulk_points(shape,cg_count(shape));
    }
    let count=cg_count(shape);cg_vertex_index(cg_table_size(count*2));
    if !count {return cg_mesh_vertices;}
    let start=load64(shape+16);let end=start+count*8;
    while start<end && !cg_error {
        let ring=load64(load64(start));let at=load64(ring+16);let stop=at+load64(ring)*8;
        while at<stop && !cg_error {cg_weld(load64(at));at=at+8;}
        start=start+8;
    }
    return cg_mesh_vertices;
}
fn cm_index(shape) {
    cg_vertex_index(cg_table_size(cg_count(shape)*2));
    return ct_index(shape,0);
}
fn cm_normal(a,b,c) {
    let n=cg_triangle_normal(a,b,c);
    // Keep a very thin but nonzero input triangle until its neighbours
    // have been checked. Dropping it unconditionally would open the shell.
    if !n {n=cg_normal(cg_cross(cg_sub(b,a),cg_sub(c,a)));}
    return n;
}
fn cm_face(out,a,b,c,normal) {
    if !normal {return cg_fail("Degenerate surface triangle");}
    let ring=cg_reserve(3);store64(ring,3);let data=load64(ring+16);
    store64(data,a);store64(data+8,b);store64(data+16,c);
    return cg_push(out,cg_v(ring,normal,cg_dot(normal,a)));
}
// Remove repeated triangles in either cyclic order. Opposite copies cancel
// (an internal interface), repeated copies with the same winding coalesce.
fn cm_deduplicate(mesh) {
    let n=load64(mesh);let bins=cg_table_size(n*2);
    // Bound the contiguous rows by both the CAD and arena limits.
    let capacity=n;if capacity>cg_vertex_limit {capacity=cg_vertex_limit;}
    if capacity>16777215/40 {return cg_fail("Surface exceeds the face budget");}
    let saved=m_state();let table=cg_zero_words(bins);let order=m_take(capacity*40);let count=0;
    let data=load64(mesh+16);let i=0;
    while i<n && cg_step() {
        let p=data+i*24;let a=load64(p);let b=load64(p+8);let c=load64(p+16);
        if a!=b && b!=c && c!=a {
            let x=load64(a+24);let y=load64(b+24);let z=load64(c+24);let sign=1;
            if x>y {let tmp=x;x=y;y=tmp;sign= -sign;}
            if y>z {let tmp=y;y=z;z=tmp;sign= -sign;}
            if x>y {let tmp=x;x=y;y=tmp;sign= -sign;}
            let key=(x<<40)|(y<<20)|z;
            let slot=table+((x*73856093+y*19349663+z*83492791)&(bins-1))*8;
            let row=load64(slot);
            while row && load64(row)!=key && cg_step() {row=load64(row+32);}
            if !row {
                if count>=capacity {return cg_fail("Geometry polygon/vertex limit exceeded");}
                row=order+count*40;count=count+1;store64(row,key);store64(row+8,0);store64(row+16,0);
                store64(row+24,0);store64(row+32,load64(slot));store64(slot,row);
            }
            if sign>0 {store64(row+8,p);}else {store64(row+16,p);}
            store64(row+24,load64(row+24)+sign);
        }
        i=i+1;
    }
    if count==n {cg_release(saved);return mesh;}
    let out=ct_mesh(count,0);i=0;
    while i<count && !cg_error {
        let row=order+i*40;let balance=load64(row+24);
        if balance {
            let p=load64(row+8);if balance<0 {p=load64(row+16);}
            let a=load64(p);let b=load64(p+8);let c=load64(p+16);
            ct_triangle(out,a,b,c);
        }
        i=i+1;
    }
    return out;
}
// JSON import for an indexed triangle soup. This deliberately does not
// fabricate STEP provenance or silently fill holes.
fn cm_read(vertices,indices) {
    let n=cg_j_count(vertices);let count=cg_j_count(indices);
    if j_kind(vertices)!=3 || n<4 || n>cg_vertex_limit || j_kind(indices)!=3
        || count<12 || count%3 || count>cg_triangle_limit*3 {
        return cg_fail("Expected bounded XYZ vertices and flat triangle indices");
    }
    cg_vertex_index(cg_table_size(n*2));
    let points=cg_reserve(n);let row=load64(vertices+16);
    while row && !cg_error {
        let point=cg_vector(row,0);
        if !cg_error {cg_push(points,cg_weld(point));}
        row=load64(row+24);
    }
    let mesh=ct_mesh(count/3,0);row=load64(indices+16);
    let data=load64(mesh+16);let i=0;
    while row && cg_step() {
        let id=j_value(row);
        if j_kind(row)!=1 || id<0 || id>=n {return cg_fail("Triangle index outside the vertex array");}
        store64(data+i*8,cg_at(points,id));row=load64(row+24);i=i+1;
    }
    store64(mesh,i/3);return mesh;
}
// Per-vertex incident face list. Faces are [a,b,c,normal,error,trial normal,
// trial error]. A null first vertex marks a deleted face. A collapse only
// moves incidence nodes from the removed vertex to its surviving neighbour.
fn cm_incidence(heads,a,face) {return cm_link_face(heads,a,face,m_take(16));}
fn cm_link_face(heads,a,face,link) {
    let slot=heads+load64(a+24)*8;
    store64(link,face);store64(link+8,load64(slot));store64(slot,link);return 0;
}
// The device sees only tightly packed edge vectors. Returned normals are
// copied into the CAD arena before another dispatch can reuse the buffer.
fn cm_queue_normals(mesh) {
    let n=load64(mesh);let job=cg_compute_prepare(cg_task_normals,n,n*48,n*24);
    if !job {return 0;}
    cp_run(cp_normal_job,cg_v(load64(mesh+16),load64(job),0),n,2048);
    let words=cg_zero_words(8);store64(words,n);
    return cg_compute_enqueue(job,n,1,1,words);
}
fn cm_collect_normals(job,mesh,clean) {
    let out=cg_compute_collect(job);
    // Duplicate removal can change triangle indices. In that case the
    // CPU computes the normals in the order of the surviving triangles.
    if !out || cg_error || mesh!=clean {return 0;}
    let bytes=load64(mesh)*24;
    let normals=m_take(bytes);cg_compute_copy(normals,out,bytes);return normals;
}
fn cm_graph(mesh,normals) {
    if !mesh || cg_error {return 0;}
    let n=load64(mesh);let vertices=cg_count(cg_mesh_vertices);
    if n<4 || n>cg_vertex_limit || n>16777215/56 {return cg_fail("Surface needs a closed solid within the face budget");}
    let heads=cg_zero_words(vertices);let faces=cg_reserve(n);
    let p=load64(mesh+16);let i=0;
    // Keep only accepted faces in the packed prefix used by edge validation.
    let rows=m_take(56*n);let edges=m_take(48*n);let f=rows;
    while i<n && cg_charge(3) {
        let a=load64(p);let b=load64(p+8);let c=load64(p+16);
        let normal=0;
        if normals {
            normal=normals+i*24;
            if !(load64(normal)|load64(normal+8)|load64(normal+16)) {normal=0;}
        }else {normal=cm_normal(a,b,c);}
        if normal {
            let link=edges+i*48;
            store64(f,a);store64(f+8,b);store64(f+16,c);
            store64(f+24,normal);store64(f+32,0);cg_push(faces,f);
            cm_link_face(heads,a,f,link);cm_link_face(heads,b,f,link+16);cm_link_face(heads,c,f,link+32);
            f=f+56;
        }
        p=p+24;i=i+1;
    }
    if cg_error {return 0;}
    if cg_count(faces)<4 {return cg_fail("Surface needs a closed solid within the face budget");}
    // At a, each face (a,b,c) gives a successor b -> c. A cycle using
    // every incident face visits each neighbour once as b and once as c,
    // proving both opposite edge traversals without a separate pair table.
    // Negative stamps keep these marks distinct from contraction trials.
    let marks=cg_zero_words(vertices*2);let disconnected=0;i=0;
    while i<vertices {
        if load64(heads+i*8) {
            let first=cm_vertex_cycle(heads,marks,cg_at(cg_mesh_vertices,i),-1-i,1);
            if !first {return 0;}
            if first<0 {disconnected=1;}
        }
        i=i+1;
    }
    let saved=m_state();let done=0;
    if n==load64(faces) && n>=256 && n<=100000 && vertices<=65536 && vertices<=4*n
        && cg_work+3*n+vertices<cg_work_limit && cm_dense_box(cg_mesh_vertices) {
        if !cg_charge(3*n+vertices) {return 0;}
        let lines=m_take(16*n);
        cp_run(cp_line_job,cg_v(load64(mesh+16),lines,0),n,1024);
        done=cm_dense_intervals(lines,n,load64(cg_mesh_vertices+16));
    }
    if !done && !ct_face_intervals(cg_mesh_vertices,cg_count(faces),rows,56) {
        return cg_fail("Surface has overlapping edge segments");
    }
    cg_release(saved);
    if disconnected {return cg_fail("Disconnected surface vertex fan");}
    return cg_v(heads,faces,marks);
}
// The STL predicate returns false for unpaired edges without setting
// a geometry error. Constructing or editing a surface needs a diagnostic.
fn cm_unpaired(report) {
    if report {return cg_fail("Surface must have exactly two opposite triangles per edge");}
    return 0;
}
// A short cycle can coexist with an open chain. Check the remaining
// incoming edges for an opposite traversal before diagnosing a split
// fan. Outgoing edges are already unique at each endpoint.
fn cm_incoming_paired(heads,marks,a,stamp) {
    let link=load64(heads+load64(a+24)*8);
    while link && cg_step() {
        let f=load64(link);
        if load64(f) {
            let c=load64(f+16);
            if c==a {c=load64(f+8);}
            else if load64(f+8)==a {c=load64(f);}
            if load64(marks+load64(c+24)*16)!=stamp {return 0;}
        }
        link=load64(link+8);
    }
    return !cg_error;
}
// Return the first neighbour in the cycle, zero for an empty or open fan,
// or -1 to defer a disconnected fan until all edges and overlaps pass.
fn cm_vertex_cycle(heads,marks,a,stamp,report_pairs) {
    return cm_visit_cycle(heads,marks,a,stamp,report_pairs,0);
}
// Save oriented incidences for the duration of a contraction trial.
// A successful edit ends the trial, so no stale fan can be reused.
fn cm_visit_cycle(heads,marks,a,stamp,report_pairs,fan) {
    let previous=heads+load64(a+24)*8;
    let link=load64(previous);let first=0;let degree=0;
    while link && cg_step() {
        let f=load64(link);
        if load64(f) {
            let b=load64(f+8);let c=load64(f+16);
            if b==a {b=c;c=load64(f);}
            else if c==a {c=b;b=load64(f);}
            let mark=marks+load64(b+24)*16;
            if load64(mark)==stamp {return cm_unpaired(report_pairs);}
            if fan {
                if degree==load64(fan+8) {
                    let cap=degree*2;if cap>16777215/56 {cap=16777215/56;}
                    if cap<=degree {return cg_fail("Surface exceeds the face budget");}
                    let data=m_take(24*cap);bytes_copy(data,load64(fan+16),24*degree);
                    store64(fan+8,cap);store64(fan+16,data);
                }
                let row=load64(fan+16)+24*degree;
                store64(row,f);store64(row+8,b);store64(row+16,c);
            }
            store64(mark,stamp);store64(mark+8,c);first=b;degree=degree+1;
            previous=link+8;
        }else {
            // A deleted face cannot reappear. Subsequent trials on this
            // fan need only follow the live incidences in their old order.
            store64(previous,load64(link+8));
        }
        link=load64(link+8);
    }
    if !degree || cg_error {return 0;}
    // cm_graph has checked every initial cycle. A successful collapse
    // joins two open paths at exactly two common neighbours, with no
    // shared edge (cm_link_condition). This keeps each link a cycle.
    if fan {store64(fan,degree);return first;}
    let b=first;let count=0;
    while b && count<degree && !cg_error {
        let mark=marks+load64(b+24)*16;
        if load64(mark)!=stamp {return cm_unpaired(report_pairs);}
        b=load64(mark+8);count=count+1;
        if b==first && count<degree {
            if !cm_incoming_paired(heads,marks,a,stamp) {return cm_unpaired(report_pairs);}
            return -1;
        }
    }
    if b!=first {return cm_unpaired(report_pairs);}
    return first;
}
fn cm_link_condition(heads,marks,b,stamp) {
    let link=load64(heads+load64(b+24)*8);let common=0;
    while link && cg_step() {
        let f=load64(link);
        if load64(f) {
            let u=load64(f+8);let v=load64(f+16);
            if u==b {u=v;v=load64(f);}
            else if v==b {v=u;u=load64(f);}
            let mark=marks+load64(u+24)*16;
            if load64(mark)==stamp {
                common=common+1;
                // The two links may share vertices, never an edge. In
                // particular don't contract a tetrahedron to a double face.
                if load64(mark+8)==v {return 0;}
                let other=marks+load64(v+24)*16;
                if load64(other)==stamp && load64(other+8)==u {return 0;}
            }
        }
        link=load64(link+8);
    }
    return common==2 && !cg_error;
}
fn cm_trial(heads,marks,a,b,stamp,tolerance,fan) {
    let start=load64(fan+16);let link=start;let end=start+24*load64(fan);
    let x=load64(b)-load64(a);let y=load64(b+8)-load64(a+8);let z=load64(b+16)-load64(a+16);
    let far=x< -1000000000 || x>1000000000 || y< -1000000000 || y>1000000000 || z< -1000000000 || z>1000000000;
    let delta=0;if far {delta=cg_v(x,y,z);}
    // First reject moves that would cross any incident plane. Only
    // surviving moves need a normal and a signed area test per face.
    let pending=0;
    while link<end {
        pending=pending+1;
        let f=load64(link);
        let n=load64(f+24);let d=0;
        if far {d=cg_abs(cg_dot(n,delta));}
        else {d=cg_abs(load64(n)*x+load64(n+8)*y+load64(n+16)*z)/1000000000;}
        if d+load64(f+32)>tolerance && load64(link+8)!=b && load64(link+16)!=b {
            cg_charge(pending);return 0;
        }
        store64(f+48,d);
        if pending==256 {if !cg_charge(pending) {return 0;}pending=0;}
        link=link+24;
    }
    if pending && !cg_charge(pending) {return 0;}
    link=start;
    while link<end && cg_step() {
        let f=load64(link);
        if (load64(link+8)!=b)&(load64(link+16)!=b) {
            let prior=load64(f+24);let budget=load64(f+32);let d=load64(f+48);
            let u=load64(link+8);let v=load64(link+16);
            let normal=cg_triangle_normal(b,u,v);
            // Normal components cannot exceed 1e9, so this dot product
            // and the small displacement below both fit one signed word.
            if !normal {return 0;}
            let nx=load64(normal);let ny=load64(normal+8);let nz=load64(normal+16);
            if nx*load64(prior)+ny*load64(prior+8)+nz*load64(prior+16)<1000000000 {return 0;}
            let change=0;
            if far {change=cg_abs(cg_dot(normal,delta));}
            else {change=cg_abs(nx*x+ny*y+nz*z)/1000000000;}
            if change>d {d=change;}
            if d+budget>tolerance {return 0;}
            store64(f+40,normal);store64(f+48,d+budget);
        }
        link=link+24;
    }
    // A neighbouring fan can change independently. Retry a rejection
    // based on the link condition even when a's own planes stay fixed.
    if !cm_link_condition(heads,marks,b,stamp) {return -1;}
    return 1;
}
fn cm_collapse(heads,a,b,blocked) {
    let from=heads+load64(a+24)*8;let to=heads+load64(b+24)*8;
    let link=load64(from);store64(from,0);
    while link {
        let next=load64(link+8);let f=load64(link);
        if load64(f) {
            store8(blocked+load64(load64(f)+24),0);
            store8(blocked+load64(load64(f+8)+24),0);
            store8(blocked+load64(load64(f+16)+24),0);
            if load64(f)==b || load64(f+8)==b || load64(f+16)==b {store64(f,0);}
            else {
                if load64(f)==a {store64(f,b);}
                else if load64(f+8)==a {store64(f+8,b);}
                else {store64(f+16,b);}
                store64(f+24,load64(f+40));store64(f+32,load64(f+48));
                store64(link+8,load64(to));store64(to,link);
            }
        }
        link=next;
    }
    return 0;
}
fn cm_contract(graph,tolerance) {
    let heads=load64(graph);let marks=load64(graph+16);let changed=1;let stamp=0;
    let vertices=cg_count(cg_mesh_vertices);
    let blocked=cg_zero_words((vertices+7)/8);let fan=cg_v(0,32,m_take(24*32));
    while changed && !cg_error {
        changed=0;let i=0;
        while i<vertices && !cg_error {
            // Plane, winding and cycle checks depend only on this fan.
            // cm_collapse invalidates every vertex touching a changed
            // face. Link failures still retry after a neighbouring change.
            let a=load64(load64(cg_mesh_vertices+16)+i*8);let first=0;stamp=stamp+1;
            if !load8(blocked+i) && load64(heads+i*8) {first=cm_visit_cycle(heads,marks,a,stamp,1,fan);}
            let b=first;
            if b {
                store8(blocked+i,1);
                while b && !cg_error {
                    let trial=cm_trial(heads,marks,a,b,stamp,tolerance,fan);
                    if trial>0 {
                        cm_collapse(heads,a,b,blocked);changed=1;b=0;
                    }else {
                        if trial<0 {store8(blocked+i,0);}
                        b=load64(marks+load64(b+24)*16+8);if b==first {b=0;}
                    }
                }
            }
            i=i+1;
        }
    }
    return !cg_error;
}
// A skewed partition, resource limit or unavailable pool takes the
// exact serial path. No probabilistic acceptance of overlapping edges.
fn cm_repeated_lines(rows,n) {
    if n<16 || n>100000 || cp_width<1 || cp_width>32 {return -1;}
    // Header, 16 cache-line-sized result slots, then 16 private
    // (cursor, end) pairs per logical lane. A zero result means retry.
    let ctx=cg_zero_words(136+cp_width*32);
    let width=cp_width;let stride=(3*n/(16*width)+16)*8;
    let bins=cg_table_size(4*n)/16;let limit=(n/16+1)*8;
    let arena=m_take(16*width*stride+128*bins+limit*16);
    store64(ctx,rows);store64(ctx+8,arena);arena=arena+16*width*stride;
    store64(ctx+16,stride);store64(ctx+24,width);
    store64(ctx+32,arena);store64(ctx+40,bins);
    let hits=arena+128*bins;store64(ctx+48,hits);store64(ctx+56,limit);
    if cp_run(cp_shard_job,ctx,2*n,1024)!=width {return -1;}
    let i=0;
    while i<width {
        if !load64(ctx+1096+i*256) {return -1;}
        i=i+1;
    }
    cp_run(cp_repeats_job,ctx,16,1);
    i=0;let count=0;let total=0;
    while i<16 {
        let end=load64(ctx+64+i*64);if !end {return -1;}
        total=total+load64(ctx+72+i*64);
        count=count+(end-(hits+i*limit));i=i+1;
    }
    if total*2!=3*n || count>n*4 {return -1;}
    i=0;let dst=rows;
    while i<16 {
        let src=hits+i*limit;let len=load64(ctx+64+i*64)-src;
        cg_compute_copy(dst,src,len);dst=dst+len;i=i+1;
    }
    return count/8;
}
// Keep a single representative of each supporting line. Every
// subsequent collinear segment joins its exact non-overlapping run
// index. Distinct lines with the same hash continue probing.
fn cm_dense_intervals(rows,n,vertices) {
    let items=2*n;let expected=3*n;let target=n*2;if n>=8192 {target=n*4;}
    // The small per-bucket tables improve locality even on one lane.
    if cp_hook && n>=8192 {
        let saved=m_state();
        let hits=cm_repeated_lines(rows,n);
        cg_release(saved);
        if hits>=0 {
            if !hits {return 1;}
            items=hits;expected=2*hits;target=hits*4;
        }
    }
    let bins=cg_table_size(target);let mask=bins-1;
    let table=cg_zero_words(bins);let end=rows+8*items;let count=0;let steps=0;
    let runs=cg_zero_words(bins);
    while rows<end {
        let value=load64(rows);
        if value {
            count=count+1;
            let hash=value>>32;let slot=table+((hash^(hash>>15))&mask)*8;
            let other=load64(slot);
            while other && (other>>32!=hash || !ct_same_line(load64(vertices+((value>>16)&65535)*8),
                load64(vertices+(value&65535)*8),load64(vertices+((other>>16)&65535)*8),
                load64(vertices+(other&65535)*8),(hash&3)*8)) {
                slot=slot+8;if slot==table+bins*8 {slot=table;}
                other=load64(slot);steps=steps+1;
                if steps>n*2 {return 0;}
            }
            if other {
                let k=(hash&3)*8;
                let x=load64(load64(vertices+((value>>16)&65535)*8)+k);
                let y=load64(load64(vertices+(value&65535)*8)+k);
                let a=load64(load64(vertices+((other>>16)&65535)*8)+k);
                let b=load64(load64(vertices+(other&65535)*8)+k);
                if !ct_join_runs(runs+(slot-table),a,b,x,y) {return 0;}
            }else {store64(slot,value);}
        }
        rows=rows+8;
    }
    return count*2==expected;
}
fn cm_dense_box(points) {
    let list=load64(points+16);let end=list+load64(points)*8;
    let a=1000000001;let b=a;let c=a;let d= -a;let e=d;let f=d;
    while list<end {
        let p=load64(list);let x=load64(p);let y=load64(p+8);let z=load64(p+16);
        if x<a {a=x;}if x>d {d=x;}
        if y<b {b=y;}if y>e {e=y;}
        if z<c {c=z;}if z>f {f=z;}
        list=list+8;
    }
    if a< -1000000000 || b< -1000000000 || c< -1000000000 || d>1000000000 || e>1000000000 || f>1000000000
        || d-a>1000000000 || e-b>1000000000 || f-c>1000000000 {return 0;}
    let box=m_take(48);store64(box,a);store64(box+8,b);store64(box+16,c);
    store64(box+24,d);store64(box+32,e);store64(box+40,f);return box;
}
// The small per-lane table covers ordinary triangulations. Check the
// occasional large fan in linear time with a shared direct-address
// table. Only the owner runs this pass, after joining the worker jobs.
fn cm_large_fans(heads,links,spill,marks) {
    while spill {
        let head=load64(heads+(spill-1)*8);let link=head&4294967295;
        let stamp=spill<<32;let first=0;let degree=0;
        while link {
            let item=load64(links+8*link);let b=(item>>16)&65535;
            let mark=marks+8*b;
            if (load64(mark)>>32)==spill {return 0;}
            store64(mark,stamp|(item&65535));first=b;
            degree=degree+1;link=item>>32;
        }
        let b=first;
        while degree {
            let item=load64(marks+8*b);
            if (item>>32)!=spill {return 0;}
            b=item&65535;degree=degree-1;
            if b==first && degree {return 0;}
        }
        if b!=first {return 0;}
        spill=head>>32;
    }
    return 1;
}
// Check topology without allocating a mutable collapse graph. Each link
// packs two 16-bit vertex numbers and the next incident corner index.
fn cm_paired(mesh) {
    let n=load64(mesh);let count=cg_count(cg_mesh_vertices);
    if n<256 || n>cg_vertex_limit || n>100000 || count>65536 || !cg_charge(9*n) {return 0;}
    // The proof returns a boolean. Reclaim its corner lists before
    // allocating the edge tables and materializing the surface.
    let saved=m_state();let ok=cm_check_fans(mesh,n,count);cg_release(saved);return ok;
}
fn cm_check_fans(mesh,n,count) {
    let heads=cg_zero_words(count);let links=m_take(8+24*n);
    let at=load64(mesh+16);let end=at+24*n;let k=1;
    while at<end {
        let a=load64(load64(at)+24);let b=load64(load64(at+8)+24);let c=load64(load64(at+16)+24);
        if a==b || b==c || c==a {return 0;}
        let row=links+8*k;
        store64(row,(load64(heads+8*a)<<32)|(b<<16)|c);store64(heads+8*a,k);
        store64(row+8,(load64(heads+8*b)<<32)|(c<<16)|a);store64(heads+8*b,k+1);
        store64(row+16,(load64(heads+8*c)<<32)|(a<<16)|b);store64(heads+8*c,k+2);
        at=at+24;k=k+3;
    }
    let ctx=m_take(64+cp_width*2112);store64(ctx,heads);store64(ctx+8,links);
    let lanes=cp_run(cp_fan_job,ctx,count,1024);let i=0;
    let marks=0;
    while i<lanes {
        let entry=ctx+64+i*2112;
        if !load64(entry) {return 0;}
        let spill=load64(entry+8);
        if spill {
            if !marks {marks=cg_zero_words(count);}
            if !cm_large_fans(heads,links,spill,marks) {return 0;}
        }
        i=i+1;
    }
    return 1;
}
// Only for a known closed, paired mesh with distinct points and no
// unreferenced vertices. Recheck all geometry-dependent invariants.
fn cm_dense_surface(mesh,ordered,grid) {
    let n=load64(mesh);let count=cg_count(cg_mesh_vertices);
    if n<256 || n>cg_vertex_limit || n>100000 || count>65536 || cg_error {return 0;}
    let box=cm_dense_box(cg_mesh_vertices);if !box {return 0;}
    if !cg_charge(n*7) {return 0;}
    let source=load64(mesh+16);
    // A wide CPU can fuse normals into the face pass. For order-preserving
    // deformations we measured about 50 ns saved per triangle on one CPU.
    // Account for that smaller saving until a cold queue pays for itself.
    // Once the threshold is reached, prepare sees the accrued credit and
    // does not add a second estimate. A live queue can overlap validation.
    let job=0;
    if cg_compute_mode==1 && !cg_compute_device
        && (cp_width>=6 || (ordered && !cg_compute_worth(cg_task_normals,n,50/cp_width))) {
        cg_compute_cpu=cg_compute_cpu+1;
    }
    else {job=cm_queue_normals(mesh);}
    let ok=grid;
    if !ok {
        // The outstanding job owns its input and output buffers outside
        // this scope. No edge or interval pointer escapes the check.
        let saved=m_state();
        let edges=m_take(n*16);
        cp_run(cp_line_job,cg_v(source,edges,0),n,1024);
        ok=cm_dense_intervals(edges,n,load64(cg_mesh_vertices+16));
        cg_release(saved);
    }
    let normals=cm_collect_normals(job,mesh,mesh);
    // Unexpected geometry must still pass the ordinary graph. It can
    // remove degenerate faces before reporting a more specific error.
    if !ok && !ct_face_intervals(cg_mesh_vertices,n,source,24) {return 0;}
    let scalar=!normals;if scalar {normals=m_take(n*24);}
    let out=cg_reserve(n);store64(out,n);
    let ctx=m_take(64+32*64);store64(ctx,source);store64(ctx+8,m_take(n*80));
    store64(ctx+16,load64(out+16));store64(ctx+24,normals);store64(ctx+32,load64(box));
    store64(ctx+40,scalar);
    if scalar {store64(ctx+48,cp_normal_table());}
    let lanes=cp_run(cp_face_job,ctx,n,1024);
    let k=0;let sum=0;let carry=0;
    while k<lanes {
        let lane=ctx+64+k*64;
        if !load64(lane) {return 0;}
        sum=sum+load64(lane+8);carry=carry+load64(lane+16);k=k+1;
    }
    let volume=sum+(carry+3000)/6000;
    if carry<0 {volume=sum+(carry-3000)/6000;}
    if volume<=0 {return cg_fail("Surface needs positive outward volume");}
    store64(mesh+24,1);store64(mesh+32,box);store64(mesh+40,volume);ct_snapshot(mesh);
    if ordered {store64(mesh+64,cg_mesh_vertices);}
    store64(out+24,cg_v(0,count,mesh));
    if m_now()>cg_deadline {return cg_fail("Geometry build exceeded its time budget");}
    return out;
}
fn cm_finish(mesh,tolerance) {
    if !mesh || cg_error {return 0;}
    if tolerance>5000000000 {return cg_fail("Simplification tolerance exceeds 5000 mm");}
    // Duplicate lookup uses only vertex IDs. Run it on the CPU while
    // the GPU calculates normals, then always fence before reading them.
    let job=0;
    if load64(mesh)>=4 && load64(mesh)<=cg_vertex_limit && load64(mesh)<=16777215/56 {
        job=cm_queue_normals(mesh);
    }
    let clean=cm_deduplicate(mesh);
    let normals=cm_collect_normals(job,mesh,clean);
    let graph=cm_graph(clean,normals);if !graph {return 0;}
    if tolerance>=0 && !cm_contract(graph,tolerance) {return 0;}
    let faces=load64(graph+8);let out=cg_reserve(cg_count(faces));let checked=ct_mesh(cg_count(faces),0);let i=0;
    while i<cg_count(faces) && !cg_error {
        let f=cg_at(faces,i);
        if load64(f) {
            cm_face(out,load64(f),load64(f+8),load64(f+16),load64(f+24));
            ct_triangle(checked,load64(f),load64(f+8),load64(f+16));
        }
        i=i+1;
    }
    if cg_error {return 0;}
    let box=cg_shape_bounds(out);let volume=ct_volume(checked,box);
    if volume<=0 {return cg_fail("Surface needs positive outward volume");}
    store64(checked+24,1);store64(checked+32,box);store64(checked+40,volume);
    // Retain the checked triangles as long as every face stays intact.
    if tolerance<0 {ct_snapshot(checked);}
    store64(out+24,cg_v(0,cg_count(cg_mesh_vertices),checked));
    return out;
}
// Detach the compact edit input from the much larger boundary, split
// search, and triangulation scratch before constructing the collapse
// graph. Preserve the original point IDs, including unused vertices.
fn cm_edit(shape,tolerance) {
    let count=cg_count(shape);
    let compact=count>=64 && count<=8192 && cg_vertex_limit>0 && cg_vertex_limit<=131072;
    let saved=0;if compact {saved=m_state();m_fresh();}
    cg_vertex_index(cg_table_size(count*2));
    let mesh=ct_build_index(shape,0,0);
    if !compact {return cm_finish(mesh,tolerance);}
    if cg_error || !mesh {
        // Retain the diagnostic and its arena under the original reset mark.
        let page=m_blocks;
        while load64(page) {page=load64(page);}
        store64(page,load64(saved));return 0;
    }
    let blocks=m_state();m_restore(saved);
    let points=cg_mesh_vertices;let total=load64(points);
    let src=load64(points+16);let n=load64(mesh);let packed=ct_mesh(n,0);
    cg_vertex_index(cg_mesh_bin_mask+1);cg_mesh_vertices=cg_reserve(total);
    store64(cg_mesh_vertices,total);
    let dst=load64(cg_mesh_vertices+16);let pool=m_take(48*total);
    let i=0;
    while i<total {
        let v=load64(src+i*8);let p=pool+48*i;
        store64(p,load64(v));store64(p+8,load64(v+8));store64(p+16,load64(v+16));
        store64(p+24,i);let slot=cg_vertex_bucket(p);
        store64(p+32,load64(slot));store64(p+40,0);store64(slot,p);
        store64(dst+8*i,p);i=i+1;
    }
    let at=load64(mesh+16);let end=at+24*n;dst=load64(packed+16);
    while at<end {
        store64(dst,pool+48*load64(load64(at)+24));at=at+8;dst=dst+8;
    }
    store64(packed,n);m_free_state(blocks);
    return cm_finish(packed,tolerance);
}
fn cg_cleanup(shape) {return cm_edit(shape,-1);}
fn cg_simplify(shape,tolerance) {
    if tolerance<0 {return cg_fail("Simplification tolerance must be nonnegative");}
    return cm_edit(shape,tolerance);
}
fn cg_repair(vertices,indices,tolerance) {
    if tolerance<0 {return cg_fail("Repair tolerance must be nonnegative");}
    return cm_repair(cm_read(vertices,indices),tolerance);
}
fn cm_repair(mesh,tolerance) {
    if !mesh || cg_error {return 0;}
    if tolerance {return cm_finish(mesh,tolerance);}
    let shape=0;
    // A single cycle over distinct neighbours at every vertex excludes
    // both duplicate windings and opposite face pairs. Otherwise retain
    // the repair graph's deduplication and its full diagnostics.
    if load64(mesh)*32+cg_work<=cg_work_limit && cm_paired(mesh) {
        shape=cm_dense_surface(mesh,0,0);
    }
    if !shape && !cg_error {shape=cm_finish(mesh,-1);}
    // Keep an immutable, first-corner index alongside the import. The
    // mutable surface stays in its original vertex and triangle order.
    if shape && !cg_error && cg_count(shape)>=256 {
        let tag=load64(shape+24);let source=load64(tag+16);let n=load64(tag+8);
        if load64(source+56) && cg_work+load64(source)*3+n<=cg_work_limit {
            store64(source+72,ct_reindex(source,n,1));
            if cg_error {return 0;}
        }
    }
    return shape;
}
