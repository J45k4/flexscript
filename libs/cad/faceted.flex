// Closed triangular faceted data in part-local millimetres. No exchange
// parser or untrusted file access is needed by the native CAD evaluator.
import "topology.flex";

fn cf_hex(text) {
    if m_len(text)!=64 {return 0;}
    let i=0;
    while i<64 {
        let c=load8(text+i);
        if !(c>=48 && c<=57) && !(c>=97 && c<=102) {return 0;}
        i=i+1;
    }
    return 1;
}

// Use the very same spatial hash and 100 nm weld cube as tessellation.
// The indexed input must already have one distinct vertex per index.
fn cf_cell(point) {
    let before=cg_count(cg_mesh_vertices);
    if !cg_weld(point) {return 0;}
    if cg_count(cg_mesh_vertices)==before {
        return cg_fail("Faceted vertices must be distinct at native weld tolerance");
    }
    return 1;
}
fn cf_points(rows) {
    let n=cg_j_count(rows);
    if j_kind(rows)!=3 || n<4 || n>cg_vertex_limit {
        return cg_fail("Faceted vertex count outside the active mesh budget");
    }
    let old=cg_mesh_vertices;let bins=cg_mesh_bins;let mask=cg_mesh_bin_mask;
    cg_vertex_index(cg_table_size(n*2));cg_mesh_vertices=cg_reserve(n);
    let row=load64(rows+16);
    while row && !cg_error {
        cf_cell(cg_vector(row,0));
        row=load64(row+24);
    }
    let points=cg_mesh_vertices;
    cg_mesh_vertices=old;cg_mesh_bins=bins;cg_mesh_bin_mask=mask;
    return points;
}

// Pair half-edges in a bounded table. Half-edge indices are one-based;
// next/prior in the same face follow from the triangle ordering.
fn cf_pair(table,halves,half,a,b) {
    let lo=a;let hi=b;
    if a>b {lo=b;hi=a;}
    // Chained buckets use full vertex indices. A packed 16-bit edge key
    // would alias distinct edges in detailed bodies.
    let h=lo*73856093+hi*19349663;
    let slot=table+16+((h^(h>>16))&load64(table))*8;
    let links=load64(table+8);let twin=load64(slot);
    while twin && cg_step() {
        let next=twin+1;if !(twin%3) {next=twin-2;}
        let u=load64(halves+twin*16);let v=load64(halves+next*16);
        if (u==a && v==b) || (u==b && v==a) {
            if load64(halves+twin*16+8) || u==a {
                return cg_fail("Faceted edges must pair once in opposite directions");
            }
            store64(halves+twin*16+8,half);
            store64(halves+half*16+8,twin);
            return 1;
        }
        twin=load64(links+twin*8);
    }
    if cg_error {return 0;}
    store64(links+half*8,load64(slot));store64(slot,half);
    return 1;
}

fn cf_links(halves,incidence,count,half_count) {
    let i=1;
    while i<=half_count {
        if !load64(halves+i*16+8) {return cg_fail("Faceted body has an open edge");}
        i=i+1;
    }
    // Each vertex must have one closed fan. Pairing edges alone also admits
    // two disconnected surface fans touching at the same vertex.
    i=0;
    while i<count && !cg_error {
        let first=load64(incidence+i*16);let expected=load64(incidence+i*16+8);
        if !first {return cg_fail("Faceted body has an unused vertex");}
        let current=first;let walked=0;let closed=0;
        while walked<expected && !closed && !cg_error {
            cg_step();
            let prior=current+2;
            if (current-1)%3 {prior=current-1;}
            current=load64(halves+prior*16+8);
            walked=walked+1;
            if current==first {closed=1;}
        }
        if !closed || walked!=expected {return cg_fail("Faceted vertex does not have one manifold face fan");}
        i=i+1;
    }
    return !cg_error;
}

