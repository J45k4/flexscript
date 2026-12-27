import "model.flex";
import "topology.flex";
import "batch.flex";
fn cg_edge_map() {
    let map=m_take(16);let bins=m_take(4096*8);let i=0;
    while i<4096 {store64(bins+i*8,0);i=i+1;}store64(map,bins);store64(map+8,0);return map;
}
fn cg_edge_count(edges,a,b) {
    let low=a;let high=b;let direction=1;
    if a>b {low=b;high=a;direction=-1;}
    let bucket=load64(edges)+((low*73856093+high*19349663)&4095)*8;let entry=load64(bucket);
    while entry {
        if !cg_step() {return 0;}
        if load64(entry)==low && load64(entry+8)==high {store64(entry+16,load64(entry+16)+1);store64(entry+24,load64(entry+24)+direction);return 0;}
        entry=load64(entry+32);
    }
    if !cg_step() {return 0;}
    entry=m_take(48);store64(entry,low);store64(entry+8,high);store64(entry+16,1);store64(entry+24,direction);
    store64(entry+32,load64(bucket));store64(bucket,entry);store64(entry+40,load64(edges+8));store64(edges+8,entry);return 0;
}
fn cg_edges_closed(edges) {
    let entry=load64(edges+8);
    while entry && !cg_error {
        if !cg_step() {return 0;}
        if load64(entry+16)!=2 || load64(entry+24)!=0 {return 0;}
        entry=load64(entry+40);
    }
    return !cg_error;
}
fn cg_mesh(source) {
    return cg_tessellate(cg_compile(source));
}
fn cg_tessellate(solids) {
    return cg_tessellate_faces(solids,0);
}
// Mesh coordinates are immutable. Reuse decimal text for repeated planes,
// but give each value its own JSON node and sibling links.
fn ct_json_point(v,texts,mask) {
    let point=m_take(192);store64(point,3);store64(point+8,0);store64(point+16,point+48);
    store64(point+24,0);store64(point+32,0);store64(point+40,point+144);
    let at=point+48;let k=0;
    while k<24 {
        let n=load64(v+k);let slot=texts+(((n>>12)^n^(n>>20))&mask)*16;
        let text=load64(slot+8);
        if !text || load64(slot)!=n {text=cg_decimal(n);store64(slot,n);store64(slot+8,text);}
        store64(at,6);store64(at+8,text);store64(at+16,0);store64(at+24,at+48);
        store64(at+32,0);store64(at+40,0);at=at+48;k=k+8;
    }
    store64(point+168,0);return point;
}
fn ct_dense_array(points,src,n,order) {
    let stride=48;if points {stride=264;}
    let data=m_take(stride*n);
    if points {cp_run(cp_points,cg_v(data,src,ct_digits()),n,1536);}
    else {cp_run(cp_indices,cg_v(data,src,order),n,8192);}
    let result=cg_json_array();let tail=data+stride*(n-1);
    store64(result+16,data);store64(result+40,tail);store64(tail+24,0);
    return result;
}
fn ct_json_indices(mesh,order) {
    if load64(mesh)>=256 && load64(mesh)<=100000 {return ct_dense_array(0,load64(mesh+16),load64(mesh)*3,order);}
    // Append a chain of integer JSON nodes per allocation. Limit each
    // block to 64 KiB so XL meshes also fit the ordinary arena allocator.
    let triangles=cg_json_array();let at=load64(mesh+16);let left=load64(mesh)*3;
    while left {
        let n=left;if n>1362 {n=1362;}
        let first=m_take(n*48);let row=first;let stop=first+n*48;
        while row<stop {
            store64(row,1);store64(row+8,load64(load64(at)+24));store64(row+16,0);
            store64(row+24,row+48);store64(row+32,0);store64(row+40,0);
            row=row+48;at=at+8;
        }
        store64(stop-24,0);cg_json_push(triangles,first);store64(triangles+40,stop-48);
        left=left-n;
    }
    return triangles;
}
// An imported or implicit surface may be welded in a different order
// from first corner appearance. For a single pristine mesh we need a
// permutation, not a second editable copy of all points and triangles.
// Keep the original vertex IDs and bucket links intact. A zero entry
// denotes an unreferenced point, omitted from the exported vertices.
fn ct_output_order(mesh,n,order) {
    let points=cg_reserve(n);let list=load64(points+16);let used=0;
    let at=load64(mesh+16);let end=at+load64(mesh)*24;
    while at<end {
        let v=load64(at);let id=order+8*load64(v+24);
        if !load64(id) {
            store64(list+8*used,v);used=used+1;store64(id,used);
        }
        at=at+8;
    }
    store64(points,used);return points;
}
fn cg_tessellate_faces(solids,map_faces) {
    let output=j_object();let parts=cg_json_array();let all_closed=1;
    let total=0;let i=0;let size=0;
    while i<cg_count(solids) && !cg_error {
        size=size+cg_count(load64(cg_at(solids,i)+24));i=i+1;
    }
    let ready=0;let order=0;let export_points=0;
    if !map_faces && !cg_exchange_facets && cg_count(solids)==1 && size>=256 && size<=cg_triangle_limit {
        let faces=load64(cg_at(solids,0)+24);let tag=load64(faces+24);
        if tag && !load64(tag) && load64(tag+8)<=cg_vertex_limit {
            let mesh=load64(tag+16);let n=load64(tag+8);
            if load64(mesh)==size && load64(mesh+24) && size<=100000 && ct_pristine(faces,mesh,n) {
                if load64(mesh+64) && cg_charge(3*size) {ready=mesh;export_points=load64(mesh+64);}
                else if !cg_error && cg_charge(3*size+n) {
                    ready=mesh;order=cg_zero_words(n);export_points=ct_output_order(mesh,n,order);
                }
            }
        }
    }
    if !ready {cg_vertex_index(cg_table_size(size*2));}i=0;
    let bins=cg_table_size(size);if bins>1024 {bins=1024;}
    let texts=cg_zero_words(bins*2);let mask=bins-1;
    while i<cg_count(solids) && !cg_error {
        let solid=cg_at(solids,i);let spans=0;if map_faces {spans=cg_json_array();}
        let mesh=ready;if !mesh {mesh=ct_index(load64(solid+24),spans);}
        total=total+load64(mesh);
        if total>cg_triangle_limit {
            cg_fail(m_cat("Preview exceeds ",m_cat(m_int(cg_triangle_limit)," triangles; reduce design complexity")));
        }
        if cg_error {cg_j_text(output,"error",cg_error);return output;}
        let item=j_object();
        j_add(item,"id",j_text(load64(solid)));j_add(item,"name",j_text(load64(solid+8)));
        j_add(item,"color",j_text(load64(solid+16)));j_add(item,"triangles",ct_json_indices(mesh,order));
        if spans {j_add(item,"face_spans",spans);}
        let closed=load64(mesh+24);if !closed {all_closed=0;}
        j_add(item,"closed",j_new(5,closed));j_add(item,"volume_mm3",cg_json_number(load64(mesh+40)));
        let bounds=cg_json_array();let box=load64(mesh+32);
        cg_json_push(bounds,ct_json_point(box,texts,mask));cg_json_push(bounds,ct_json_point(box+24,texts,mask));
        j_add(item,"bounds",bounds);cg_json_push(parts,item);i=i+1;
    }
    if cg_error {cg_j_text(output,"error",cg_error);return output;}
    if !export_points {export_points=cg_mesh_vertices;}
    let vertices=0;let n=cg_count(export_points);
    if n>=128 && n<=63000 {
        vertices=ct_dense_array(1,load64(export_points+16),n,0);
    }else {
        vertices=cg_json_array();i=0;
        while i<n {
            cg_json_push(vertices,ct_json_point(cg_at(export_points,i),texts,mask));i=i+1;
        }
    }
    j_add(output,"version",j_number(1));j_add(output,"units",j_text("mm"));
    j_add(output,"geometry",j_text("tessellated CSG"));j_add(output,"triangles",j_number(total));
    j_add(output,"closed",j_new(5,all_closed));j_add(output,"vertices",vertices);
    j_add(output,"parts",parts);return output;
}
fn cg_f32(n,d) {
    if !n {
        return 0;
    }
    let sign=0;
    if n<0 {
        sign=2147483648;
        n=-n;
    }
    let e=0;
    let divisor=d;
    if n>=d {
        while n>=divisor*2 {
            divisor=divisor*2;
            e=e+1;
        }
    }
    else {
        let value=n;
        while value<d {
            value=value*2;
            e=e-1;
        }
    }
    let shift=23-e;
    let numerator=n;
    divisor=d;
    if shift>=0 {
        numerator=n<<shift;
    }
    else {
        divisor=d<<(-shift);
    }
    let mantissa=(numerator+divisor/2)/divisor;
    if mantissa>=16777216 {
        mantissa=mantissa/2;
        e=e+1;
    }
    return sign|((e+127)<<23)|(mantissa&8388607);
}
fn cg_put32(p,n) {
    store8(p,n&255);
    store8(p+1,(n>>8)&255);
    store8(p+2,(n>>16)&255);
    store8(p+3,(n>>24)&255);
    return 0;
}
// Validate again after binary STL float32 quantization. Native nanometre
// vertices can collapse at large coordinates; never export a broken mesh.
fn cg_f32_nm(bits) {
    if !(bits&2147483647) {
        return 0;
    }
    let exponent=((bits>>23)&255)-127;
    let numerator=((bits&8388607)|8388608)*1000000;
    let divisor=1<<(23-exponent);
    let value=(numerator+divisor/2)/divisor;
    if bits&2147483648 {
        value=-value;
    }
    return value;
}
// The mesh owns its coordinates. A caller may build another shape or save
// and reload the JSON before exporting. Use one hash table for exact float32
// identities and reuse the three encoded words in every incident triangle.
fn ct_stl_points(rows) {
    let count=cg_j_count(rows);
    if j_kind(rows)!=3 || count<4 || count>cg_vertex_limit {return 0;}
    let bins=cg_table_size(count*2);let table=cg_zero_words(bins);
    let points=cg_reserve(count);let row=load64(rows+16);
    while row && cg_step() {
        let v=cg_vector(row,0);if cg_error {return 0;}
        let x=cg_f32(load64(v),1000000);let y=cg_f32(load64(v+8),1000000);
        let z=cg_f32(load64(v+16),1000000);
        let h=x*73856093+y*19349663+z*83492791;
        let slot=table+(((h>>21)^(h>>11)^h)&(bins-1))*8;let p=load64(slot);
        while p && (load64(p+32)!=x || load64(p+40)!=y || load64(p+48)!=z) && cg_step() {p=load64(p+56);}
        if !p {
            p=m_take(64);store64(p,cg_f32_nm(x));store64(p+8,cg_f32_nm(y));store64(p+16,cg_f32_nm(z));
            store64(p+24,cg_count(points));store64(p+32,x);store64(p+40,y);store64(p+48,z);
            store64(p+56,load64(slot));store64(slot,p);
        }
        cg_push(points,p);row=load64(row+24);
    }
    return points;
}
fn ct_stl_incident(heads,used,p,face) {
    if !load64(heads+load64(p+24)*8) {cg_push(used,p);}
    return cm_incidence(heads,p,face);
}
fn ct_stl_facets(mesh,bytes,total) {
    let points=ct_stl_points(j_get(mesh,"vertices"));
    let parts=j_get(mesh,"parts");
    if !points || j_kind(parts)!=3 || !load64(parts+16) || cg_error {return 0;}
    let heads=cg_zero_words(cg_count(points));let marks=cg_zero_words(cg_count(points)*2);
    let used=cg_array();let stamp=0;
    let part=load64(parts+16);let done=0;
    while part && !cg_error {
        let indices=j_get(part,"triangles");let count=cg_j_count(indices);
        if j_kind(indices)!=3 || count<12 || count%3 || count/3>total-done || count>16777215/8 {return 0;}
        let triangle=load64(indices+16);
        // Store the triples used by the fan check contiguously, so the
        // overlap pass can also read them in the original facet order.
        let rows=m_take(count*8);let tri=rows;
        while triangle && cg_charge(3) {
            let b_row=load64(triangle+24);let c_row=load64(b_row+24);
            if j_kind(triangle)!=1 || j_kind(b_row)!=1 || j_kind(c_row)!=1 {return 0;}
            let a=cg_at(points,j_value(triangle));let b=cg_at(points,j_value(b_row));
            let c=cg_at(points,j_value(c_row));triangle=load64(c_row+24);
            if !a || !b || !c || a==b || b==c || c==a {return 0;}
            let normal=cg_normal(cg_cross(cg_sub(b,a),cg_sub(c,a)));
            if !normal {return 0;}
            store64(tri,a);store64(tri+8,b);store64(tri+16,c);
            ct_stl_incident(heads,used,a,tri);ct_stl_incident(heads,used,b,tri);ct_stl_incident(heads,used,c,tri);
            tri=tri+24;
            if bytes {
                let at=bytes+84+done*50;let axis=0;
                while axis<3 {
                    cg_put32(at+axis*4,cg_f32(load64(normal+axis*8),1000000000));
                    cg_put32(at+12+axis*4,load64(a+32+axis*8));
                    cg_put32(at+24+axis*4,load64(b+32+axis*8));
                    cg_put32(at+36+axis*4,load64(c+32+axis*8));
                    axis=axis+1;
                }
                store8(at+48,0);store8(at+49,0);
            }
            done=done+1;
        }
        if cg_error {return 0;}
        // Recheck pairing and connectivity after quantization. Parts can
        // reuse the same points, so clear the heads and keep stamps unique.
        let i=0;let disconnected=0;
        while i<cg_count(used) && !cg_error {
            let p=cg_at(used,i);stamp=stamp+1;
            let first=cm_vertex_cycle(heads,marks,p,stamp,0);
            if !first {return 0;}
            if first<0 {disconnected=1;}
            store64(heads+load64(p+24)*8,0);i=i+1;
        }
        if !ct_face_intervals(points,count/3,rows,24) {return 0;}
        if disconnected {return cg_fail("Disconnected surface vertex fan");}
        store64(used,0);part=load64(part+24);
    }
    return !cg_error && done==total;
}
fn cg_stl_valid(mesh) {
    let total=j_integer(mesh,"triangles");
    return total>=4 && total<=cg_triangle_limit && ct_stl_facets(mesh,0,total);
}
fn cg_stl(mesh) {
    let total=j_integer(mesh,"triangles");
    if cg_error || !j_value(j_get(mesh,"closed")) || total<4 || total>cg_triangle_limit {return 0;}
    let size=84+total*50;
    if size>=16777216 {return cg_fail("STL exceeds the 16 MiB arena block limit; export parts separately");}
    let bytes=m_take(size);
    if !ct_stl_facets(mesh,bytes,total) {return 0;}
    let header="Biscuit native Flexscript CAD; tessellated CSG; units millimetres";
    let i=0;
    while load8(header+i) {store8(bytes+i,load8(header+i));i=i+1;}
    while i<80 {store8(bytes+i,0);i=i+1;}
    cg_put32(bytes+80,total);
    let result=m_take(16);store64(result,bytes);store64(result+8,size);
    return result;
}
