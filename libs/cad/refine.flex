// Conforming longest-edge and chord-error refinement. Shared edges get the
// same split decision and midpoint in every incident triangle.
import "hull.flex";

fn rm_mid(a,b) {
    return cg_v((load64(a)+load64(b))/2,(load64(a+8)+load64(b+8))/2,(load64(a+16)+load64(b+16))/2);
}
fn rm_long(a,b,limit) {
    if limit>1000000000 {return cg_distance(a,b)>limit;}
    return cg_distance2(a,b)>limit*limit;
}
// A deformation record holds the origin, axial span, millidegrees, bend
// radius (zero for a twist), chord tolerance in nanometres, and either a
// borrowed GPU batch or a lazy CPU cache for the current subdivision.
// Scratch points at 56 and 80, a CPU rotation table at 104 and the
// current batch's vertex angles at 112 are private to this operation.
// At 120 a nonzero flag certifies that every paired edge passed.
fn rm_deformation(box,angle,bend,tolerance) {
    if tolerance<1000 || tolerance>5000000000 {return cg_fail("Chord tolerance must be 0.001 to 5000 mm");}
    if angle< -1440000 || angle>1440000 {return cg_fail("Twist exceeds four turns");}
    let origin=rm_mid(box,box+24);let span=load64(box+40)-load64(box+16);let radius=0;
    store64(origin+16,load64(box+16));
    if bend {
        if angle<= -360000 || angle>=360000 {return cg_fail("Bend must be less than one turn");}
        span=load64(box+24)-load64(box);store64(origin,load64(box));
        store64(origin+16,(load64(box+16)+load64(box+40))/2);
        // span * 180/pi * 1000 / angle, rounded in two stages.
        radius=span*57295780/angle/1000;
        if cg_abs(radius)<=(load64(box+40)-load64(box+16))/2 {
            return cg_fail("Bend radius would fold the body onto itself");
        }
    }
    if span<=0 {return cg_fail("Deformation needs a nonzero span");}
    let warp=cg_zero_words(16);
    store64(warp,origin);store64(warp+8,span);store64(warp+16,angle);
    store64(warp+24,radius);store64(warp+32,tolerance);return warp;
}
fn rm_angle(warp,p) {
    let k=16;if load64(warp+24) {k=0;}
    return (load64(p+k)-load64(load64(warp)+k))*load64(warp+16)/load64(warp+8);
}
// A ring of vertices and many edge midpoints share a rotation. Cache
// exact millidegrees, including zero and negative angles. A collision
// just replaces the old pair. The odd tag leaves zero for an empty slot.
fn rm_cpu_rotate(warp,p,dst,a) {
    let table=load64(warp+104);
    if !table {table=cg_zero_words(256*3);store64(warp+104,table);}
    return cp_rotate(table,warp,p,dst,a);
}
fn rm_cpu_map(warp,p,dst) {return rm_cpu_rotate(warp,p,dst,rm_angle(warp,p));}
fn rm_map(warp,p) {return rm_cpu_map(warp,p,m_take(24));}
fn rm_stage_mid(dst,a,b) {
    store64(dst,(load64(a)+load64(b))/2);
    store64(dst+8,(load64(a+8)+load64(b+8))/2);
    store64(dst+16,(load64(a+16)+load64(b+16))/2);return 0;
}
// Cache signed angles while staging XYZ for the device or clearing the
// CPU target slots. Both the scan and any splits use the same vertex IDs.
fn rm_pack_vertices(warp,dst,n) {
    let angles=m_take(n*8);let targets=0;
    if !dst {targets=m_take(n*8);}
    let ctx=m_take(40);
    store64(ctx,load64(cg_mesh_vertices+16));store64(ctx+8,warp);store64(ctx+16,dst);
    store64(ctx+24,angles);store64(ctx+32,targets);
    cp_run(cp_vertex_job,ctx,n,4096);
    store64(warp+48,targets);store64(warp+112,angles);return angles;
}
// CPU-only and cold sessions use the same paired-edge proof without
// allocating an array of per-face midpoints. A failed proof leaves all
// vertex targets available for the ordinary adaptive scan.
fn rm_host_batch(mesh,warp,n) {
    let count=load64(mesh);let limit=load64(warp+32);
    if !load64(mesh+80) || count<256 || n>65536 || limit<1000 || limit>1000000000
        || cg_work+3*count>cg_work_limit {return 0;}
    let ctx=m_take(64+32*8);let out=m_take(n*24);
    store64(ctx,load64(cg_mesh_vertices+16));store64(ctx+8,warp);store64(ctx+16,out);
    store64(ctx+24,load64(mesh+16));store64(ctx+32,cg_zero_words(cp_width*776));
    // Bound the radial norm over the full input box in micrometres.
    // A very small axial span or a large radius uses exact midpoints.
    let box=load64(mesh+32);let radius=cg_abs(load64(warp+24));
    if radius {radius=radius+(load64(box+40)-load64(box+16)+1)/2;}
    else {radius=(load64(box+24)-load64(box)+load64(box+32)-load64(box+8)+2)/2;}
    radius=(radius+999)/1000;
    // Reserve 100 ppm of radius plus 8 nm for fixed-point rounding.
    // The projected midpoint angle differs from the mean by <=1.5
    // millidegrees (27 ppm) when |angle|<=span. Each cg_sin component
    // is within 12 ppm of the ideal rotation (argument and square
    // truncation, seven rounded series terms). The two rotated vectors
    // thus add at most 2*sqrt(2)*12 ppm. The 8 nm covers XYZ rounding.
    let budget=limit-(radius+9)/10-8;
    if radius>1000000 || cg_abs(load64(warp+16))>load64(warp+8) || budget<0 {budget=0;}
    store64(ctx+40,radius);store64(ctx+48,budget*8000000000);
    cp_run(cp_rotations_job,ctx,n,1024);
    let lanes=cp_run(cp_rotated_edges_job,ctx,count,1024);let k=0;
    while k<lanes {
        if !load64(ctx+64+8*k) {return 0;}
        k=k+1;
    }
    store64(warp+120,1);return out;
}
// Map original vertices and each triangle's three midpoints in one pass.
// A shared edge is still split just once, by the CPU edge cache. The last
// pass also supplies the final vertex targets before the next dispatch.
fn rm_batch(warp,mesh) {
    let n=cg_count(cg_mesh_vertices);let count=n+load64(mesh)*3;
    // On a checked mesh the host can skip certified midpoints and
    // visit each remaining edge once, even on a single CPU. Keep
    // device normals eligible independently of the mapping decision.
    let job=0;let limit=load64(warp+32);
    if cg_compute_mode==1 && load64(mesh+80) && load64(mesh)>=256
        && n<=65536 && limit>=1000 && limit<=1000000000 {
        cg_compute_cpu=cg_compute_cpu+1;
    }else {job=cg_compute_prepare(cg_task_warp,count,count*24,count*24);}
    let dst=0;if job {dst=load64(job);}
    store64(warp+120,0);rm_pack_vertices(warp,dst,n);
    if !job {return rm_host_batch(mesh,warp,n);}
    cp_run(cp_midpoint_job,cg_v(load64(mesh+16),dst+n*24,0),load64(mesh),2048);
    let args=cg_zero_words(8);store64(args,count);
    cg_compute_copy(args+8,load64(warp),24);cg_compute_copy(args+32,warp+8,24);
    let mapped=cg_compute_run(job,count,1,1,args);
    // A dispatch can fail after packing. The angles are still current.
    if !mapped {store64(warp+48,cg_zero_words(n));}
    return mapped;
}
fn rm_vertex_target(warp,i) {
    let mapped=load64(warp+40);
    if mapped {return mapped+i*24;}
    let slot=load64(warp+48)+i*8;
    if !load64(slot) {
        let v=cg_at(cg_mesh_vertices,i);let angles=load64(warp+112);
        if angles {store64(slot,rm_cpu_rotate(warp,v,m_take(24),load64(angles+i*8)));}
        else {store64(slot,rm_map(warp,v));}
    }
    return load64(slot);
}
fn rm_edge_table(n) {
    let bins=cg_table_size(n*4);let table=m_take(16);
    store64(table,cg_zero_words(bins));store64(table+8,bins-1);return table;
}
fn rm_edge_key(a,b) {
    let i=load64(a+24);let j=load64(b+24);
    if i>j {return (j<<20)|i;}
    return (i<<20)|j;
}
fn rm_edge_slot(table,key) {
    let hash=(key>>20)*73856093+(key&1048575)*19349663;
    return load64(table)+(hash&load64(table+8))*8;
}
fn rm_needs_split(a,b,max_edge,warp,mid,seen) {
    if max_edge && rm_long(a,b,max_edge) {return 1;}
    if !warp {return 0;}
    // On CPU, avoid mapping the reverse edge again. A single recently
    // accepted key per slot suffices. A miss always tests the actual edge.
    let slot=0;let key=0;
    if seen {
        key=rm_edge_key(a,b);slot=rm_edge_slot(seen,key);
        if load64(slot)==key+1 {return 0;}
    }
    // Complete turns can put the midpoint back on the undeformed chord.
    let i=load64(a+24);let j=load64(b+24);
    let angles=load64(warp+112);
    if angles {
        if cg_abs(load64(angles+i*8)-load64(angles+j*8))>90000 {return 1;}
    }else if cg_abs(rm_angle(warp,a)-rm_angle(warp,b))>90000 {return 1;}
    let mapped=load64(warp+40);let chord=warp+56;let actual=0;
    let u=0;let v=0;let limit=load64(warp+32);
    if mapped {
        actual=mapped+mid*24;u=mapped+i*24;v=mapped+j*24;
    }else {
        rm_stage_mid(chord,a,b);
        actual=rm_cpu_map(warp,chord,warp+80);
        u=rm_vertex_target(warp,i);v=rm_vertex_target(warp,j);
    }
    if limit<=1000000000 {
        if rm_chord_exceeds(u,v,actual,limit) {return 1;}
    }else {
        rm_stage_mid(chord,u,v);
        if rm_long(actual,chord,limit) {return 1;}
    }
    if slot {store64(slot,key+1);}
    return 0;
}
// The batch contains one target per vertex followed by AB, BC, CA
// midpoints in face order. Share each endpoint across both adjacent tests.
fn rm_mapped_prefix(mesh,warp,mid) {
    let n=load64(mesh);let data=load64(mesh+16);let i=0;
    let mapped=load64(warp+40);let actual=mapped+mid*24;
    let angles=load64(warp+112);let limit=load64(warp+32);
    if cp_hook && n>=2048 && cg_work+3*n<=cg_work_limit {
        let ctx=m_take(64+32*8);store64(ctx,data);store64(ctx+8,mapped);store64(ctx+16,actual);
        store64(ctx+24,angles);store64(ctx+32,limit);
        let paired=load64(mesh+80);store64(ctx+40,paired);
        let lanes=cp_run(cp_prefix_job,ctx,n,2048);let best=n;let k=0;
        while k<lanes {
            let first=load64(ctx+64+8*k);
            if first<best && first<(k+1)*n/lanes {best=first;}
            k=k+1;
        }
        // The chord test is symmetric. One direction suffices to prove a
        // paired surface is unchanged. For a split, find the actual first
        // affected face in the original order and charge exactly through it.
        if !paired || best==n {
            let charge=best;if best<n {charge=charge+1;}
            if !cg_charge(charge*3) {return 0;}
            return best;
        }
    }
    while i<n && cg_charge(3) {
        let a=load64(load64(data)+24);let b=load64(load64(data+8)+24);let c=load64(load64(data+16)+24);
        let x=load64(angles+a*8);let y=load64(angles+b*8);let z=load64(angles+c*8);
        if cg_abs(x-y)>90000 || cg_abs(y-z)>90000 || cg_abs(z-x)>90000 {return i;}
        let u=mapped+24*a;let v=mapped+24*b;let w=mapped+24*c;
        if rm_chord_exceeds(u,v,actual,limit) || rm_chord_exceeds(v,w,actual+24,limit)
            || rm_chord_exceeds(w,u,actual+48,limit) {return i;}
        data=data+24;actual=actual+72;i=i+1;
    }
    return i;
}
// Charge for all three directed edges in every mode. Stop at the first
// affected face so a late split never rescans the unchanged prefix.
fn rm_unchanged_prefix(mesh,max_edge,warp,mid) {
    if warp && !max_edge && load64(warp+120) {
        if !cg_charge(3*load64(mesh)) {return 0;}
        return load64(mesh);
    }
    if warp && !max_edge && load64(warp+40) && load64(warp+112) && load64(warp+32)<=1000000000 {
        return rm_mapped_prefix(mesh,warp,mid);
    }
    let n=load64(mesh);let data=load64(mesh+16);let i=0;
    let seen=0;if warp && !load64(warp+40) {seen=rm_edge_table(n);}
    while i<n && cg_charge(3) {
        let a=load64(data);let b=load64(data+8);let c=load64(data+16);
        if rm_needs_split(a,b,max_edge,warp,mid,seen)
            || rm_needs_split(b,c,max_edge,warp,mid+1,seen)
            || rm_needs_split(c,a,max_edge,warp,mid+2,seen) {return i;}
        data=data+24;mid=mid+3;i=i+1;
    }
    return i;
}
fn rm_split_edge(cache,a,b,max_edge,warp,mid) {
    let key=rm_edge_key(a,b);let slot=rm_edge_slot(cache,key);
    let item=load64(slot);
    while item && cg_step() {
        if load64(item)==key {return load64(item+8);}
        item=load64(item+16);
    }
    if !cg_charge(3) {return 0;}
    let p=0;
    if rm_needs_split(a,b,max_edge,warp,mid,0) {
        p=cg_weld(rm_mid(a,b));
        if p==a || p==b {return cg_fail("Refinement is below the mesh weld tolerance");}
    }
    store64(slot,cg_v(key,p,load64(slot)));return p;
}
// One, two and three split edges produce two, three and four triangles.
fn rm_one(out,a,b,c,p) {
    ct_triangle(out,a,p,c);return ct_triangle(out,p,b,c);
}
fn rm_two(out,a,b,c,p,q) {
    ct_triangle(out,p,b,q);
    if cg_distance2(a,q)<cg_distance2(p,c) {
        ct_triangle(out,a,p,q);return ct_triangle(out,a,q,c);
    }
    ct_triangle(out,a,p,c);return ct_triangle(out,p,q,c);
}
fn rm_subdivide(mesh,max_edge,warp) {
    while !cg_error {
        let n=load64(mesh);let mid=cg_count(cg_mesh_vertices);
        if n>cg_triangle_limit {return cg_fail("Refinement exceeds the triangle limit");}
        if warp {store64(warp+40,rm_batch(warp,mesh));}
        let i=rm_unchanged_prefix(mesh,max_edge,warp,mid);
        if cg_error {return 0;}
        if i==n {return mesh;}
        if load64(mesh+80)==2 {
            cg_vertex_index(cg_table_size(n*2));
            mesh=ct_reindex(mesh,mid,0);
            if !mesh {return 0;}
        }
        // The split test is symmetric, so a shared edge in the prefix
        // also passes when visited in reverse from the remaining faces.
        let out=ct_mesh(n*2-i,0);
        if i {
            cg_compute_copy(load64(out+16),load64(mesh+16),i*24);
            store64(out,i);
        }
        let data=load64(mesh+16)+i*24;mid=mid+i*3;
        let cache=rm_edge_table(n-i);
        while i<n && cg_step() {
            let a=load64(data);let b=load64(data+8);let c=load64(data+16);
            let p=rm_split_edge(cache,a,b,max_edge,warp,mid);
            let q=rm_split_edge(cache,b,c,max_edge,warp,mid+1);
            let r=rm_split_edge(cache,c,a,max_edge,warp,mid+2);
            if p && q && r {
                ct_triangle(out,a,p,r);ct_triangle(out,p,b,q);
                ct_triangle(out,r,q,c);ct_triangle(out,p,q,r);
            }else if p && q {rm_two(out,a,b,c,p,q);}
            else if q && r {rm_two(out,b,c,a,q,r);}
            else if r && p {rm_two(out,c,a,b,r,p);}
            else if p {rm_one(out,a,b,c,p);}
            else if q {rm_one(out,b,c,a,q);}
            else if r {rm_one(out,c,a,b,r);}
            else {ct_triangle(out,a,b,c);}
            i=i+1;data=data+24;mid=mid+3;
        }
        mesh=out;
    }
    return 0;
}
fn rm_source(shape) {
    let mesh=cm_index(shape);
    if cg_error || !load64(mesh+24) {return cg_fail("Refinement and warp require a closed input");}
    return mesh;
}
// Uniform bisection is valid when every edge is longer than the limit
// until the same round. Require each nonzero step on an axis to have
// one width on a common lattice. Then halving is exact, children have
// the same three edge directions, and no edge can hide a T-junction.
fn rm_uniform_count(mesh,limit) {
    let n=load64(mesh);let count=cg_count(cg_mesh_vertices);
    if !n || n>1024 || limit>1000000000 || !count || !cm_dense_box(cg_mesh_vertices) {return 0;}
    let widths=cg_v(0,0,0);let minimum=3000000000000000001;let maximum=0;
    let refs=load64(mesh+16);let end=refs+24*n;
    let used=cg_zero_words(count);let visited=0;
    while refs<end {
        let k=0;
        while k<24 {
            let a=load64(refs+k);let b=load64(refs+(k+8)%24);
            let slot=used+load64(a+24)*8;
            if !load64(slot) {store64(slot,1);visited=visited+1;}
            let j=0;let length=0;
            while j<24 {
                let d=cg_abs(load64(b+j)-load64(a+j));
                if d {
                    if load64(widths+j) && d!=load64(widths+j) {return 0;}
                    store64(widths+j,d);length=length+d*d;
                }
                j=j+8;
            }
            if length<minimum {minimum=length;}
            if length>maximum {maximum=length;}
            k=k+8;
        }
        refs=refs+24;
    }
    if visited!=count {return 0;}
    let origin=cg_at(cg_mesh_vertices,0);let i=0;
    while i<count {
        let v=cg_at(cg_mesh_vertices,i);let j=0;
        while j<24 {
            let step=load64(widths+j);
            if !step || (load64(v+j)-load64(origin+j))%step {return 0;}
            j=j+8;
        }
        i=i+1;
    }
    let final=n;let factor=1;let square=limit*limit;
    while maximum>square {
        if minimum<=square {return 0;}
        factor=factor*2;final=final*4;
        if final>cg_triangle_limit || final>cg_vertex_limit || final>100000 {return 0;}
        let j=0;
        while j<24 {
            let step=load64(widths+j);
            if step%factor || step/factor<=100 {return 0;}
            j=j+8;
        }
        minimum=minimum/4;maximum=maximum/4;
    }
    if final==n || final<256 || count+(final-n)/2>65536 || cg_work+final*14>cg_work_limit {return 0;}
    return final;
}
// Every point lies on a lattice with a step larger than the weld
// tolerance. Equality is therefore the exact weld test. One spatial
// lookup shares each midpoint, including intersections of unrelated
// edges. Keep the ordinary vertex index usable after the operation.
fn rm_bisect(pool,a,b) {
    let x=(load64(a)+load64(b))/2;let y=(load64(a+8)+load64(b+8))/2;let z=(load64(a+16)+load64(b+16))/2;
    let slot=cg_mesh_bins+cg_bin(cg_cell(x),cg_cell(y),cg_cell(z))*8;
    let head=load64(slot);let other=head;
    while other {
        if !cg_step() {return 0;}
        if x==load64(other) && y==load64(other+8) && z==load64(other+16) {return other;}
        other=load64(other+32);
    }
    let id=load64(cg_mesh_vertices);
    if id>=load64(cg_mesh_vertices+8) {return cg_fail("Refinement exceeds its closed edge count");}
    let p=pool+id*48;
    store64(p,x);store64(p+8,y);store64(p+16,z);store64(p+24,id);
    store64(p+32,head);store64(p+40,0);store64(slot,p);
    store64(load64(cg_mesh_vertices+16)+id*8,p);store64(cg_mesh_vertices,id+1);return p;
}
fn rm_uniform(mesh,final) {
    let graph=cm_graph(mesh,0);
    if !graph || cg_count(load64(graph+8))!=load64(mesh) {return 0;}
    let expected=cg_count(cg_mesh_vertices)+(final-load64(mesh))/2;
    let source=cg_mesh_vertices;let count=cg_count(source);
    cg_vertex_index(cg_table_size(expected*2));cg_mesh_vertices=cg_reserve(expected);
    let list=load64(cg_mesh_vertices+16);let i=0;
    while i<count {
        let v=cg_at(source,i);let slot=cg_vertex_bucket(v);
        store64(v+32,load64(slot));store64(slot,v);store64(list+i*8,v);i=i+1;
    }
    store64(cg_mesh_vertices,count);
    let pool=m_take(48*expected);
    while load64(mesh)<final {
        let n=load64(mesh);let data=load64(mesh+16);let end=data+n*24;
        if !cg_charge(n*10) {return 0;}
        mesh=ct_mesh(n*4,0);store64(mesh,n*4);let dst=load64(mesh+16);
        while data<end {
            let a=load64(data);let b=load64(data+8);let c=load64(data+16);
            let p=rm_bisect(pool,a,b);let q=rm_bisect(pool,b,c);let r=rm_bisect(pool,c,a);
            if cg_error {return 0;}
            store64(dst,a);store64(dst+8,p);store64(dst+16,r);
            store64(dst+24,p);store64(dst+32,b);store64(dst+40,q);
            store64(dst+48,r);store64(dst+56,q);store64(dst+64,c);
            store64(dst+72,p);store64(dst+80,q);store64(dst+88,r);
            data=data+24;dst=dst+96;
        }
    }
    // A closed triangular surface has 3F/2 distinct edges per round.
    // Fewer new points means a weld changed the topology. Revalidate it.
    if cg_count(cg_mesh_vertices)==expected {
        store64(mesh+24,1);
        let shape=cm_dense_surface(mesh,0,1);
        if shape || cg_error {return shape;}
    }
    return cm_finish(mesh,-1);
}
fn cg_refine(shape,max_edge) {
    if max_edge<1000 || max_edge>5000000000 {return cg_fail("Refinement length must be 0.001 to 5000 mm");}
    let mesh=rm_source(shape);if !mesh {return 0;}
    let final=rm_uniform_count(mesh,max_edge);
    if final {
        let shape=rm_uniform(mesh,final);
        if shape || cg_error {return shape;}
    }
    return cm_finish(rm_subdivide(mesh,max_edge,0),-1);
}
// Arbitrary vertex maps are ordinary data. A caller can compute the target
// coordinates with any Flexscript function without executing document code.
fn cg_surface_points(shape) {
    if !rm_source(shape) {return 0;}
    return cg_mesh_vertices;
}
// Preserve vertex numbering and reject welds after a deformation. The
// usual single-cell case has no allocation or variable-size append.
fn rm_unique(mapped,n) {return ct_weld_batch(mapped,n,0);}
fn rm_remap(mesh,targets) {
    let n=cg_count(cg_mesh_vertices);
    if cg_count(targets)!=n {return cg_fail("Warp needs exactly one target for every indexed vertex");}
    cg_vertex_index(cg_table_size(n*2));let i=0;
    while i<n && cg_step() {
        let p=cg_at(targets,i);
        if !hg_in_range(p) {return cg_fail("Warp exceeds +/-5000 mm");}
        cg_weld(p);
        if cg_count(cg_mesh_vertices)!=i+1 {return cg_fail("Warp collapses distinct vertices");}
        i=i+1;
    }
    let data=load64(mesh+16);i=0;
    while i<load64(mesh)*3 && cg_step() {
        let id=load64(load64(data+i*8)+24);
        store64(data+i*8,cg_at(cg_mesh_vertices,id));i=i+1;
    }
    if load64(mesh+80) {
        let result=cm_dense_surface(mesh,1,0);
        if result || cg_error {return result;}
    }
    return cm_finish(mesh,-1);
}
fn cg_warp(shape,targets) {
    let mesh=rm_source(shape);if !mesh {return 0;}
    return rm_remap(mesh,targets);
}
fn rm_deform_source(shape) {
    if !shape {return cg_fail("Refinement and warp require a closed input");}
    let tag=load64(shape+24);
    if !cg_exchange_facets && tag && !load64(tag) && load64(tag+8)<=cg_vertex_limit && load64(shape)<=cg_triangle_limit {
        let source=load64(tag+16);let view=load64(source+72);
        if view && ct_pristine(shape,source,load64(tag+8)) {
            if !cg_charge(load64(shape)*3+load64(tag+8)) {return 0;}
            cg_mesh_vertices=load64(view+64);return view;
        }
    }
    return rm_source(shape);
}
fn rm_deform(shape,angle,bend,tolerance) {
    if !angle {return cg_copy(shape);}
    let mesh=rm_deform_source(shape);if !mesh {return 0;}
    let warp=rm_deformation(load64(mesh+32),angle,bend,tolerance);if !warp {return 0;}
    mesh=rm_subdivide(mesh,0,warp);
    if !mesh {return 0;}
    if load64(mesh+80) && cg_count(cg_mesh_vertices)<=65536 {
        let n=cg_count(cg_mesh_vertices);let points=load64(warp+40);
        if !points {
            points=m_take(24*n);let j=0;
            while j<n {
                let v=rm_vertex_target(warp,j);let t=points+24*j;
                store64(t,load64(v));store64(t+8,load64(v+8));store64(t+16,load64(v+16));j=j+1;
            }
        }
        let list=rm_unique(points,n);if !list || !cg_charge(load64(mesh)*3) {return 0;}
        let src=load64(mesh+16);
        if load64(mesh+80)==2 {
            let count=load64(mesh);
            mesh=ct_mesh(count,0);store64(mesh,count);store64(mesh+24,1);
        }
        cp_run(cp_repoint_job,cg_v(src,list,load64(mesh+16)),load64(mesh)*3,8192);
        let result=cm_dense_surface(mesh,1,0);
        if result || cg_error {return result;}
        return cm_finish(mesh,-1);
    }
    let targets=cg_reserve(cg_count(cg_mesh_vertices));let i=0;
    while i<cg_count(cg_mesh_vertices) && cg_step() {
        cg_push(targets,rm_vertex_target(warp,i));i=i+1;
    }
    if cg_error {return 0;}
    return rm_remap(mesh,targets);
}
fn cg_twist(shape,angle,tolerance) {return rm_deform(shape,angle,0,tolerance);}
fn cg_bend(shape,angle,tolerance) {return rm_deform(shape,angle,1,tolerance);}
