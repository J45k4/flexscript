// Indexed mesh topology shared by tessellation, repair and solid modifiers.
// Scratch vertices contain XYZ, their index, the next bucket link and a mark.
// All coordinates are integer nm. Source polygons and shared rings are immutable.
import "csg.flex";
import "batch.flex";
global cg_mesh_vertices=0;
global cg_mesh_bins=0;
global cg_mesh_bin_mask=4095;
global cg_boundary_tree=0;
// Authoring operations return the document and can release their entire
// validation mesh. Restore any earlier vertex index before recycling
// its replacement, including when a batch was the last evaluation.
fn ct_scratch_begin() {
    let s=m_take(40);store64(s,cg_mesh_vertices);store64(s+8,cg_mesh_bins);
    store64(s+16,cg_mesh_bin_mask);store64(s+24,cg_boundary_tree);
    store64(s+32,m_state());return s;
}
fn ct_scratch_end(s) {
    cg_mesh_vertices=load64(s);cg_mesh_bins=load64(s+8);
    cg_mesh_bin_mask=load64(s+16);cg_boundary_tree=load64(s+24);
    cg_release(load64(s+32));return 0;
}
fn cg_table_size(items) {
    let n=16;while n<items && n<262144 {n=n*2;}return n;
}
fn cg_vertex_index(bins) {
    cg_mesh_vertices=cg_array();cg_mesh_bins=cg_zero_words(bins);
    cg_mesh_bin_mask=bins-1;return 0;
}
// Offset the cells by half a cell to keep whole dimensions away from seams.
fn cg_cell(n) {return (n+8589936640)>>12;}
fn cg_bin(x,y,z) {
    let h=x*73856093+y*19349663+z*83492791;
    return (h^(h>>16))&cg_mesh_bin_mask;
}
fn cg_vertex_bucket(v) {
    return cg_mesh_bins+cg_bin(cg_cell(load64(v)),cg_cell(load64(v+8)),cg_cell(load64(v+16)))*8;
}
// Refinement can add far more vertices than the source face count predicts.
// Charge before changing links. Prepending in insertion order preserves the
// newest-first chains used to pick the earliest weld within tolerance.
fn cg_grow_vertex_index(n) {
    let bins=cg_table_size(n+1);if bins<=n {return 1;}
    if !cg_charge(n) {return 0;}
    cg_mesh_bins=cg_zero_words(bins);cg_mesh_bin_mask=bins-1;
    let at=load64(cg_mesh_vertices+16);let end=at+n*8;
    while at<end {
        let p=load64(at);let bucket=cg_vertex_bucket(p);
        store64(p+32,load64(bucket));store64(bucket,p);at=at+8;
    }
    return 1;
}
// Query without allocating. The assembly cursor uses precisely the same
// tolerance and first-match order as the tessellator.
fn cg_weld_match(v) {
    let x=load64(v);let y=load64(v+8);let z=load64(v+16);
    let ax=cg_cell(x-100);let bx=cg_cell(x+100);
    let ay=cg_cell(y-100);let by=cg_cell(y+100);
    let az=cg_cell(z-100);let bz=cg_cell(z+100);
    let best=0;let a=ax;let bucket=0;
    if ax==bx && ay==by && az==bz {
        bucket=cg_mesh_bins+cg_bin(ax,ay,az)*8;
        let p=load64(bucket);
        while p {
            if x==load64(p) && y==load64(p+8) && z==load64(p+16) {return p;}
            if !cg_step() {return 0;}
            if cg_abs(load64(p)-x)<=100 && cg_abs(load64(p+8)-y)<=100 && cg_abs(load64(p+16)-z)<=100 {best=p;}
            p=load64(p+32);
        }
        a=bx+1;
    }
    while a<=bx {
        let b=ay;
        while b<=by {
            let c=az;
            while c<=bz {
                let p=load64(cg_mesh_bins+cg_bin(a,b,c)*8);
                while p {
                    if !cg_step() {return 0;}
                    if cg_abs(load64(p)-x)<=100 && cg_abs(load64(p+8)-y)<=100 && cg_abs(load64(p+16)-z)<=100 {
                        if !best || load64(p+24)<load64(best+24) {best=p;}
                    }
                    p=load64(p+32);
                }
                c=c+1;
            }
            b=b+1;
        }
        a=a+1;
    }
    return best;
}
fn cg_weld(v) {
    let best=cg_weld_match(v);
    if best || cg_error {return best;}
    let n=load64(cg_mesh_vertices);
    if n==cg_mesh_bin_mask+1 && n<cg_vertex_limit {
        if !cg_grow_vertex_index(n) {return 0;}
    }
    let bucket=cg_vertex_bucket(v);
    let p=m_take(48);store64(p,load64(v));store64(p+8,load64(v+8));store64(p+16,load64(v+16));
    store64(p+24,n);store64(p+32,load64(bucket));store64(p+40,0);
    if !cg_push(cg_mesh_vertices,p) {return 0;}
    store64(bucket,p);return p;
}
// Contiguous XYZ input, bounded in advance by the caller. With an alias
// list, coalesce to the earliest point in the weld cube. A deformation
// instead requires every vertex to survive. Use the ordinary neighbour
// search when the tolerance cube crosses any hash cell boundary.
fn ct_weld_batch(mapped,n,aliases) {
    if !cg_charge(n*2) {return 0;}
    cg_vertex_index(cg_table_size(n*2));cg_mesh_vertices=cg_reserve(n);
    let list=load64(cg_mesh_vertices+16);let pool=ct_storage(48*n);let i=0;let used=0;
    while i<n {
        let v=mapped+24*i;
        let x=load64(v);let y=load64(v+8);let z=load64(v+16);
        if x< -5000000000 || x>5000000000 || y< -5000000000 || y>5000000000
            || z< -5000000000 || z>5000000000 {
            if aliases {return cg_fail("Point exceeds +/-5000 mm");}
            return cg_fail("Warp exceeds +/-5000 mm");
        }
        let a=(x+8589936540)>>12;let b=(y+8589936540)>>12;let c=(z+8589936540)>>12;
        if a!=((x+8589936740)>>12) || b!=((y+8589936740)>>12) || c!=((z+8589936740)>>12) {
            store64(cg_mesh_vertices,used);
            let p=cg_weld(v);if !p {return 0;}
            if aliases {store64(aliases+8*i,p);}
            else if load64(cg_mesh_vertices)!=i+1 {return cg_fail("Warp collapses distinct vertices");}
            used=load64(cg_mesh_vertices);
        }else {
            let hash=a*73856093+b*19349663+c*83492791;
            let slot=cg_mesh_bins+((hash^(hash>>16))&cg_mesh_bin_mask)*8;
            let q=load64(slot);let match=0;
            while q {
                if !cg_step() {return 0;}
                if cg_abs(x-load64(q))<=100 && cg_abs(y-load64(q+8))<=100 && cg_abs(z-load64(q+16))<=100 {
                    if !aliases {return cg_fail("Warp collapses distinct vertices");}
                    match=q;
                }
                q=load64(q+32);
            }
            if !match {
                match=pool+used*48;
                store64(match,x);store64(match+8,y);store64(match+16,z);store64(match+24,used);
                store64(match+32,load64(slot));store64(match+40,0);store64(slot,match);
                store64(list+8*used,match);used=used+1;
            }
            if aliases {store64(aliases+8*i,match);}
        }
        i=i+1;
    }
    store64(cg_mesh_vertices,used);return list;
}
fn cg_vertex(v) {let p=cg_weld(v);if !p {return 0;}return load64(p+24);}
fn cg_welded_index(v) {
    let p=load64(cg_vertex_bucket(v));
    while p && cg_step() {
        if p==v {return load64(p+24);}
        p=load64(p+32);
    }
    return cg_fail("Missing welded mesh vertex");
}
// A small leaf holds a contiguous slice of the point index. Splitting
// the widest dimension at its midpoint avoids repeatedly sorting flat
// profiles. Bounding boxes reject whole groups along the other axes too.
fn cg_kd_build(points,low,high,depth) {
    if low>high || cg_error {return 0;}
    let n=high-low+1;if !cg_charge(n) {return 0;}
    let data=load64(points+16);let begin=data+low*8;let end=data+(high+1)*8;
    let node=m_take(72);let p=load64(begin);
    let x0=load64(p);let x1=x0;let y0=load64(p+8);let y1=y0;let z0=load64(p+16);let z1=z0;
    let at=begin+8;
    while at<end {
        let v=load64(at);let x=load64(v);let y=load64(v+8);let z=load64(v+16);
        if x<x0 {x0=x;}else if x>x1 {x1=x;}
        if y<y0 {y0=y;}else if y>y1 {y1=y;}
        if z<z0 {z0=z;}else if z>z1 {z1=z;}
        at=at+8;
    }
    store64(node,x0);store64(node+8,y0);store64(node+16,z0);
    store64(node+24,x1);store64(node+32,y1);store64(node+40,z1);
    let axis=0;let width=x1-x0;
    if y1-y0>width {axis=8;width=y1-y0;}
    if z1-z0>width {axis=16;width=z1-z0;}
    if n<=24 || !width || depth>=48 {
        store64(node+48,begin);store64(node+56,end);store64(node+64,n);return node;
    }
    if !cg_charge(n) {return 0;}
    let pivot=load64(node+axis)+width/2;let left=begin;let right=end-8;
    // The true minimum and maximum are in the slice, and a positive
    // integer width puts the pivot strictly below the maximum.
    while left<=right {
        while load64(load64(left)+axis)<=pivot {left=left+8;}
        while load64(load64(right)+axis)>pivot {right=right-8;}
        if left<right {
            let swap=load64(left);store64(left,load64(right));store64(right,swap);
            left=left+8;right=right-8;
        }
    }
    let middle=(left-data)/8;
    store64(node+48,cg_kd_build(points,low,middle-1,depth+1));
    store64(node+56,cg_kd_build(points,middle,high,depth+1));store64(node+64,0);
    return node;
}
// Query fields are the expanded XYZ box, edge origin and delta, squared
// length, cross-product tolerance and output array. They are constant along
// the tree traversal for one edge.
fn cg_prepare_edge(query,a,b,splits) {
    let delta=cg_sub(b,a);let length=0;let margin=0;let axis=0;
    while axis<24 {
        let low=load64(a+axis);let high=load64(b+axis);
        if low>high {let swap=low;low=high;high=swap;}
        store64(query+axis,low-100);store64(query+24+axis,high+100);
        let span=high-low;if span<=1000000000 {length=length+span*span;}
        if span>margin {margin=span;}
        axis=axis+8;
    }
    store64(query+48,a);store64(query+56,delta);store64(query+64,length);
    store64(query+72,margin*100);store64(query+80,splits);
    return 0;
}
// Do not rescale the two vectors independently when measuring distance to
// a long edge. That would rescale the 100 nm welding threshold as well.
fn ct_parallel(a,b,c,d,limit) {
    let cross=f64_sub(f64_mul(f64_from_i64(a),f64_from_i64(b)),f64_mul(f64_from_i64(c),f64_from_i64(d)));
    return !f64_gt(cross&0x7fffffffffffffff,limit);
}
fn ct_edge_candidate(v,query) {
    let a=load64(query+48);if v==a {return 0;}
    let delta=load64(query+56);let tolerance=load64(query+72);
    let dx=load64(v)-load64(a);let dy=load64(v+8)-load64(a+8);let dz=load64(v+16)-load64(a+16);
    let lx=load64(delta);let ly=load64(delta+8);let lz=load64(delta+16);
    if dx==lx && dy==ly && dz==lz {return 0;}
    let dot=0;
    if tolerance>100000000000 || cg_abs(dx)>1000000000 || cg_abs(dy)>1000000000 || cg_abs(dz)>1000000000 {
        // Keep the 100 nm criterion at metre scale, without an i64 overflow.
        dot=cg_dot(cg_v(dx,dy,dz),delta);
        if dot<=0 || dot>=cg_dot(delta,delta) {return 0;}
        let limit=f64_from_i64(tolerance);
        if !ct_parallel(ly,dz,lz,dy,limit) || !ct_parallel(lz,dx,lx,dz,limit)
            || !ct_parallel(lx,dy,ly,dx,limit) {return 0;}
    }else {
        dot=dx*lx+dy*ly+dz*lz;
        if dot<=0 || dot>=load64(query+64) || cg_abs(ly*dz-lz*dy)>tolerance
            || cg_abs(lz*dx-lx*dz)>tolerance || cg_abs(lx*dy-ly*dx)>tolerance {return 0;}
    }
    let item=m_take(16);store64(item,dot);store64(item+8,v);return cg_push(load64(query+80),item);
}
fn cg_edge_query_prepared(node,query) {
    if !node || !cg_step() {return 0;}
    if load64(node)>load64(query+24) || load64(node+24)<load64(query)
        || load64(node+8)>load64(query+32) || load64(node+32)<load64(query+8)
        || load64(node+16)>load64(query+40) || load64(node+40)<load64(query+16) {return 0;}
    let count=load64(node+64);
    if !count {
        cg_edge_query_prepared(load64(node+48),query);
        return cg_edge_query_prepared(load64(node+56),query);
    }
    if !cg_charge(count) {return 0;}
    let x0=load64(query);let x1=load64(query+24);let y0=load64(query+8);let y1=load64(query+32);
    let z0=load64(query+16);let z1=load64(query+40);
    let at=load64(node+48);let end=load64(node+56);
    while at<end {
        let v=load64(at);at=at+8;
        if load64(v)>=x0 && load64(v)<=x1 && load64(v+8)>=y0 && load64(v+8)<=y1
            && load64(v+16)>=z0 && load64(v+16)<=z1 {ct_edge_candidate(v,query);}
    }
    return 0;
}
// Compatibility entry point used by existing Biscuit spatial programs.
fn cg_edge_query(node,a,b,delta,length,splits) {
    let query=m_take(88);cg_prepare_edge(query,a,b,splits);
    let margin=0;let axis=0;while axis<24 {
        let span=cg_abs(load64(delta+axis));if span>margin {margin=span;}axis=axis+8;
    }
    store64(query+56,delta);store64(query+64,length);store64(query+72,margin*100);
    return cg_edge_query_prepared(node,query);
}
fn cg_edges(vertices) {
    // Split polygon edges at all coincident vertices before triangulating; BSP
    // clipping otherwise leaves T-junctions in exported triangle meshes.
    let out=cg_array();let query=m_take(88);
    let i=0;
    while i<cg_count(vertices) && !cg_error {
        let a=cg_at(vertices,i);
        let b=cg_at(vertices,(i+1)%cg_count(vertices));
        cg_push(out,a);
        let splits=cg_array();
        cg_prepare_edge(query,a,b,splits);
        cg_edge_query_prepared(cg_boundary_tree,query);
        let k=0;
        while k<cg_count(splits) {
            let best=-1;
            let n=0;
            while n<cg_count(splits) {
                let item=cg_at(splits,n);
                if load64(item)>0 && (best<0 || load64(item)<load64(cg_at(splits,best))) {
                    best=n;
                }
                n=n+1;
            }
            if best>=0 {
                let item=cg_at(splits,best);
                cg_push(out,load64(item+8));
                store64(item,-1);
            }
            k=k+1;
        }
        i=i+1;
    }
    return out;
}
// A packed entry holds two biased 20-bit vertex indices in directed order.
// Bit 40 records the one opposite traversal. Repetition and third incidences
// are non-manifold. Open addressing keeps high-valence fans contiguous.
fn ct_edge_slots(bins) {
    if bins<2097152 {return cg_zero_words(bins);}
    let slots=ct_storage(bins*8);let i=0;
    while i<bins {store64(slots+i*8,0);i=i+1;}
    return slots;
}
fn ct_links(n) {
    let bins=32;while bins<n && bins<1048576 {bins=bins*2;}
    if n>2097152 && cg_triangle_limit>524288 {bins=2097152;}
    let links=m_take(32);store64(links,ct_edge_slots(bins));store64(links+8,bins-1);
    store64(links+16,0);store64(links+24,0);return links;
}
fn ct_link(links,a,b) {
    let i=load64(a+24)+1;let j=load64(b+24)+1;
    let key=(i<<20)|j;let opposite=(j<<20)|i;
    let h=i*73856093+j*19349663;if i>j {h=j*73856093+i*19349663;}
    let mask=load64(links+8);let pos=(h^(h>>16))&mask;let start=pos;
    let slot=load64(links)+pos*8;let old=load64(slot);
    while old {
        if old==opposite {
            store64(slot,old|1099511627776);store64(links+16,load64(links+16)-1);
            return slot;
        }
        let pair=old&1099511627775;
        if pair==key || pair==opposite {store64(links+24,1);return slot;}
        if !cg_step() {return 0;}
        pos=(pos+1)&mask;
        if pos==start {return cg_fail("Mesh edge table exhausted");}
        slot=load64(links)+pos*8;old=load64(slot);
    }
    store64(slot,key);store64(links+16,load64(links+16)+1);return slot;
}
// A paired edge can still overlap another paired edge with different
// endpoints. Index the exact supporting lines of final triangle edges to
// catch this contact even when both shells individually have closed fans.
fn ct_gcd(a,b) {
    while b {let r=a%b;a=b;b=r;}
    return a;
}
// Only repeated lines need a run index. A height of zero denotes the first
// interval with two occupancy masks. Positive heights denote AVL nodes
// (lo, hi, left, right, height) along the line's dominant axis.
fn ct_run_node(lo,hi,height) {
    let run=m_take(40);store64(run,lo);store64(run+8,hi);
    store64(run+16,0);store64(run+24,0);store64(run+32,height);return run;
}
fn ct_run_height(p) {
    if p {return load64(p+32);}
    return 0;
}
fn ct_run_update_height(p) {
    let a=ct_run_height(load64(p+16));let b=ct_run_height(load64(p+24));
    if a<b {a=b;}
    store64(p+32,a+1);return p;
}
// Lift the child at offset side (16 = left, 24 = right).
fn ct_run_rotate(p,side) {
    let child=load64(p+side);let other=40-side;
    store64(p+side,load64(child+other));store64(child+other,ct_run_update_height(p));
    return ct_run_update_height(child);
}
// Return the new root or zero on overlap or budget exhaustion. Check the
// entire search path before relinking. Touching is legal, but extending
// into a nonempty subtree could hide an overlap with the next run.
fn ct_insert_run(p,lo,hi) {
    if !p {return ct_run_node(lo,hi,1);}
    if !cg_step() {return 0;}
    let side=16;
    if hi<=load64(p) {
        if hi==load64(p) && !load64(p+16) {store64(p,lo);return p;}
    }else if lo>=load64(p+8) {
        if lo==load64(p+8) && !load64(p+24) {store64(p+8,hi);return p;}
        side=24;
    }else {return 0;}
    let child=ct_insert_run(load64(p+side),lo,hi);
    if !child {return 0;}
    store64(p+side,child);
    // Only a child that reached its parent's old height can unbalance it.
    let height=load64(child+32);
    if height<load64(p+32) {return p;}
    let other=40-side;
    if height>ct_run_height(load64(p+other))+1 {
        if ct_run_height(load64(child+other))>ct_run_height(load64(child+side)) {
            store64(p+side,ct_run_rotate(child,other));
        }
        return ct_run_rotate(p,side);
    }
    store64(p+32,height+1);return p;
}
// Replay contiguous runs into a private tree. Charge each occupied cell,
// skipping gaps in at most 64 shifts. Clear the bits instead of shifting
// the signed mask right so the high bit works on every target.
fn ct_expand_runs(tree,bits,start,step) {
    let bit=1;
    while bits {
        while !(bits&bit) {bit=bit<<1;start=start+step;}
        let end=start;
        while bits&bit {
            if !cg_step() {return 0;}
            bits=bits^bit;bit=bit<<1;end=end+step;
        }
        if step<0 {tree=ct_insert_run(tree,end,start);}
        else {tree=ct_insert_run(tree,start,end);}
        if !tree {return 0;}
        start=end;
    }
    return tree;
}
// The first edge defines cell zero. Equal-width intervals on this exact
// grid can only touch or coincide. Bits 0..63 on each side represent
// offsets 1..64 from the first edge, independent of insertion order.
fn ct_join_runs(slot,a,b,lo,hi) {
    let root=load64(slot);
    if lo>hi {let t=lo;lo=hi;hi=t;}
    if lo==hi {return 0;}
    if !root || !load64(root+32) {
        if a>b {let t=a;a=b;b=t;}
        let width=b-a;
        if !width {return 0;}
        if hi-lo==width {
            let offset=(lo-a)/width;
            if offset>= -64 && offset<=64 && offset*width==lo-a {
                if !cg_step() || !offset {return 0;}
                if !root {root=ct_run_node(a,b,0);store64(slot,root);}
                let side=root+24;
                if offset<0 {side=root+16;offset= -offset;}
                let bit=1<<(offset-1);let bits=load64(side);
                if bits&bit {return 0;}
                store64(side,bits|bit);return 1;
            }
        }
        // A different width, fractional offset or longer span needs the
        // general tree. Publish it only after the new interval also fits.
        let tree=ct_run_node(a,b,1);
        if root {
            tree=ct_expand_runs(tree,load64(root+16),a,-width);if !tree {return 0;}
            tree=ct_expand_runs(tree,load64(root+24),b,width);if !tree {return 0;}
        }
        root=tree;
    }
    let updated=ct_insert_run(root,lo,hi);
    if !updated {return 0;}
    store64(slot,updated);return 1;
}
fn ct_add_interval(table,mask,a,b) {
    let x=load64(b)-load64(a);let y=load64(b+8)-load64(a+8);let z=load64(b+16)-load64(a+16);
    let u=load64(a);let v=load64(a+8);let w=load64(a+16);
    let lo=0;let hi=0;
    // For an axis-parallel line the lattice representative simply zeros
    // its varying coordinate. Keep the two fixed coordinates unchanged.
    if !y && !z {
        if !x {return 0;}
        lo=u;hi=u+x;x=1;u=0;
    }else if !x && !z {lo=v;hi=v+y;y=1;v=0;}
    else if !x && !y {lo=w;hi=w+z;z=1;w=0;}
    else {
        let dx=cg_abs(x);let dy=cg_abs(y);let dz=cg_abs(z);
        let g=ct_gcd(ct_gcd(dx,dy),dz);
        let step=x;lo=u;
        if dy>dx {step=y;lo=v;}
        if dz>dx && dz>dy {step=z;lo=w;}
        hi=lo+step;
        if step<0 {g= -g;}
        if g!=1 {x=x/g;y=y/g;z=z/g;step=step/g;}
        // Choose the unique lattice point whose dominant coordinate is in
        // [0,step). Avoid overflowing a long edge crossed with its origin.
        let q=lo/step;if lo<0 && lo%step {q=q-1;}
        u=u-q*x;v=v-q*y;w=w-q*z;
    }
    // One row per lattice line holds the key, original endpoints, an
    // optional run index and the next line in this bucket.
    let h=x*15731+y*789221+z*3081653+u*73856093+v*19349663+w*83492791;
    let slot=table+(((h>>13)^(h>>23)^h)&mask)*8;let row=load64(slot);
    while row && cg_step() {
        if x==load64(row) && y==load64(row+8) && z==load64(row+16)
            && u==load64(row+24) && v==load64(row+32) && w==load64(row+40) {
            return ct_join_runs(row+64,load64(row+48),load64(row+56),lo,hi);
        }
        row=load64(row+72);
    }
    if cg_error {return 0;}
    let item=m_take(80);store64(item,x);store64(item+8,y);store64(item+16,z);
    store64(item+24,u);store64(item+32,v);store64(item+40,w);
    store64(item+48,lo);store64(item+56,hi);store64(item+64,0);
    store64(item+72,load64(slot));store64(slot,item);return 1;
}
// For small workspaces two line intercepts can be calculated without
// overflowing. They only select a bucket. Exact cross products plus an
// open interval test decide every match, including hash collisions.
// Larger coordinates use the exact lattice reduction above.
fn ct_short_points(points) {
    let i=0;
    while i<cg_count(points) {
        let v=cg_at(points,i);
        if !v || cg_abs(load64(v))>1000000000 || cg_abs(load64(v+8))>1000000000
            || cg_abs(load64(v+16))>1000000000 {return 0;}
        i=i+1;
    }
    return 1;
}
fn ct_same_line(a,b,c,d,k) {
    let start=load64(a+k);let length=load64(b+k)-start;
    let r=load64(c+k)-start;let s=load64(d+k)-start;
    let i=0;
    while i<24 {
        let x=load64(a+i);let span=load64(b+i)-x;
        if (load64(c+i)-x)*length!=span*r || (load64(d+i)-x)*length!=span*s {return 0;}
        i=i+8;
    }
    return 1;
}
// A singleton keeps its packed edge in one word. Index the optional run
// records by the same slot number. Split each 256-slot block into 16 pages
// of 16 words so scattered repeated lines need little extra storage.
fn ct_short_table(bins) {
    return cg_v(ct_edge_slots(bins),bins-1,cg_zero_words((bins+255)/256));
}
fn ct_run_page(slot) {
    let page=load64(slot);
    if !page {page=cg_zero_words(16);store64(slot,page);}
    return page;
}
fn ct_short_interval(index,points,edge,a,b) {
    let table=load64(index);let mask=load64(index+8);
    let x=load64(b)-load64(a);let y=load64(b+8)-load64(a+8);let z=load64(b+16)-load64(a+16);
    let u=load64(a);let v=load64(a+8);let w=load64(a+16);let axis=0;
    if cg_abs(y)>cg_abs(x) {let t=x;x=y;y=t;t=u;u=v;v=t;axis=8;}
    if cg_abs(z)>cg_abs(x) {let t=x;x=z;z=t;t=u;u=w;w=t;axis=16;}
    if !x {return 0;}
    // Collinear edges choose the same dominant axis and rational
    // intercepts even with reversed orientation and unequal lengths.
    let p=((u+31415927)*y-v*x)/x;let q=((u-27182819)*z-w*x)/x;
    let h=p*73856093+q*19349663+axis;
    h=h^(h>>23)^(h<<17);
    let key=(h& -1099511627776);let pos=(h^(h>>15))&mask;let first=pos;
    let slot=table+pos*8;let old=load64(slot);
    while old && cg_step() {
        if (old& -1099511627776)==key {
            let c=load64(points+(((old>>20)&1048575)-1)*8);let d=load64(points+((old&1048575)-1)*8);
            // A matching hash is insufficient. Verify both endpoints against
            // the candidate line before using this slot's run index.
            if ct_same_line(a,b,c,d,axis) {
                let block=ct_run_page(load64(index+16)+(pos>>8)*8);
                let page=ct_run_page(block+((pos>>4)&15)*8);
                return ct_join_runs(page+(pos&15)*8,load64(c+axis),load64(d+axis),load64(a+axis),load64(b+axis));
            }
        }
        pos=(pos+1)&mask;
        if pos==first {return cg_fail("Mesh interval table exhausted");}
        slot=table+pos*8;old=load64(slot);
    }
    if cg_error {return 0;}
    store64(slot,key|(edge&1099511627775));return 1;
}
// The compact index has pages for repeated lines. A zero page directory
// selects the full lattice keys, including for large coordinates.
fn ct_line_index(points,triangles) {
    let bins=cg_table_size(triangles*3);
    if triangles>=128 && cg_count(points)<=triangles*4 && ct_short_points(points) {
        while bins<triangles*3 && bins<2097152 {bins=bins*2;}
        return ct_short_table(bins);
    }
    return cg_v(cg_zero_words(bins),bins-1,0);
}
fn ct_check_interval(index,vertices,edge,a,b) {
    if !cg_step() {return 0;}
    if !load64(index+16) {return ct_add_interval(load64(index),load64(index+8),a,b);}
    return ct_short_interval(index,vertices,edge,a,b);
}
// Vertex cycles have established one edge in each direction. Walk the
// active face rows in order and check only the increasing vertex IDs.
// Both surface records and STL triangles start with three vertex pointers.
fn ct_face_intervals(points,triangles,rows,stride) {
    let index=ct_line_index(points,triangles);let vertices=load64(points+16);
    let end=rows+triangles*stride;
    while rows<end {
        let a=load64(rows);let b=load64(rows+8);let c=load64(rows+16);
        let i=load64(a+24)+1;let j=load64(b+24)+1;let k=load64(c+24)+1;
        if i==j || j==k || k==i {return 0;}
        if i<j && !ct_check_interval(index,vertices,(i<<20)|j,a,b) {return 0;}
        if j<k && !ct_check_interval(index,vertices,(j<<20)|k,b,c) {return 0;}
        if k<i && !ct_check_interval(index,vertices,(k<<20)|i,c,a) {return 0;}
        rows=rows+stride;
    }
    return 1;
}
// Callers with just a paired edge set have no face order to follow.
fn ct_disjoint_edges(links,points,triangles) {
    if cg_error || load64(links+16) || load64(links+24) {return 0;}
    let index=ct_line_index(points,triangles);let vertices=load64(points+16);
    let at=load64(links);let end=at+8*(load64(links+8)+1);
    while at<end {
        let edge=load64(at);at=at+8;
        if edge {
            let a=cg_at(points,((edge>>20)&1048575)-1);let b=cg_at(points,(edge&1048575)-1);
            if !a || !b || !ct_check_interval(index,vertices,edge,a,b) {return 0;}
        }
    }
    return 1;
}
// Coarse prefix masks prune the candidate list for repeated short edge
// queries. A range is the XOR of two nested prefixes. The expanded
// boxes and full-precision cross products still decide every hit.
fn ct_split_masks(points) {
    let count=load64(points);let words=(count+63)>>6;
    if count<48 || count>1024 || !native_lowering_active() {return 0;}
    let cost=6*count+195*words;
    if cg_work+cost>cg_work_limit || !cg_charge(cost) {return 0;}
    let data=load64(points+16);let index=m_take(88);
    store64(index,data);store64(index+8,words*8);
    let axis=0;
    while axis<24 {
        let start=load64(load64(data)+axis);let high=start;let j=1;
        while j<count {
            let v=load64(load64(data+8*j)+axis);
            if v<start {start=v;}else if v>high {high=v;}
            j=j+1;
        }
        start=start-100;
        let shift=word_high_bit(high+100-start)-5;
        let table=cg_zero_words(words*65);
        store64(index+16+axis,start);store64(index+40+axis,shift);store64(index+64+axis,table);
        let i=0;
        while i<count {
            let bin=(load64(load64(data+8*i)+axis)-start)>>shift;
            let p=table+((bin+1)*words+(i>>6))*8;
            store64(p,load64(p)|(1<<(63-(i&63))));i=i+1;
        }
        let p=table+words*8;let end=p+words*512;
        while p<end {store64(p,load64(p)|load64(p-words*8));p=p+8;}
        axis=axis+8;
    }
    return index;
}
fn ct_split_query(index,query) {
    let data=load64(index);let width=load64(index+8);
    if !cg_charge((width>>3)+1) {return 0;}
    let x0=load64(index+64)+((load64(query)-load64(index+16))>>load64(index+40))*width;
    let x1=load64(index+64)+(((load64(query+24)-load64(index+16))>>load64(index+40))+1)*width;
    let y0=load64(index+72)+((load64(query+8)-load64(index+24))>>load64(index+48))*width;
    let y1=load64(index+72)+(((load64(query+32)-load64(index+24))>>load64(index+48))+1)*width;
    let z0=load64(index+80)+((load64(query+16)-load64(index+32))>>load64(index+56))*width;
    let z1=load64(index+80)+(((load64(query+40)-load64(index+32))>>load64(index+56))+1)*width;
    let i=0;
    while i<width {
        let mask=(load64(x0+i)^load64(x1+i))&(load64(y0+i)^load64(y1+i))&(load64(z0+i)^load64(z1+i));
        while mask && cg_step() {
            let bit=word_high_bit(mask);mask=mask^(1<<bit);
            let v=load64(data+(63-bit)*8);
            if load64(v)>=load64(query) && load64(v)<=load64(query+24)
                && load64(v+8)>=load64(query+8) && load64(v+8)<=load64(query+32)
                && load64(v+16)>=load64(query+16) && load64(v+16)<=load64(query+40) {
                ct_edge_candidate(v,query);
            }
        }
        i=i+8;data=data+512;
    }
    return 0;
}
fn ct_find_splits(links) {
    let points=cg_array();let i=0;
    while i<=load64(links+8) && !cg_error {
        let edge=load64(load64(links)+i*8);
        if edge && !(edge>>40) {
            let a=cg_at(cg_mesh_vertices,(edge>>20)-1);let b=cg_at(cg_mesh_vertices,(edge&1048575)-1);
            if load64(a+40)!=points {cg_push(points,a);store64(a+40,points);}
            if load64(b+40)!=points {cg_push(points,b);store64(b+40,points);}
        }
        i=i+1;
    }
    let index=ct_split_masks(points);let tree=0;
    if !index {tree=cg_kd_build(points,0,cg_count(points)-1,0);}
    return cg_v(tree,index,points);
}
// Charge every inversion so adversarially dense boundaries stay bounded.
fn ct_sort_splits(data,m) {
    let k=1;let tie=0;
    while k<m && !cg_error {
        let x=load64(data+k*8);let pos=k;
        while pos && load64(load64(data+pos*8-8))>load64(x) && cg_step() {
            store64(data+pos*8,load64(data+pos*8-8));pos=pos-1;
        }
        if pos && load64(load64(data+pos*8-8))==load64(x) {tie=1;}
        store64(data+pos*8,x);k=k+1;
    }
    return tie;
}
fn ct_repair(faces,links) {
    if !load64(links+16) {return !load64(links+24);}
    let search=ct_find_splits(links);let tree=load64(search);let index=load64(search+8);
    let query=m_take(88);let splits=cg_array();
    let i=0;
    while i<cg_count(faces) && !cg_error {
        let face=cg_at(faces,i);let ring=load64(face);let n=load64(ring);
        let edges=load64(face+16);let changed=0;let j=0;let corners=load64(ring+16);
        while j<n && !cg_error {
            let slot=load64(edges+j*8);
            if changed {cg_push(changed,load64(corners+j*8));}
            if !(load64(slot)>>40) {
                let a=load64(corners+j*8);let b=load64(corners+j*8+8);
                store64(splits,0);cg_prepare_edge(query,a,b,splits);
                if index {ct_split_query(index,query);}else {cg_edge_query_prepared(tree,query);}
                let m=load64(splits);let data=load64(splits+16);
                if m && !changed {
                    changed=cg_reserve(n+m);let k=0;
                    while k<=j && !cg_error {cg_push(changed,load64(corners+k*8));k=k+1;}
                }
                if m>1 && ct_sort_splits(data,m) && index && !cg_error {
                    // Preserve the tree's deterministic tie break on an
                    // ambiguous projection. Its partitioning reorders the
                    // points, so retire the masks for all later queries.
                    let points=load64(search+16);index=0;
                    tree=cg_kd_build(points,0,load64(points)-1,0);
                    store64(splits,0);cg_edge_query_prepared(tree,query);
                    m=load64(splits);data=load64(splits+16);
                    ct_sort_splits(data,m);
                }
                if m && !cg_error {
                    // Retire only the subdivided edge. The new half-edges
                    // pair with the existing opposite, shorter segments.
                    store64(slot,load64(slot)|1099511627776);
                    store64(links+16,load64(links+16)-1);
                    let k=0;let prev=a;
                    while k<m && !cg_error {
                        let p=load64(load64(data+k*8)+8);
                        ct_link(links,prev,p);cg_push(changed,p);prev=p;k=k+1;
                    }
                    if !cg_error {ct_link(links,prev,b);}
                }
            }
            j=j+1;
        }
        if changed {store64(face,changed);}
        i=i+1;
    }
    return !load64(links+16) && !load64(links+24) && !cg_error;
}
// A clipped sliver can become a straight segment after welding. Do not
// register its edges: adjacent faces still have to pair on their own.
fn ct_has_area(data,count) {
    let a=load64(data);let b=load64(data+8);let i=2;
    let u=load64(b)-load64(a);let v=load64(b+8)-load64(a+8);let w=load64(b+16)-load64(a+16);
    while i<count {
        let c=load64(data+i*8);
        let x=load64(c)-load64(a);let y=load64(c+8)-load64(a+8);let z=load64(c+16)-load64(a+16);
        if u*y!=x*v || u*z!=x*w || v*z!=y*w {return 1;}
        i=i+1;
    }
    return 0;
}
// Welded face rows contain a ring, its supporting normal and per-edge links.
fn ct_boundary(polys,links) {
    let faces=cg_reserve(cg_count(polys));let i=0;
    while i<cg_count(polys) && !cg_error {
        let poly=cg_at(polys,i);let src=load64(poly);let n=load64(src);
        let ring=cg_reserve(n+1);let edges=m_take(n*8);let j=0;let m=0;let prev=0;
        if !cg_charge(n) {return faces;}
        while j<n && !cg_error {
            let p=cg_weld(load64(load64(src+16)+j*8));
            if p && p!=prev {store64(ring+32+m*8,p);m=m+1;prev=p;}
            j=j+1;
        }
        if cg_error {return faces;}
        if m && load64(ring+32)==prev {m=m-1;}
        if m>=3 && ct_has_area(ring+32,m) {
            store64(ring,m);
            // Close the scratch ring explicitly. The extra reference
            // stays outside the vertex count for later triangulation.
            let a=load64(ring+32);store64(ring+32+m*8,a);j=0;
            while j<m && !cg_error {
                let b=load64(ring+40+j*8);
                store64(edges+j*8,ct_link(links,a,b));a=b;j=j+1;
            }
            cg_push_face(faces,cg_v(ring,load64(poly+8),edges));
        }
        i=i+1;
    }
    return faces;
}
// Pick a stable projection onto the two axes perpendicular to the dominant
// component of the plane normal. Swap them for negative winding.
fn ct_axis(normal) {
    let k=0;
    if cg_abs(load64(normal+8))>cg_abs(load64(normal)) {k=8;}
    if cg_abs(load64(normal+16))>cg_abs(load64(normal+k)) {k=16;}
    return k;
}
fn ct_turn(a,b,c,x,y) {
    let u=load64(b+x)-load64(a+x);let v=load64(b+y)-load64(a+y);
    let s=load64(c+x)-load64(a+x);let t=load64(c+y)-load64(a+y);
    let size=cg_abs(u)+cg_abs(v)+cg_abs(s)+cg_abs(t);
    if size>3000000000 {
        let det=f64_sub(f64_mul(f64_from_i64(u),f64_from_i64(t)),f64_mul(f64_from_i64(v),f64_from_i64(s)));
        return f64_gt(det,f64_from_i64(size*2));
    }
    return u*t-v*s>size*2;
}
// Indexed mesh header: triangle count, capacity, packed triples of vertex
// pointers, closure, bounds, volume in millionths of mm^3, normal spans,
// exact vertex snapshot, canonical point array, prepared import view and
// topology status (0 unproved, 1 owned and paired, 2 borrowed and paired).
// An XL index may need 24 MiB for one million triangles. The regular arena
// accepts allocations below 16 MiB and explicit 32/64 MiB blocks above it.
fn ct_storage(bytes) {
    if bytes<16777216 {return m_take(bytes);}
    if bytes<=33554432 {return m_take_block(33554432);}
    if bytes<=67108864 {return m_take_block(67108864);}
    return cg_fail("Indexed mesh exceeds the workspace budget");
}
fn ct_mesh(capacity,spans) {
    let mesh=m_take(88);store64(mesh+56,0);store64(mesh+64,0);store64(mesh+72,0);store64(mesh+80,0);
    if capacity>cg_triangle_limit {capacity=cg_triangle_limit;}
    store64(mesh,0);store64(mesh+8,capacity);store64(mesh+16,ct_storage(24*capacity));
    store64(mesh+24,0);store64(mesh+32,0);store64(mesh+40,0);store64(mesh+48,spans);
    return mesh;
}
fn ct_triangle(mesh,a,b,c) {
    let count=load64(mesh);let data=load64(mesh+16);
    if count==load64(mesh+8) {
        if count>=cg_triangle_limit {
            return cg_fail(m_cat("Preview exceeds ",m_cat(m_int(cg_triangle_limit)," triangles; reduce design complexity")));
        }
        let cap=count*2+8;if cap>cg_triangle_limit {cap=cg_triangle_limit;}
        let grown=ct_storage(cap*24);if !grown {return 0;}let k=0;
        while k<count*24 {store64(grown+k,load64(data+k));k=k+8;}
        data=grown;store64(mesh+8,cap);store64(mesh+16,data);
    }
    let p=data+count*24;store64(p,a);store64(p+8,b);store64(p+16,c);
    store64(mesh,count+1);return 1;
}
fn ct_triangulate(mesh,ring,normal) {
    // All BSP faces are convex. Pick an anchor that doesn't cut across
    // collinear boundary runs, preserving every shared edge subdivision.
    if cg_exchange_facets {return ct_center_fan(mesh,ring);}
    let n=load64(ring);let points=load64(ring+16);let k=ct_axis(normal);
    let x=(k+8)%24;let y=(k+16)%24;
    if load64(normal+k)<0 {let swap=x;x=y;y=swap;}
    if n==3 {
        let a=load64(points);let b=load64(points+8);let c=load64(points+16);
        if ct_turn(a,b,c,x,y) || cg_normal(cg_cross(cg_sub(b,a),cg_sub(c,a))) {return ct_triangle(mesh,a,b,c);}
    }
    if n==4 {
        let a=load64(points);let b=load64(points+8);let c=load64(points+16);let d=load64(points+24);
        if ct_turn(a,b,c,x,y) && ct_turn(a,c,d,x,y) {
            ct_triangle(mesh,a,b,c);return ct_triangle(mesh,a,c,d);
        }
    }
    let i=0;
    while i<n && cg_charge(n-2) {
        let a=load64(points+i*8);let j=1;let b=load64(points+((i+1)%n)*8);
        let before=load64(mesh);let valid=1;
        while valid && j<n-1 && !cg_error {
            let c=load64(points+((i+j+1)%n)*8);
            if !ct_turn(a,b,c,x,y) {valid=0;}
            else {ct_triangle(mesh,a,b,c);b=c;j=j+1;}
        }
        if j==n-1 {return 1;}
        store64(mesh,before);i=i+1;
    }
    if cg_error {return 0;}
    // Every side may have been subdivided. A single interior point then
    // gives a valid fan without dropping any of the collinear vertices.
    return ct_center_fan(mesh,ring);
}
fn ct_center_fan(mesh,ring) {
    let n=load64(ring);let points=load64(ring+16);
    let sx=0;let sy=0;let sz=0;let i=0;
    while i<n {
        let p=load64(points+i*8);sx=sx+load64(p);sy=sy+load64(p+8);sz=sz+load64(p+16);i=i+1;
    }
    let center=cg_weld(cg_v(sx/n,sy/n,sz/n));
    if !center {return 0;}
    let prev=load64(points);i=0;
    while i<n && !cg_error {
        let p=load64(points+((i+1)%n)*8);
        if !cg_normal(cg_cross(cg_sub(prev,center),cg_sub(p,center))) {return cg_fail("Degenerate face after vertex welding");}
        ct_triangle(mesh,center,prev,p);prev=p;i=i+1;
    }
    return !cg_error;
}
// Translate to a mesh vertex before accumulating tetrahedra, then round
// once. Individual integer determinants overflow at metre-scale coordinates.
fn ct_large_volume(mesh) {
    if !load64(mesh) {return 0;}
    let p=load64(mesh+16);let end=p+load64(mesh)*24;
    let origin=load64(p);let x=load64(origin);let y=load64(origin+8);let z=load64(origin+16);
    let sum=f64_from_i64(0);
    while p<end {
        let a=load64(p);let b=load64(p+8);let c=load64(p+16);
        let ax=f64_from_i64(load64(a)-x);let ay=f64_from_i64(load64(a+8)-y);let az=f64_from_i64(load64(a+16)-z);
        let bx=f64_from_i64(load64(b)-x);let by=f64_from_i64(load64(b+8)-y);let bz=f64_from_i64(load64(b+16)-z);
        let cx=f64_from_i64(load64(c)-x);let cy=f64_from_i64(load64(c+8)-y);let cz=f64_from_i64(load64(c+16)-z);
        let u=f64_mul(ax,f64_sub(f64_mul(by,cz),f64_mul(bz,cy)));
        let v=f64_mul(ay,f64_sub(f64_mul(bz,cx),f64_mul(bx,cz)));
        let w=f64_mul(az,f64_sub(f64_mul(bx,cy),f64_mul(by,cx)));
        sum=f64_add(sum,f64_add(u,f64_add(v,w)));p=p+24;
    }
    return f64_to_i64_round(f64_div(sum,f64_from_i64(6000000000000)));
}
// For parts spanning at most a metre the cross product fits in i64.
// Split before the final product to avoid overflowing the determinant,
// retaining billionths of mm^3. Carry the remainder across all triangles.
fn ct_product(a,c) {
    if !a || !c {return 0;}
    let high=c/1000000000;
    return a*high+a*(c-high*1000000000)/1000000000;
}
fn ct_volume(mesh,box) {
    if !load64(mesh) {return 0;}
    let x=load64(box);let y=load64(box+8);let z=load64(box+16);
    if load64(box+24)-x>1000000000 || load64(box+32)-y>1000000000 || load64(box+40)-z>1000000000 {
        return ct_large_volume(mesh);
    }
    let p=load64(mesh+16);let end=p+load64(mesh)*24;
    let sum=0;let carry=0;
    while p<end {
        let a=load64(p);let b=load64(p+8);let c=load64(p+16);
        // Integrate x times the x component of the surface normal.
        // On each triangle the mean x is exactly the centroid x. This
        // divergence integral needs one projected area per triangle.
        let dx=(load64(a)-x)+(load64(b)-x)+(load64(c)-x);
        let y0=load64(a+8);let z0=load64(a+16);
        let area=(load64(b+8)-y0)*(load64(c+16)-z0)-(load64(b+16)-z0)*(load64(c+8)-y0);
        let det=ct_product(dx,area);
        let q=det/6000;sum=sum+q;carry=carry+det-q*6000;p=p+24;
    }
    if carry<0 {return sum+(carry-3000)/6000;}
    return sum+(carry+3000)/6000;
}
// A checked surface carries an exact snapshot of its welded coordinates.
// A changed corner, vertex ID or coordinate invalidates the shortcut.
fn ct_snapshot(mesh) {
    let n=cg_count(cg_mesh_vertices);
    if load64(mesh)<256 || n>65536 {return 0;}
    let snapshot=m_take(n*32+8);store64(snapshot,n);
    cp_run(cp_snapshot_job,cg_v(snapshot+8,load64(cg_mesh_vertices+16),0),n,8192);
    store64(mesh+56,snapshot);return 1;
}
fn ct_pristine(polys,source,n) {
    let snapshot=load64(source+56);
    if !snapshot || load64(snapshot)!=n || load64(polys)!=load64(source) {return 0;}
    snapshot=snapshot+8;
    let list=load64(source+64);
    if list {
        if load64(list)!=n {return 0;}
        list=load64(list+16);
    }
    let ctx=m_take(40+cp_width*8);
    store64(ctx,load64(source+16));store64(ctx+8,load64(polys+16));
    store64(ctx+16,n);store64(ctx+24,snapshot);store64(ctx+32,list);
    let lanes=cp_run(cp_verify_job,ctx,load64(source),4096);let i=0;
    while i<lanes {
        if !load64(ctx+40+i*8) {return 0;}
        i=i+1;
    }
    return 1;
}
// Reuse the proven weld separation, visiting vertices in first-corner
// order. A prepared view is read-only and has no spatial links. Index
// a private copy before any edit that can add vertices or change links.
fn ct_reindex(source,n,borrow) {
    let count=load64(source);
    if !cg_charge(count*3+n) {return 0;}
    let mesh=ct_mesh(count,0);
    let data=load64(source+16);let end=data+count*24;let dst=load64(mesh+16);
    let mapped=cg_zero_words(n);let points=cg_reserve(n);let order=load64(points+16);
    let pool=m_take(n*48);let m=0;
    while data<end {
        let v=load64(data);let key=load64(v+24);let p=load64(mapped+8*key);
        if !p {
            p=pool+m*48;store64(p,load64(v));store64(p+8,load64(v+8));store64(p+16,load64(v+16));
            store64(p+24,m);store64(p+40,0);
            if borrow {store64(p+32,0);}
            else {
                let slot=cg_vertex_bucket(p);
                store64(p+32,load64(slot));store64(slot,p);
            }
            store64(order+m*8,p);m=m+1;store64(mapped+8*key,p);
        }
        store64(dst,p);dst=dst+8;data=data+8;
    }
    store64(points,m);
    if borrow {store64(mesh+64,points);}else {cg_mesh_vertices=points;}
    store64(mesh,count);store64(mesh+24,1);store64(mesh+32,load64(source+32));
    store64(mesh+40,load64(source+40));store64(mesh+80,1+borrow);
    return mesh;
}
// An indexed surface already passed edge and vertex-fan checks in
// cm_finish. Keep its immutable corners and remap them in face order.
// A changed ring or newly coincident points require a fresh boundary.
fn ct_surface(polys,spans,source,n) {
    let count=cg_count(polys);
    if count!=load64(source) || count>cg_triangle_limit || n>cg_vertex_limit {return 0;}
    if load64(source+56) {
        // A changed point invalidates the cached bounds and volume too.
        if !ct_pristine(polys,source,n) {return 0;}
        if !spans {return ct_reindex(source,n,0);}
    }
    let mesh=ct_mesh(count,spans);let mapped=cg_zero_words(n);
    let at=load64(source+16);let dest=load64(mesh+16);let i=0;
    while i<count && cg_charge(3) {
        let face=cg_at(polys,i);let ring=load64(face);
        if load64(ring)!=3 {return 0;}
        let points=load64(ring+16);let j=0;
        while j<24 {
            let p=load64(at+j);
            if p!=load64(points+j) {return 0;}
            let key=load64(p+24);if key<0 || key>=n {return 0;}
            let v=load64(mapped+8*key);
            if !v {
                let index=cg_count(cg_mesh_vertices);v=cg_weld(p);
                if !v || load64(v+24)!=index {return 0;}
                store64(mapped+8*key,v);
            }
            store64(dest+j,v);j=j+8;
        }
        at=at+24;dest=dest+24;i=i+1;
        if spans {store64(mesh,i);ct_span(spans,mesh,load64(face+8));}
    }
    if cg_error {return 0;}
    store64(mesh,count);store64(mesh+24,1);
    store64(mesh+32,load64(source+32));store64(mesh+40,load64(source+40));return mesh;
}
// A newly built prism has a contiguous vertex block. Its faces already
// share those points. Weld the block once and remap the references without
// a spatial search per corner. Retain the same directed edge check. Edits,
// coincident points and T-junctions use the general mesh path below.
fn ct_packed(polys,spans) {
    let source=load64(polys+24);let n=load64(source+8);let pool=load64(source);
    if !pool {return ct_surface(polys,spans,load64(source+16),n);}
    if cg_count(cg_mesh_vertices) || n>cg_vertex_limit || !cg_charge(n) {return 0;}
    let box=m_take(48);let k=0;
    while k<24 {store64(box+k,load64(pool+k));store64(box+24+k,load64(pool+k));k=k+8;}
    let i=0;
    while i<n && !cg_error {
        let v=pool+i*32;cg_weld(v);
        let x=load64(v);let y=load64(v+8);let z=load64(v+16);
        if x<load64(box) {store64(box,x);}else if x>load64(box+24) {store64(box+24,x);}
        if y<load64(box+8) {store64(box+8,y);}else if y>load64(box+32) {store64(box+32,y);}
        if z<load64(box+16) {store64(box+16,z);}else if z>load64(box+40) {store64(box+40,z);}
        i=i+1;
    }
    if cg_count(cg_mesh_vertices)!=n || cg_error {return 0;}
    let vertices=load64(cg_mesh_vertices+16);let count=load64(polys);
    let links=ct_links(n*12);let mesh=ct_mesh(n*2-4,spans);i=0;
    let ring=cg_reserve(n);
    while i<count && !cg_error {
        let face=cg_at(polys,i);let raw=load64(face);let normal=load64(face+8);
        let m=load64(raw);let data=load64(raw+16);
        if m>n || m<3 || !cg_charge(m) {return 0;}
        let j=0;let points=load64(ring+16);let prev=0;
        while j<m && !cg_error {
            let at=load64(data+j*8)-pool;
            if at<0 || at>=n*32 || (at&31) {return 0;}
            let point=load64(vertices+((at>>5)*8));
            if prev {ct_link(links,prev,point);}
            store64(points+j*8,point);prev=point;j=j+1;
        }
        if cg_error {return 0;}
        let first=load64(points);ct_link(links,prev,first);
        if m==3 {ct_triangle(mesh,first,load64(points+8),load64(points+16));}
        else if m==4 {
            ct_triangle(mesh,first,load64(points+8),load64(points+16));
            ct_triangle(mesh,first,load64(points+16),load64(points+24));
        }else {store64(ring,m);ct_triangulate(mesh,ring,normal);}
        if spans && !cg_error {ct_span(spans,mesh,normal);}
        i=i+1;
    }
    if cg_error || load64(links+16) || load64(links+24) || load64(mesh)!=n*2-4 {return 0;}
    let volume=ct_volume(mesh,box);
    store64(mesh+40,volume);store64(mesh+24,volume>0);store64(mesh+32,box);return mesh;
}
fn ct_span(spans,mesh,normal) {
    let span=cg_json_array();cg_json_push(span,j_number(load64(mesh)));
    let k=0;
    while k<24 {cg_json_push(span,cg_json_number(load64(normal+k)/1000));k=k+8;}
    return cg_json_push(spans,span);
}
fn ct_index(polys,spans) {return ct_build_index(polys,spans,1);}
// Surface editing consumes just the triangles. Its final validation
// computes volume and bounds after duplicate removal and contraction.
fn ct_build_index(polys,spans,measure) {
    if !cg_exchange_facets && polys && load64(polys+24) && !cg_count(cg_mesh_vertices) {
        let packed=ct_packed(polys,spans);if packed {return packed;}
        if spans {store64(spans+16,0);store64(spans+40,0);}
        cg_vertex_index(cg_mesh_bin_mask+1);
    }
    let occurrences=0;let face_index=0;
    while face_index<cg_count(polys) {
        occurrences=occurrences+load64(load64(cg_at(polys,face_index)));face_index=face_index+1;
    }
    let links=ct_links(occurrences*2);
    let faces=ct_boundary(polys,links);
    let closed=ct_repair(faces,links);
    let mesh=ct_mesh(cg_count(faces)*2,spans);
    let i=0;
    while i<cg_count(faces) && !cg_error {
        let face=cg_at(faces,i);let normal=load64(face+8);
        ct_triangulate(mesh,load64(face),normal);
        if spans && !cg_error {ct_span(spans,mesh,normal);}
        i=i+1;
    }
    if measure && !cg_error {
        let box=cg_shape_bounds(faces);let volume=ct_volume(mesh,box);store64(mesh+40,volume);
        store64(mesh+24,closed && volume>0);store64(mesh+32,box);
    }
    return mesh;
}