fn cf_connected(halves,faces) {
    let queue=cg_array();
    let seen=m_take(faces*8);let i=0;
    while i<faces {store64(seen+i*8,0);i=i+1;}
    cg_push_face(queue,1);store64(seen,1);i=0;
    while i<cg_count(queue) && !cg_error {
        let face=cg_at(queue,i)-1;
        let edge=1;
        while edge<=3 && !cg_error {
            let twin=(load64(halves+(face*3+edge)*16+8)-1)/3;
            if !load64(seen+twin*8) {store64(seen+twin*8,1);cg_push_face(queue,twin+1);}
            edge=edge+1;
        }
        i=i+1;
    }
    if cg_count(queue)!=faces {return cg_fail("Expected one connected faceted shell per shape");}
    return !cg_error;
}

fn cf_solid(node) {
    let out=cg_array();
    let source=j_get(node,"import");
    if source && (j_kind(source)!=4 || !m_eq(j_string(source,"format"),"step-faceted-v1") || !cf_hex(j_string(source,"sha256"))
        || j_integer(source,"entity")<1 || j_integer(source,"entity")>999999999
        || !m_len(j_string(source,"file")) || m_len(j_string(source,"file"))>160
        || !m_len(j_string(source,"name")) || m_len(j_string(source,"name"))>96) {
        cg_fail("A faceted import needs its STEP source name, entity and SHA-256");return out;
    }
    let points=cf_points(j_get(node,"vertices"));
    if cg_error {return out;}
    let count=cg_count(points);
    let triangles=j_get(node,"triangles");
    let half_count=cg_j_count(triangles);
    if j_kind(triangles)!=3 || half_count<12 || half_count%3
        || half_count/3>cg_triangle_limit {
        cg_fail("Expected flat triangle indices within the active mesh budget");return out;
    }
    if !cg_charge(half_count) {return out;}
    let mesh=ct_mesh(half_count/3,0);
    let scratch=m_state();
    let halves=ct_storage((half_count+1)*16);
    let bins=cg_table_size(half_count);let table=cg_zero_words(bins+2);
    store64(table,bins-1);store64(table+8,ct_storage((half_count+1)*8));
    let incidence=cg_zero_words(count*2);
    let row=load64(triangles+16);
    let i=1;
    while row && !cg_error {
        let point=j_value(row);
        if j_kind(row)!=1 || point<0 || point>=count {cg_fail("Faceted triangle indices must name existing vertices");return out;}
        store64(halves+i*16,point);store64(halves+i*16+8,0);
        let slot=incidence+point*16;
        store64(slot,i);store64(slot+8,load64(slot+8)+1);
        i=i+1;row=load64(row+24);
    }
    i=1;
    while i<=half_count && !cg_error {
        let a=load64(halves+i*16);let b=load64(halves+(i+1)*16);let c=load64(halves+(i+2)*16);
        if a==b || b==c || c==a {cg_fail("Faceted triangle repeats a vertex");return out;}
        cf_pair(table,halves,i,a,b);
        cf_pair(table,halves,i+1,b,c);
        cf_pair(table,halves,i+2,c,a);
        let u=cg_at(points,a);let v=cg_at(points,b);let w=cg_at(points,c);
        if !ct_triangle(mesh,u,v,w) {return out;}
        i=i+3;
    }
    if cg_error || !cf_links(halves,incidence,count,half_count) || !cf_connected(halves,half_count/3) {return out;}
    cg_release(scratch);
    out=cg_reserve(half_count/3);
    let data=load64(mesh+16);let end=data+half_count*8;
    while data<end && !cg_error {
        let before=cg_count(out);
        cg_face(out,load64(data),load64(data+8),load64(data+16),0);
        if cg_count(out)==before {cg_fail("Faceted triangle is degenerate");return out;}
        data=data+24;
    }
    if cg_error {return out;}
    let box=cg_shape_bounds(out);let volume=ct_volume(mesh,box);
    if volume<=0 {cg_fail("Faceted body needs positive outward volume");return out;}
    store64(mesh+24,1);store64(mesh+32,box);store64(mesh+40,volume);
    let saved=cg_mesh_vertices;cg_mesh_vertices=points;
    ct_snapshot(mesh);cg_mesh_vertices=saved;
    store64(out+24,cg_v(0,count,mesh));
    return out;
}
