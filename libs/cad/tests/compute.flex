// The ordinary import must continue to run on CPU-only targets.
import "cad";

fn test_compute_sqrt() {
    m_assert(cg_sqrt(0)==0 && cg_sqrt(2)==1 && cg_sqrt(4)==2,"Integer square roots");
    m_assert(cg_sqrt(9223372036854775807)==3037000499,"Signed word maximum");
    let r=3037000499;
    m_assert(cg_sqrt(r*r-1)==r-1 && cg_sqrt(r*r)==r && cg_sqrt(r*r+1)==r,"Largest integer square");
    r=94906266;
    m_assert(cg_sqrt(r*r-1)==r-1 && cg_sqrt(r*r)==r && cg_sqrt(r*r+1)==r,"Above binary64's exact integers");
    let i=2;
    while i<3037000500 {
        m_assert(cg_sqrt(i*i)==i && cg_sqrt(i*i-1)==i-1 && cg_sqrt(i*i+1)==i,"Around a perfect square");
        i=i*2+1;
    }
    return 0;
}
fn test_compute_pairs() {
    cad_begin();cad_compute_reset_stats();let boxes=cg_array();let f=0;
    while f<3 {
        let i=0;
        while i<35 {
            let b=m_take(48);let x=i*10-5;
            if i==33 {x=x+f-1;}
            store64(b,x);store64(b+8,-10);store64(b+16,-30);
            store64(b+24,x+10);store64(b+32,20);store64(b+40,0);
            cg_push(boxes,b);i=i+1;
        }
        f=f+1;
    }
    let batch=cad_overlap_batch(boxes,35,3,0);
    m_assert(batch && cad_pair_candidate(batch,0,33,32),"Reversed pair in second mask word");
    m_assert(!cad_pair_candidate(batch,1,32,33) && !cad_pair_candidate(batch,2,32,33),"Contact and separation");
    m_assert(!cad_pair_candidate(batch,0,32,32) && cad_pair_candidate(batch,2,33,34),"Diagonal and moving box");
    let padded=cad_overlap_batch(boxes,35,3,1);
    m_assert(cad_pair_candidate(padded,1,31,32) && !cad_pair_candidate(padded,2,32,33),"Strict margin");
    let stats=cad_compute_stats();
    m_assert(j_integer(stats,"cpu_jobs")==2 && !j_integer(stats,"gpu_jobs"),"Portable dispatch stats");
    m_assert(!cad_pair_candidate(batch,3,0,1) && cg_error,"Out-of-bounds pose");
    cad_begin();m_assert(!cad_overlap_batch(boxes,34,3,0) && cg_error,"Incomplete frame");
    cad_begin();cg_work_limit=120;
    m_assert(!cad_overlap_batch(boxes,35,3,0) && cg_error,"Account for every pair");
    cad_begin();let two=cg_array();cg_push(two,cg_at(boxes,0));cg_push(two,cg_at(boxes,1));
    cg_deadline=m_now()-1;
    m_assert(!cad_overlap_batch(two,2,1,0) && cg_error,"Deadline applies to a single pair");
    cad_begin();store64(cg_at(boxes,0),500);
    m_assert(!cad_overlap_batch(boxes,35,3,0) && cg_error,"Inverted bound");
    return 0;
}
// The endpoint sweep starts at 64 boxes. Compare the packed rows to
// the scalar predicate with ties, zero widths, a partial last word and
// a distant outlier that puts many endpoints in a single bucket.
fn test_compute_box_rows() {
    cad_begin();cg_deadline=m_now()+30000;
    let n=65;let boxes=cg_reserve(n*2);let i=0;
    while i<2*n {
        let v=m_take(48);let x=i%13-6;let y=i%3-1;let z=i%7-3;
        if i==n {x=4999999000;}
        store64(v,x);store64(v+8,y);store64(v+16,z);
        store64(v+24,x+i%4);store64(v+32,y+2);store64(v+40,z+i%3);
        cg_push(boxes,v);i=i+1;
    }
    let margin=0;
    while margin<=1 {
        let batch=cad_overlap_batch(boxes,n,2,margin);
        m_assert(batch && !cg_error,"Packed endpoint sweep");
        i=0;
        while i<2*n {
            let frame=i/n;let j=i%n;
            while j<n {
                let expected=i%n!=j && cg_box_near(cg_at(boxes,i),cg_at(boxes,frame*n+j),margin);
                m_assert(cad_pair_candidate(batch,frame,j,i%n)==expected,"Sweep agrees with direct contact test");
                j=j+1;
            }
            i=i+1;
        }
        margin=margin+1;
    }
    return 0;
}
// Sorted lower and upper endpoints give contiguous rows. Tied
// endpoints, degenerate intervals and the unused last bits matter.
fn compute_check_rows(boxes,margin) {
    let n=cg_count(boxes);let stride=(n+31)>>5;
    let batch=cad_overlap_batch(boxes,n,1,margin);
    m_assert(batch && !cg_error,"Box sweep");
    let i=0;
    while i<n {
        let row=load64(batch)+8*stride*i;let j=0;
        while j<stride*32 {
            let expected=j>i && j<n && cg_box_near(cg_at(boxes,i),cg_at(boxes,j),margin);
            m_assert(((load64(row+(j>>5)*8)>>(j&31))&1)==expected,"Packed intervals including word padding");
            j=j+1;
        }
        i=i+1;
    }
    return 0;
}
// Repeated extents, tied starts and strict contacts in unsorted rows.
// Including the minimum and maximum nm coordinates can crowd a single
// coarse bucket. The direct fallback must clear partial results.
fn test_compute_repeated_extents() {
    cad_begin();cg_deadline=m_now()+30000;
    let n=97;let boxes=cg_reserve(n);let i=0;
    while i<n {
        let v=m_take(48);let x=((i*i+17*i)%97)*2-96;
        store64(v,x);store64(v+8,i/3);store64(v+16,0);
        store64(v+24,x+10);store64(v+32,i/3+9);store64(v+40,1);
        cg_push(boxes,v);i=i+1;
    }
    let variant=0;
    while variant<5 {
        let margin=0;
        if variant==1 {margin=4;}
        if variant==2 || variant==3 {
            i=0;
            while i<n {let v=cg_at(boxes,i);store64(v+24,load64(v));i=i+1;}
            if variant==2 {margin=10;}
        }
        if variant==4 {
            i=0;
            while i<n {
                let v=cg_at(boxes,i);let x=i;
                if !i {x= -5000000000;}if i==n-1 {x=4999999990;}
                store64(v,x);store64(v+24,x+10);i=i+1;
            }
            // Keep the crowded bucket in ascending arrival order.
            store64(cg_at(boxes,1),2);store64(cg_at(boxes,1)+24,12);
            store64(cg_at(boxes,2),1);store64(cg_at(boxes,2)+24,11);
        }
        compute_check_rows(boxes,margin);
        variant=variant+1;
    }
    return 0;
}
fn test_compute_sorted_rows() {
    cad_begin();cg_deadline=m_now()+30000;
    let n=97;let boxes=cg_reserve(n);let i=0;
    while i<n {
        let v=m_take(48);let x=i%3;let y=i/2*3;
        store64(v,x);store64(v+8,y);store64(v+16,0);
        store64(v+24,x+4);store64(v+32,y+6);store64(v+40,1);
        cg_push(boxes,v);i=i+1;
    }
    let data=load64(boxes+16);
    m_assert(!cp_sorted(data,n,0,0) && cp_sorted(data,n,0,8),"Seed on the second axis");
    store64(cg_at(boxes,32)+32,99);
    m_assert(!cp_sorted(data,n,0,8),"A decreasing upper endpoint needs the ordinary sweep");
    let variant=0;
    while variant<4 {
        let width=6;let margin=0;
        if variant==1 {width=0;}
        if variant==2 {width=0;margin=3;}
        if variant==3 {width=123;}
        i=0;
        while i<n {
            let v=cg_at(boxes,i);store64(v+32,load64(v+8)+width);i=i+1;
        }
        m_assert(cp_sorted(data,n,margin,8)==(variant!=1),"Expanded widths must be positive");
        compute_check_rows(boxes,margin);
        variant=variant+1;
    }
    return 0;
}
// Unique hashes can be discarded. When hashes repeat, preserve all
// edge IDs in input order even across the sign bit and the zero hash.
fn test_compute_repeated_lines() {
    cad_begin();cg_deadline=m_now()+30000;
    let n=1024;let rows=cg_zero_words(2*n);let i=0;
    while i<1536 {
        let h=(i%16)*16384+i/16;
        if i==21 || i==500 || i==1300 {h=0;}
        if i==2 || i==1535 {h=2147483648;}
        store64(rows+8*i,(h<<32)|(i+1));i=i+1;
    }
    m_assert(cm_repeated_lines(rows,n)==6,"Retain exactly the repeated hashes");
    let a=0;let b=0;i=0;
    while i<6 {
        let v=load64(rows+8*i);let id=v&65535;
        if !(v>>32) {
            m_assert((a==0 && id==1) || (a==1 && id==22) || (a==2 && id==501) || (a==3 && id==1301),"Stable zero-hash edge order");
            a=a+1;
        }else {
            m_assert(v>>32==-2147483648 && ((b==0 && id==3) || (b==1 && id==1536)),"Signed edge hash");
            b=b+1;
        }
        i=i+1;
    }
    m_assert(a==4 && b==2,"All repeated edges");
    i=0;while i<1536 {store64(rows+8*i,i+1);i=i+1;}
    m_assert(cm_repeated_lines(rows,n)==-1 && !cg_error,"Skew falls back to the exact table");
    i=0;while i<1536 {m_assert(load64(rows+i*8)==i+1,"Retry has unmodified input");i=i+1;}
    return 0;
}
fn test_compute_sweep() {
    cad_begin();cg_deadline=m_now()+30000;
    let doc=j_parse("{\"units\":\"mm\",\"nodes\":[{\"id\":\"cube\",\"type\":\"box\",\"size\":[10,10,10]}],\"parts\":[{\"id\":\"block\",\"node\":\"cube\"}]}");
    j_add(doc,"assembly",j_parse("{\"instances\":[{\"id\":\"base\",\"part\":\"block\"},{\"id\":\"moving\",\"part\":\"block\"}],\"mates\":[{\"id\":\"ground\",\"type\":\"fixed\",\"parent\":\"world\",\"child\":\"base\"},{\"id\":\"slide\",\"type\":\"slider\",\"parent\":\"world\",\"child\":\"moving\",\"limits\":[0,20]}]}"));
    let result=cad_assembly_sweep(doc,j_parse("{\"slide\":0}"),j_parse("{\"slide\":20}"),5);
    m_assert(!cg_error && j_integer(result,"interfering_samples")==2,"Two overlaps before contact");
    let row=load64(j_get(result,"frames")+16);let i=0;
    while row {
        m_assert(j_integer(row,"sample")==i && j_integer(row,"narrow_phase_pairs")== (i<2),"Pose order and candidates");
        row=load64(row+24);i=i+1;
    }
    m_assert(i==5,"Every pose checked");return 0;
}
fn test_compute_field() {
    cad_begin();cg_deadline=m_now()+30000;
    let field=cg_field(cg_v(-1000000,-2000000,-3000000),cg_v(1000000,2000000,3000000),3,4,5);
    let z=0;
    while z<=5 {
        let y=0;
        while y<=4 {
            let x=0;
            while x<=3 {
                let v=11;if x==1 && y==2 && z==2 {v= -3;}
                if x==2 && y==2 && z==2 {v=7;}
                cg_field_set(field,x,y,z,v);x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    let shape=cad_isosurface(field,7);
    m_assert(!cg_error && cg_count(shape)==24,"Anisotropic field with an on-level corner");
    cad_begin();cg_work_limit=100;
    m_assert(!cad_gyroid(20,20,650,12) && cg_error,"Batched sampling consumes the build budget");
    return 0;
}
fn test_compute_band_masks() {
    cad_begin();
    let data=m_take(64);let i=0;
    while i<8 {store64(data+i*8,i-4);i=i+1;}
    // Of [-4,...,3], five samples are <1 and four are >-1.
    m_assert(cg_band_masks(data,16,32,1)==(65536|31|(240<<8)),"Separate signed levels");
    m_assert(cg_band_masks(data,16,32,5)==131071,"Full cell lies inside both cuts");
    cad_begin();cg_work_limit=100;
    m_assert(!cad_gyroid_clipped(20,20,650,12) && cg_error,"Charge clipped samples");
    cad_begin();cg_triangle_limit=10;
    m_assert(!cad_gyroid_clipped(20,20,650,8) && cg_error,"Bound clipped triangle emission");
    return 0;
}
fn compute_interval(index,points,i,j) {
    let edge=((i+1)<<20)|(j+1);
    return ct_short_interval(index,load64(points+16),edge,cg_at(points,i),cg_at(points,j));
}
fn test_compute_intervals() {
    cad_begin();
    let pts=cg_array();let i=0;
    while i<4 {
        let t=i*500000000-750000000;
        cg_push(pts,cg_v(t,1000-t,t/2));i=i+1;
    }
    let a=cg_at(pts,0);let b=cg_at(pts,1);let c=cg_at(pts,2);let d=cg_at(pts,3);
    let slots=ct_short_table(16);
    m_assert(compute_interval(slots,pts,0,2),"First diagonal");
    m_assert(compute_interval(slots,pts,3,2),"End contact");
    m_assert(!compute_interval(slots,pts,3,1),"Reversed partial overlap");
    store64(b+8,load64(b+8)+1);
    m_assert(!ct_same_line(a,c,d,b,0),"One nm offset is distinct");
    // Cross-check the short-line hash against the exact lattice test.
    // Alternate axes, ties, reversed directions and one-nanometre offsets.
    // Two slots force probing when the first bucket is already occupied.
    let mark=m_mark();let sample=0;
    while sample<384 {
        let line=cg_reserve(4);let k=0;
        let dx=(sample%7-3)*30000001;let dy=((sample/7)%7-3)*30000001;
        let dz=((sample/49)%7-3)*30000001;
        if !dx && !dy && !dz {dz=1;}
        while k<4 {
            let t= -3;
            if k==1 {t=2;}
            if k==2 {t=5;}
            if k==3 {t=(sample%6)-2;}
            let delta=0;if k>=2 && sample%5==1 {delta=1;}
            cg_push(line,cg_v(-500000000+t*dx,499990000+t*dy+delta,-7+t*dz));
            k=k+1;
        }
        a=cg_at(line,0);b=cg_at(line,1);c=cg_at(line,2);d=cg_at(line,3);
        let full=cg_zero_words(2);let fast=ct_short_table(2);
        m_assert(ct_short_points(line) && ct_add_interval(full,1,a,b),"Lattice interval");
        m_assert(compute_interval(fast,line,0,1),"Short interval");
        let exact=ct_add_interval(full,1,c,d);
        m_assert(!cg_error && compute_interval(fast,line,2,3)==exact,"Interval equivalence");
        m_reset(mark);sample=sample+1;
    }
    m_assert(!cg_error,"All interval comparisons completed");
    return 0;
}
fn test_compute_interval_collisions() {
    cad_begin();
    // Both X-parallel lines hash to the same packed key and first slot.
    // Their interiors coincide in projection but their runs are independent.
    let pts=cg_reserve(12);let i=0;
    while i<6 {
        cg_push(pts,cg_v(i*10,0,0));cg_push(pts,cg_v(i*10,7,-27));i=i+1;
    }
    let index=ct_short_table(2);
    m_assert(compute_interval(index,pts,0,2) && compute_interval(index,pts,1,3),"Separate equal hash keys");
    m_assert(compute_interval(index,pts,8,6) && compute_interval(index,pts,9,7),"Promote each line independently");
    m_assert(!compute_interval(index,pts,2,8),"Touching one run cannot hide overlap with the next");
    m_assert(compute_interval(index,pts,6,2) && compute_interval(index,pts,3,7),"Bridge each gap after rejection");
    m_assert(!compute_interval(index,pts,4,6) && !compute_interval(index,pts,7,3),"Reject contained and reversed duplicate edges");
    m_assert(!compute_interval(index,pts,0,0) && !cg_error,"Reject a zero length edge");
    m_assert(!compute_interval(index,pts,0,3) && cg_error,"A third line cannot overwrite a full table");
    cad_begin();return 0;
}
fn test_compute_interval_budget() {
    cad_begin();let rows=cg_zero_words(2);let i=0;cg_work_limit=1500;
    while i<128 {
        let x=i*4;
        m_assert(ct_add_interval(rows,1,cg_v(x,0,0),cg_v(x+2,0,0)),"Bound work for ordered gaps");
        i=i+1;
    }
    let a=cg_v(510,0,0);let b=cg_v(512,0,0);
    cg_work_limit=cg_work+2;
    m_assert(!ct_add_interval(rows,1,a,b) && cg_error,"Stop inside a run search on budget exhaustion");
    cad_begin();
    m_assert(ct_add_interval(rows,1,b,a) && !ct_add_interval(rows,1,a,b),"Retry safely after an interrupted insert");
    m_assert(!ct_add_interval(rows,1,cg_v(0,0,0),cg_v(1,0,0)) && !cg_error,"Keep earlier runs after rotations");
    return 0;
}
fn test_compute_interval_grid() {
    cad_begin();
    // [0,10] is the first edge. Fill both 64-bit masks out of order,
    // including the sign bits, with just one unit per additional edge.
    let slot=cg_zero_words(1);let i=0;cg_work_limit=128;
    while i<64 {
        let x=(1+(i*29)%64)*10;
        m_assert(ct_join_runs(slot,10,0,x+10,x) && ct_join_runs(slot,0,10,-x,10-x),"Bound work on aligned intervals");
        i=i+1;
    }
    m_assert(!cg_error && cg_work==128,"Charge for both sides of the grid");
    cad_begin();
    m_assert(!ct_join_runs(slot,0,10,10,0) && !ct_join_runs(slot,0,10,-640,-630)
        && !ct_join_runs(slot,0,10,640,650) && !cg_error,"Reject repeated centre and boundary cells");
    // An interrupted conversion must leave the entire grid available for retry.
    cg_work_limit=cg_work+5;
    m_assert(!ct_join_runs(slot,0,10,650,660) && cg_error,"Charge for switching to irregular intervals");
    cad_begin();
    m_assert(!ct_join_runs(slot,10,0,635,645) && !cg_error,"A failed conversion cannot hide overlaps");
    m_assert(ct_join_runs(slot,10,0,660,650) && ct_join_runs(slot,0,10,-655,-640),"Extend past either end");
    m_assert(!ct_join_runs(slot,10,0,-639,-638) && !ct_join_runs(slot,0,10,640,641)
        && !ct_join_runs(slot,0,10,1,2) && !cg_error,"Promotion retains both masks and the first edge");
    return 0;
}
fn test_compute_grid_gaps() {
    cad_begin();
    let slot=cg_zero_words(1);
    m_assert(ct_join_runs(slot,-10,0,20,10) && ct_join_runs(slot,0,-10,-40,-30),"Aligned gaps on both sides");
    m_assert(!ct_join_runs(slot,-10,0,-32,-22) && !cg_error,"Reject an off-grid overlap");
    m_assert(ct_join_runs(slot,0,-10,-27,-17),"An off-grid edge fits in the gap");
    m_assert(ct_join_runs(slot,-10,0,-30,-27) && ct_join_runs(slot,0,-10,0,10),"Fill gaps after promotion");
    m_assert(!ct_join_runs(slot,-10,0,-17,1) && !ct_join_runs(slot,0,-10,15,16)
        && !cg_error,"Check every earlier segment after promotion");
    cad_begin();
    let sparse=cg_zero_words(1);
    m_assert(ct_join_runs(sparse,0,10,640,650) && ct_join_runs(sparse,0,10,-630,-640),"Sparse boundary cells");
    cg_work=255;cg_deadline=m_now()-1;
    m_assert(!ct_join_runs(sparse,0,10,11,12) && cg_error,"Stop conversion at the deadline");
    cad_begin();cg_work_limit=10;
    m_assert(ct_join_runs(sparse,0,10,11,12) && !cg_error,"Rebuild only occupied cells after an interruption");
    cad_begin();
    m_assert(!ct_join_runs(sparse,0,10,649,651) && !ct_join_runs(sparse,0,10,-642,-639)
        && !cg_error,"Both isolated high bits survive conversion");
    return 0;
}
// Exercise the paired-edge validation used by both surface and STL meshes.
// The same fragmented line takes the short and large-coordinate paths.
fn compute_edge_chain(offset) {
    cad_begin();cg_vertex_index(1024);
    let links=ct_links(1024);let i=0;
    while i<256 {
        let x=(i-128)*20000;
        let a=cg_weld(cg_v(x,offset,0));let b=cg_weld(cg_v(x+10000,offset,0));
        ct_link(links,a,b);ct_link(links,b,a);i=i+1;
    }
    let points=cg_mesh_vertices;
    m_assert(!cg_error && cg_count(points)==512,"Build separate paired segments");
    cad_begin();cg_work_limit=4096;
    m_assert(ct_disjoint_edges(links,points,256) && !cg_error,"Check a fragmented line within budget");
    cad_begin();
    let p=cg_at(points,1);let q=cg_at(points,2);
    ct_link(links,q,p);ct_link(links,p,q);
    m_assert(ct_disjoint_edges(links,points,256),"Allow a reversed bridge between two endpoints");
    p=cg_at(points,0);q=cg_at(points,3);
    ct_link(links,p,q);ct_link(links,q,p);
    m_assert(!ct_disjoint_edges(links,points,256) && !cg_error,"Reject a paired edge spanning earlier segments");
    return 0;
}
fn test_compute_edge_chains() {
    compute_edge_chain(0);compute_edge_chain(2000000000);return 0;
}
// Neighbouring perfect squares, table endpoints, and the fallback
// below the first interpolation interval must all round down.
fn test_compute_normal_roots() {
    cad_begin();let table=cp_normal_table();let i=24;
    while i<334 {
        let start=i<<53;let root=cg_sqrt(start);
        let k= -1;
        while k<=1 {
            let square=(root+1)*(root+1)+k;
            m_assert(cp_normal_length(square,table)==cg_sqrt(square),"Exact root at a square");
            m_assert(cp_normal_length(start+k,table)==cg_sqrt(start+k),"Exact root at an interval");
            k=k+1;
        }
        i=i+1;
    }
    m_assert(cp_normal_length(3000000000000000000,table)==1732050807,"Maximum squared normal");
    return 0;
}
fn compute_tetra() {
    return "[[[0,0,0],[1.00,0,0],[0,2,0],[0,0,3.0000000]], [0,2,1, 0,1,3, 1,2,3, 2,0,3]]";
}
fn test_compute_weld() {
    cad_begin();
    let v=m_take(6*24);let refs=m_take(6*8);let i=0;
    while i<6 {
        let x=0;if i>=3 {x=2048;}
        if i%3==0 {x=x-100;}else if i%3==1 {x=x+100;}
        store64(v+i*24,x);store64(v+i*24+8,0);store64(v+i*24+16,0);
        i=i+1;
    }
    let list=ct_weld_batch(v,6,refs);
    m_assert(!cg_error && list && cg_count(cg_mesh_vertices)==4,"Accept points 200 nm apart");
    m_assert(load64(refs+16)==load64(list) && load64(refs+40)==load64(list+16),
        "Use the earliest point when a weld cube matches two vertices, including across a bucket seam");
    cad_begin();
    m_assert(!ct_weld_batch(v,6,0) && cg_error,"A warp must preserve distinct vertices");
    return 0;
}
fn test_compute_field_batch() {
    cad_begin();cg_deadline=m_now()+30000;
    let field=cg_field(cg_v(-7000000,0,0),cg_v(9000000,16000000,16000000),16,16,16);
    let i=0;let data=load64(field+40);
    while i<4913 {store64(data+i*8,137);i=i+1;}
    // Include a crossing exactly on a sample and points on both parities.
    cg_field_set(field,4,5,9,-91);cg_field_set(field,4,5,10,7);
    cg_field_set(field,11,10,6,-23);
    let batch=cad_isosurface(field,7);
    m_assert(cg_count(batch) && !cg_error,"Build a medium grid");
    let fast=j_encode(cad_mesh(batch,"i","Grid","#123456"));
    cad_begin();cg_deadline=m_now()+30000;cg_work_limit=100000;
    // The reduced budget selects the two-slab streaming implementation.
    let stream=cad_isosurface(field,7);
    let reference=j_encode(cad_mesh(stream,"i","Grid","#123456"));
    m_assert(!cg_error && m_eq(fast,reference),"Cell order, welds and face order match the streaming path");
    return 0;
}
fn test_compute_indexed_input() {
    cad_begin();
    let data=cad_read_indexed(compute_tetra());
    m_assert(data && load64(data+8)==4 && load64(data+24)==4 && load64(data+32)==1,"Four points and triangles");
    m_assert(load64(load64(data)+88)==3000000 && load64(load64(data+16)+8)==48,"Nanometres and byte offsets");
    let repaired=cad_repair_indexed(compute_tetra(),0);
    m_assert(!cg_error && cg_count(repaired)==4,"Indexed input still goes through repair");
    let tree=j_parse(compute_tetra());let rows=load64(tree+16);
    let usual=cad_repair(rows,load64(rows+24),0);
    m_assert(m_eq(j_encode(cad_mesh(usual,"a","A","#123456")),j_encode(cad_mesh(repaired,"a","A","#123456"))),"Same mesh as ordinary JSON");
    cad_begin();
    m_assert(!cad_read_indexed("[[[0,0,0],[0,1,0],[1,0,0],[0,0,1]], [0,1,2,0,2,3,0,3,1,1,3,4]]") && cg_error,"Out-of-range index");
    cad_begin();
    m_assert(!cad_read_indexed("[[[0,0,0.0000001]]]") && cg_error,"Reject sub-nm coordinates");
    cad_begin();
    m_assert(!cad_read_indexed(m_cat(compute_tetra(),"x")) && cg_error,"Reject trailing characters");
    cad_begin();cg_vertex_limit=3;
    m_assert(!cad_read_indexed(compute_tetra()) && cg_error,"Check limits before allocating");
    cad_begin();
    let boxes=cad_read_bounds("[ -5000000000, 0,0, 0,0,1, 0,0,0, 5000000000,1,1 ]",2);
    m_assert(cg_count(boxes)==2 && load64(cg_at(boxes,0))== -5000000000,"Preserve signed nm");
    m_assert(!cad_pair_candidate(cad_overlap_batch(boxes,2,1,0),0,0,1) && !cg_error,"Touching bounds");
    cad_begin();m_assert(!cad_read_bounds("[1,2,3,4,5,5000000001]",1) && cg_error,"Bound integer coordinates");
    cad_begin();m_assert(!cad_read_bounds("[1,2,3,4,5,6,]",1) && cg_error,"Reject extra box data");
    cad_begin();m_assert(!cad_read_bounds("[01,2,3,4,5,6]",1) && cg_error,"Reject invalid leading zero");
    return 0;
}
// Alternating vertical and diagonal edges form a ring of eight walls.
// Starting with a diagonal instead must still close at the exact seed.
fn test_compute_wall_turns() {
    cad_begin();
    let v=m_take(16*24);let f=m_take(16*32);let i=0;
    let axes=cg_zero_words(8);
    store64(axes,4);store64(axes+8,10);store64(axes+16,14);
    store64(axes+24,14);store64(axes+32,10);store64(axes+40,4);
    while i<8 {
        let x=load64(axes+8*i);let y=load64(axes+8*((i+6)&7));
        let p=v+i*48;
        store64(p,x*1000000);store64(p+8,y*1000000);store64(p+16,0);
        store64(p+24,x*1000000);store64(p+32,y*1000000);store64(p+40,16000000);i=i+1;
    }
    let planes=cg_zero_words(5);
    store64(planes+8,1000000);store64(planes+16,8000000);
    store64(planes+24,15000000);store64(planes+32,15999999);
    let pass=0;
    while pass<2 {
        i=0;
        while i<8 {
            let a=i*48;let b=((i+1)&7)*48;
            let u=f+i*64+32*pass;let d=f+i*64+32*(1-pass);
            store64(u,a);store64(u+8,b+24);store64(u+16,a+24);store64(u+24,0);
            store64(d,a);store64(d+8,b);store64(d+16,b+24);store64(d+24,0);i=i+1;
        }
        let index=cad_section_index(v,16,f,16);let stack=cad_section_batch(index,planes,5);
        m_assert(stack && cg_count(stack)==5 && !cg_error,"Section the eight walls");
        let p=0;
        while p<5 {
            let layer=cg_at(stack,p);let loop=load64(layer);
            // A diagonal seed one nm below the top truncates to 9999 um.
            // Its 1 um leg is simplified before the closing turn.
            let short=pass && p==4;
            m_assert(cg_count(loop)==8 && load64(layer+8)==328000000-4000*short && load64(layer+16)==1,"Exact wall area");
            i=0;
            while i<8 {
                let point=cg_at(loop,i);let j=i;
                if pass && p {j=(i+1)&7;}
                m_assert(load64(point)==load64(v+j*48)/1000-(short && !i) && load64(point+8)==load64(v+j*48+8)/1000,"Contour order across wall turns");
                i=i+1;
            }
            p=p+1;
        }
        pass=pass+1;
    }
    return 0;
}
fn test_compute_sections() {
    cad_begin();let data=cad_read_indexed(compute_tetra());
    let v=load64(data);let f=load64(data+16);
    let index=cad_section_index(v,4,f,4);
    m_assert(index && !cg_error,"Index a closed tetrahedron");
    let planes=m_take(264*8);let i=0;
    while i<264 {store64(planes+i*8,1500000);i=i+1;}
    store64(planes,-1);store64(planes+8,3000000);store64(planes+16,0);store64(planes+24,1);
    let stack=cad_section_batch(index,planes,264);
    m_assert(stack && cg_count(stack)==264 && !cg_error,"Arbitrary unsorted planes");
    m_assert(!load64(cg_at(stack,0)+16) && !load64(cg_at(stack,1)+16),"Half-open extent");
    m_assert(load64(cg_at(stack,2)+8)==2000000 && load64(cg_at(stack,3)+8)==2000000,"Round toward the lower endpoint");
    i=4;
    while i<264 {
        let layer=cg_at(stack,i);let loop=cg_at(load64(layer+32),0);
        m_assert(cg_count(load64(layer))==3 && load64(layer+8)==500000 && load64(layer+16)==1
            && !load64(layer+24) && loop && !load64(loop) && load64(loop+8)==3 && load64(loop+16)==500000,"Contour counters and visit stamp wrap");
        i=i+1;
    }
    store64(planes,0);
    let second=cad_section_batch(index,planes,1);
    m_assert(load64(cg_at(second,0)+8)==2000000 && load64(cg_at(stack,263)+8)==500000,"Independent result storage");
    store64(f+24,1);m_assert(!cad_section_index(v,4,f,4) && !cg_error,"Keep bodies separate");
    store64(f+24,0);store64(f+32,24);store64(f+40,0);
    m_assert(!cad_section_index(v,4,f,4) && !cg_error,"Inconsistent winding needs the regular cutter");
    cad_begin();cg_work_limit=1;
    m_assert(!cad_section_batch(index,planes,264) && cg_error,"Bound section work");
    return 0;
}

// Two distinct welded vertices can have the same projection on an
// unpaired edge. Match the stable sort of the ordinary spatial tree,
// including across a partial last word of the prefix masks.
fn test_compute_projection_tie() {
    cad_begin();cg_vertex_index(256);
    let links=ct_links(256);let faces=cg_array();let ring=cg_reserve(4);
    let a=cg_weld(cg_v(-1000000,0,0));let b=cg_weld(cg_v(1000000,0,0));
    let c=cg_weld(cg_v(0,2000000,0));
    cg_push(ring,a);cg_push(ring,b);cg_push(ring,c);store64(ring+56,a);
    let edges=cg_v(ct_link(links,a,b),ct_link(links,b,c),ct_link(links,c,a));
    cg_push(faces,cg_v(ring,cg_v(0,0,1000000000),edges));
    ct_link(links,cg_weld(cg_v(0,99,0)),cg_weld(cg_v(0,-99,0)));
    let i=0;
    while i<30 {
        let v=cg_v(3000*i,4000000,2000*i);
        ct_link(links,cg_weld(v),cg_weld(cg_v(3000*i,4001000,2000*i)));
        i=i+1;
    }
    let search=ct_find_splits(links);let index=load64(search+8);let points=load64(search+16);
    m_assert(load64(points)==65 && !cg_error,"Unpaired split candidates");
    let splits=cg_array();let query=m_take(88);
    cg_prepare_edge(query,a,b,splits);
    if native_lowering_active() {
        m_assert(index && load64(index+8)==16,"Two-word prefix mask");
        ct_split_query(index,query);
        m_assert(load64(splits)==2 && ct_sort_splits(load64(splits+16),2),"Ambiguous mask projection");
        store64(splits,0);
    }
    let tree=load64(search);if !tree {tree=cg_kd_build(points,0,64,0);}
    cg_edge_query_prepared(tree,query);
    m_assert(load64(splits)==2 && ct_sort_splits(load64(splits+16),2),"Ambiguous tree projection");
    m_assert(!ct_repair(faces,links) && !cg_error,"Open edges remain open");
    let repaired=load64(cg_at(faces,0));
    m_assert(cg_at(repaired,1)==load64(cg_at(splits,0)+8) && cg_at(repaired,2)==load64(cg_at(splits,1)+8),
        "Preserve the tree tie break in the repaired polygon");
    return 0;
}
fn test_compute_bulk_weld() {
    cad_begin();let shape=cg_array();let i=0;
    while i<64 {
        let ring=cg_array();let x=2048+4096*i;
        // The middle point matches two different buckets on a seam.
        cg_push(ring,cg_v(x-100,0,0));cg_push(ring,cg_v(x+100,0,0));cg_push(ring,cg_v(x,0,0));
        cg_push(ring,cg_v(x,500,0));cg_push(shape,cg_v(ring,0,0));i=i+1;
    }
    let bulk=cm_vertex_set(shape);m_assert(cg_count(bulk)==192 && !cg_error,"Grow past reserved weld capacity");
    cg_vertex_index(128);i=0;
    while i<64 {
        let ring=load64(cg_at(shape,i));let j=0;
        while j<4 {cg_weld(cg_at(ring,j));j=j+1;}
        i=i+1;
    }
    i=0;while i<192 {
        let a=cg_at(bulk,i);let b=cg_at(cg_mesh_vertices,i);
        m_assert(load64(a)==load64(b) && load64(a+8)==load64(b+8) && load64(a+24)==i,"Bulk weld order");
        i=i+1;
    }
    m_assert(!cg_error && cg_count(cg_mesh_vertices)==192,"Bulk weld cardinality");
    cad_begin();cg_vertex_limit=63;
    cm_vertex_set(shape);m_assert(cg_error && cg_count(cg_mesh_vertices)==63,"Retain the vertex budget");
    return 0;
}

fn main() {
    test_compute_wall_turns();test_compute_repeated_extents();
    test_compute_sorted_rows();test_compute_repeated_lines();
    test_compute_projection_tie();test_compute_bulk_weld();
    test_compute_normal_roots();test_compute_indexed_input();test_compute_sections();
    test_compute_weld();test_compute_field_batch();
    test_compute_sqrt();test_compute_pairs();test_compute_box_rows();test_compute_sweep();
    test_compute_field();test_compute_band_masks();test_compute_intervals();test_compute_interval_collisions();
    test_compute_interval_budget();test_compute_interval_grid();test_compute_grid_gaps();
    test_compute_edge_chains();return 0;
}
