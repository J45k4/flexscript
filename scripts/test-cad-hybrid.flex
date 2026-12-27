// Run with a directory of native gfx1201 kernels. A CPU fallback in a
// device test is a failure, even when the resulting solid is identical.
import "cad";
import "cad/hybrid.flex";
global hc_seed=11223344;

fn hc_require(ok,why) {
    if !ok {
        m_print(2,j_encode(cad_compute_stats()));m_print(2,"\n");
        if cg_error {m_print(2,cg_error);m_print(2,"\n");}
        cad_compute_close();m_assert(0,why);
    }
    return 1;
}
fn hc_begin() {
    cad_begin();cg_work_limit=40000000;cg_triangle_limit=100000;
    cg_vertex_limit=65536;cg_deadline=m_now()+30000;return 0;
}
fn hc_same_words(a,b,bytes) {
    let i=0;
    while i+8<=bytes {if load64(a+i)!=load64(b+i) {return 0;}i=i+8;}
    while i<bytes {if load8(a+i)!=load8(b+i) {return 0;}i=i+1;}
    return 1;
}
fn hc_stl(shape,triangles) {
    hc_begin();
    let mesh=cad_mesh(shape,"sheet","Sheet","#004488");
    hc_require(mesh && !cg_error && j_value(j_get(mesh,"closed")),"Closed gyroid mesh");
    let file=cg_stl(mesh);
    hc_require(file && !cg_error && load64(file+8)==84+triangles*50,"Binary gyroid STL");
    return file;
}
fn hc_surface(a,b) {
    hc_require(!cg_error && cg_count(a)>0 && cg_count(a)==cg_count(b),"Surface size");
    let i=0;
    while i<cg_count(a) {
        let f=cg_at(a,i);let g=cg_at(b,i);let j=0;
        hc_require(hc_same_words(load64(f+8),load64(g+8),24) && load64(f+16)==load64(g+16),"Face plane");
        while j<3 {
            let v=cg_at(load64(f),j);let w=cg_at(load64(g),j);
            hc_require(hc_same_words(v,w,32),"Indexed triangle coordinates or order");j=j+1;
        }
        i=i+1;
    }
    let one=load64(a+24);let two=load64(b+24);
    hc_require(load64(one+8)==load64(two+8),"Vertex count");
    hc_require(load64(load64(one+16)+40)==load64(load64(two+16)+40),"Volume");
    return 0;
}
// Allow packing the warp input but fail the submission. This is later
// than a missing code object, when the CPU still needs fresh target slots.
fn hc_refuse_warp(task,items,bytes,out_bytes,z,args) {
    if task==cg_task_warp {return cg_v(m_take(bytes),0,task);}
    if !task {cg_compute_reason="Rejected staged warp";}
    return 0;
}
fn test_compute_warp_fallback(dir) {
    hc_begin();
    let ref=cad_twist(cad_box(12,6,24),-135,25);let work=cg_work;
    hc_require(!cg_error && cg_count(ref)>12,"CPU subdivision reference");
    hc_require(cad_compute_open("gpu",dir),"Open for staged failure");
    cg_compute_hook=native_callback(hc_refuse_warp);
    hc_begin();
    let actual=cad_twist(cad_box(12,6,24),-135,25);
    hc_require(cg_compute_reason && m_eq(cg_compute_reason,"Rejected staged warp") && cg_compute_fallbacks>1
        && !cg_compute_gpu && cg_work==work,"Retry staged warp on CPU within the same budget");
    hc_surface(ref,actual);
    cad_compute_close();return 0;
}
fn test_compute_policy(dir) {
    hc_begin();
    hc_require(!cad_compute_open("bogus",dir),"Unknown mode");
    hc_require(cad_compute_open("gpu","/dev/null"),"Missing kernel path");
    let part=cad_gyroid(20,20,650,12);
    hc_require(!cg_error && cg_count(part)==7440 && cg_compute_fallbacks==3 && !hsa_is_open,"CPU fallback without loading ROCr");
    cad_compute_close();cad_compute_close();
    hc_require(cad_compute_open("auto",dir),"Open auto");
    hc_begin();part=cad_gyroid(20,20,650,12);
    hc_require(!cg_error && cg_count(part)==7440 && !hsa_is_open && !cg_compute_gpu,"Cold small edit stays on CPU");
    hc_require(!cg_compute_prepare(cg_task_gyroid,10,8,8),"Small batch");
    if cp_width>=6 {
        // Even when earlier jobs would pay for device startup, keep
        // all three host passes together for a medium-sized grid.
        cad_compute_reset_stats();cg_compute_demand_ns=40000000;
        hc_begin();part=cad_gyroid(20,20,650,32);
        hc_require(!cg_error && cg_count(part)==62688 && cg_compute_cpu==3,"Medium field on a wide host");
        hc_require(!cg_compute_gpu && !cg_compute_fallbacks && !hsa_is_open,"No automatic device startup");
    }
    cad_compute_close();
    return 0;
}
// The first pose is ordered on Y. Later poses deliberately scramble
// that order. The policy may choose the sweep for the whole batch,
// but the per-frame interval proofs must be independent.
fn test_compute_pair_grid(dir) {
    hc_begin();
    let n=513;let frames=4;let boxes=cg_reserve(n*frames);let i=0;
    while i<n*frames {
        let v=m_take(48);let x=((i*43+i/n*37)%384)-192;
        let y=i;if i>=n {y=(i*173)%n;}
        store64(v,x);store64(v+8,y);store64(v+16,i%7);
        store64(v+24,x+79);store64(v+32,y+13);store64(v+40,i%7+3);
        cg_push(boxes,v);i=i+1;
    }
    let bytes=n*((n+31)>>5)*frames*8;
    hc_require(cad_compute_open("cpu",dir),"Open for ordered poses");
    let cpu=cad_overlap_batch(boxes,n,frames,1);
    hc_require(cpu && cg_compute_cpu==1,"Host sweep on mixed poses");
    cad_compute_close();
    hc_require(cad_compute_open("auto",dir),"Ordered automatic mode");
    cg_compute_demand_ns=40000000;
    let batch=cad_overlap_batch(boxes,n,frames,1);
    hc_require(batch && hc_same_words(load64(cpu),load64(batch),bytes),"Ordered automatic masks");
    hc_require(cg_compute_cpu==1 && !cg_compute_gpu && !cg_compute_fallbacks && !hsa_is_open,"Avoid unnecessary device startup");
    cad_compute_close();
    hc_require(cad_compute_open("gpu","/dev/null"),"Missing pair kernel");
    batch=cad_overlap_batch(boxes,n,frames,1);
    hc_require(batch && hc_same_words(load64(cpu),load64(batch),bytes) && cg_compute_fallbacks==1,"Exact fallback masks");
    cad_compute_close();
    hc_require(cad_compute_open("gpu",dir),"Open for compact pair grid");
    i=0;
    while i<2 {
        batch=cad_overlap_batch(boxes,n,frames,1);
        hc_require(batch && hc_same_words(load64(cpu),load64(batch),bytes),"Every pair word and padding bit");
        hc_require(ch_pair_grid==1 && !cg_compute_fallbacks && cg_compute_gpu==i+1,"Negotiate the wave grid once");
        i=i+1;
    }
    cad_compute_close();
    hc_require(!ch_pair_grid,"Forget the old module's pair layout");
    return 0;
}

fn test_compute_queue(dir) {
    hc_begin();
    let boxes=cg_array();
    cg_push(boxes,cg_shape_bounds(cad_box(2,2,2)));
    cg_push(boxes,cg_shape_bounds(cad_box(1,1,1)));
    let mesh=ct_mesh(1,0);let a=cg_v(0,0,0);let b=cg_v(20,0,0);let c=cg_v(0,30,0);
    ct_triangle(mesh,a,b,c);
    hc_require(cad_compute_open("gpu",dir),"Open for queue checks");
    let job=cm_queue_normals(mesh);
    hc_require(job && hsa_pending_sync,"Start an asynchronous batch");
    let batch=cad_overlap_batch(boxes,2,1,0);
    hc_require(batch && cad_pair_candidate(batch,0,0,1),"Busy queue uses CPU");
    hc_require(cg_compute_fallbacks==1 && cg_compute_cpu==1 && hsa_pending_sync,"No overwrite of pending data");
    let normals=cm_collect_normals(job,mesh,mesh);
    hc_require(normals && hc_same_words(normals,cm_normal(a,b,c),24),"Pending result survives fallback");
    cad_compute_reset_stats();
    hc_require(!cg_compute_fallbacks && !cg_compute_cpu && !cg_compute_gpu && !cg_compute_reason,"Reset statistics");
    // Alternate contents through the entire packet queue and kernarg ring.
    let ranges=m_take(16);store64(ranges,0);store64(ranges+8,1);
    let plane=m_take(8);let i=0;
    while i<hsa_queue_size+3 {
        store64(plane,i&1);
        let bits=cg_slice_masks(ranges,1,plane,1,0);
        // At the lower boundary only the contour bit is set. At the
        // upper boundary the inclusive skin test sets the high bit.
        let expected=1;if i&1 {expected=1<<32;}
        hc_require(bits && load64(bits)==expected,"Fresh masks after queue wrap");i=i+1;
    }
    hc_require(cg_compute_gpu==i && !cg_compute_fallbacks,"No lost batches");
    hc_require(cm_queue_normals(mesh),"Leave a job in flight");
    cad_compute_close();
    hc_require(!hsa_is_open && !hsa_pending_sync && !ch_pending,"Close waits before releasing buffers");
    return 0;
}
fn test_compute_solids(dir) {
    // Capture CPU reference solids before creating a device. Each result
    // must keep its own vertices and normals after other jobs reuse buffers.
    hc_begin();let gyroid=cad_gyroid(20,20,650,32);
    hc_require(!cg_error && cg_count(gyroid)==62688,"32-cell winding regression");
    let reference=hc_stl(gyroid,62688);
    hc_begin();let twist=cad_twist(cad_box(12,6,24),135,10);
    hc_begin();let bend=cad_bend(cad_box(30,8,4),-132,10);
    hc_begin();let sphere=cad_implicit_sphere(17,19);
    let mark=m_mark();
    hc_require(cad_compute_open("gpu",m_cat(dir,"/")),"Open GPU");
    m_reset(mark);
    let availability=j_get(cad_compute_probe(),"available");let i=1;
    while i<=cg_task_count {
        hc_require(j_value(j_get(availability,cg_task_name(i))),"Required kernel missing");i=i+1;
    }
    hc_begin();let g=cad_gyroid(20,20,650,32);
    hc_begin();let t=cad_twist(cad_box(12,6,24),135,10);
    hc_begin();let b=cad_bend(cad_box(30,8,4),-132,10);
    hc_begin();let s=cad_implicit_sphere(17,19);
    hc_surface(gyroid,g);hc_surface(twist,t);hc_surface(bend,b);hc_surface(sphere,s);
    let file=hc_stl(g,62688);
    hc_require(hc_same_words(load64(reference),load64(file),load64(file+8)),"Byte-identical binary STL");
    return 0;
}
// Grids with different X/Y/Z angular steps, two crossings on the same
// edge, a partial hardware row and a dense reference sheet.
fn hc_clipped(i) {
    if !i {return cad_gyroid_clipped(20,20,650,31);}
    if i==1 {return cad_gyroid_clipped(20,20,150,31);}
    return cg_gyroid_clipped(cg_v(14000000,20000000,11000000),20000000,650000,18);
}
fn test_compute_clipped(dir) {
    let i=0;let mark=m_mark();
    while i<3 {
        hc_begin();let expected=hc_clipped(i);
        let triangles=54840;if i==1 {triangles=55776;}else if i==2 {triangles=15352;}
        hc_require(!cg_error && cg_count(expected)==triangles,"Clipped grid size");
        let reference=hc_stl(expected,triangles);
        hc_require(cad_compute_open("gpu",dir),"Open for clipped grid");
        hc_begin();let got=hc_clipped(i);
        hc_require(!cg_compute_fallbacks && !cg_compute_cpu && cg_compute_gpu==3,"Clipped field, masks and normals on device");
        hc_surface(expected,got);let file=hc_stl(got,triangles);
        hc_require(hc_same_words(load64(reference),load64(file),load64(file+8)),"Clipped STL matches host");
        cad_compute_close();m_reset(mark);i=i+1;
    }
    return 0;
}
fn test_compute_samples() {
    // The logical X dimension of 65 pads to 128 threads. A flat count of
    // 65^3 instead of the full launch would leave almost half the rows stale.
    hc_begin();let n=65;
    let field=cg_field(cg_v(0,0,0),cg_v(20000000,20000000,20000000),64,64,64);
    let trig=m_take(n*48);let i=0;
    while i<n*6 {store64(trig+i*8,cg_sin(i*27119));i=i+1;}
    hc_require(im_gyroid_samples(field,trig,371239),"Compute field");
    let samples=load64(field+40);i=0;
    while i<n*n*n {
        let x=i%n;let y=(i/n)%n;let z=i/(n*n);let value=371239;
        if x && y && z && x<64 && y<64 && z<64 {
            value=cg_gyroid_value(trig+x*48,trig+y*48,trig+z*48,371239);
        }
        hc_require(load64(samples+i*8)==value,"Exact signed scalar sample");i=i+1;
    }
    let cells=im_masks(field,-1);hc_require(cells,"Cell classification");i=0;
    while i<64*64*64 {
        let p=samples+((i%64)+((i/64)%64)*n+(i/4096)*n*n)*8;
        hc_require(load64(cells+i*8)==cg_cell_mask(p,n*8,n*n*8,-1),"Cell corner ordering");i=i+1;
    }
    let other=cg_field(cg_v(0,0,0),cg_v(350000,710000,430000),7,3,5);
    samples=load64(other+40);i=0;
    while i<8*4*6 {store64(samples+i*8,((i*37)%11)-5);i=i+1;}
    cells=im_masks(other,1);hc_require(cells,"Non-cubic classification");i=0;
    while i<7*3*5 {
        let p=samples+((i%7)+((i/7)%3)*8+(i/21)*32)*8;
        hc_require(load64(cells+i*8)==cg_cell_mask(p,64,256,1),"Non-cubic cell or on-level sample");i=i+1;
    }
    return 0;
}
fn hc_coordinate(limit) {
    hc_seed=hc_seed*6364136223846793005+1442695040888963407;
    return (hc_seed>>2)%limit;
}
fn hc_point(limit) {return cg_v(hc_coordinate(limit),hc_coordinate(limit),hc_coordinate(limit));}
fn test_compute_normals() {
    hc_begin();let n=65537;let mesh=ct_mesh(n,0);let i=0;
    while i<n {
        let limit=5000000000;
        if i%4==0 {limit=20000000;}else if i%4==1 {limit=2000;}else if i%4==2 {limit=7;}
        let a=hc_point(limit);let b=hc_point(limit);let c=hc_point(limit);
        if i%13==0 {store64(b+8,load64(a+8));store64(c+8,load64(a+8));}
        if i%29==0 {c=a;}
        ct_triangle(mesh,a,b,c);i=i+1;
    }
    let job=cm_queue_normals(mesh);
    hc_require(job && hsa_pending_sync,"Host can work while normals are in flight");
    let out=cm_collect_normals(job,mesh,mesh);
    hc_require(out && !hsa_pending_sync,"Fence before consuming mapped normals");
    i=0;let zero=cg_v(0,0,0);
    while i<n {
        let row=load64(mesh+16)+i*24;
        let normal=cm_normal(load64(row),load64(row+8),load64(row+16));
        if !normal {normal=zero;}
        hc_require(hc_same_words(normal,out+i*24,24),"Scaled, degenerate or axial triangle normal");i=i+1;
    }
    return 0;
}
fn test_compute_spatial() {
    hc_begin();let n=97;let frames=33;let boxes=cg_array();let i=0;
    while i<n*frames {
        let b=m_take(48);let x=((i*43+i/n*37)%384)-192;
        store64(b,x);store64(b+8,i%3);store64(b+16,i%7);
        store64(b+24,x+79);store64(b+32,i%3+4);store64(b+40,i%7+3);
        cg_push(boxes,b);i=i+1;
    }
    let batch=cad_overlap_batch(boxes,n,frames,1);
    let ranges=m_take(n*16);let planes=m_take(frames*8);
    i=0;while i<n {store64(ranges+i*16,i%23);store64(ranges+i*16+8,i%23+i%9);i=i+1;}
    i=0;while i<frames {store64(planes+i*8,i);i=i+1;}
    let masks=cg_slice_masks(ranges,n,planes,frames,5);
    hc_require(batch && masks,"Device batches");
    let f=0;let stride=(n+31)>>5;
    while f<frames {
        i=0;
        while i<n {
            let lo=i%23;let hi=lo+i%9;let m=load64(masks+(f*stride+(i>>5))*8);
            hc_require(((m>>(i&31))&1)==(lo<=f && hi>f),"Half-open contour cut");
            hc_require(((m>>(32+(i&31)))&1)==(lo<f+5 && hi>=f-5),"Skin slab");
            let j=0;
            while j<n {
                let a=cg_at(boxes,i+f*n);let b=cg_at(boxes,j+f*n);
                hc_require(cad_pair_candidate(batch,f,i,j)==(i!=j && cg_box_near(a,b,1)),"Pose candidate");
                j=j+1;
            }
            i=i+1;
        }
        f=f+1;
    }
    return 0;
}
// Exercise the same recipes across dispatch thresholds and under mixed
// CPU/GPU scheduling. Reuse an already open caller-owned HSA session.
fn hc_variant(i) {
    if i<32 {return cad_gyroid(20,20,650,4+i);}
    if i<56 {return cad_gyroid(12+i%7,13+i%8,450+(i*47)%460,7+i%15);}
    if i<76 {return cad_implicit_sphere(4+i%17,7+i%20);}
    if i<108 {return cad_bend(cad_box(30,8,4),(i-92)*10,6+(i%7)*7);}
    return cad_twist(cad_box(12,6,24),(i-128)*18,9+(i%8)*5);
}
fn test_compute_variants(dir,stats) {
    let mark=m_mark();let i=0;let rejected=0;
    while i<149 {
        hc_begin();let reference=hc_variant(i);let error=cg_error;let work=cg_work;
        if i>=29 && i<=31 {
            hc_require(error && m_eq(error,"Geometry polygon/vertex limit exceeded"),"Dense grid budget");
            rejected=rejected+1;
        }else {hc_require(!error && cg_count(reference),"CPU variant");}
        let pass=0;
        while pass<2 {
            let mode="gpu";if pass {mode="auto";}
            hc_require(cad_compute_open(mode,dir),"Open for variant");
            hc_begin();let shape=hc_variant(i);
            hc_require(!cg_compute_fallbacks && (pass || !cg_compute_cpu),"Unexpected variant fallback");
            if i>=76 {hc_require(cg_work==work,"Bend and twist work budgets agree across compute modes");}
            if error {
                hc_require(cg_error && m_eq(error,cg_error),"Geometry budgets agree");
            }else if i==92 || i==128 {
                // Zero-angle maps preserve the original box and its six quads.
                hc_require(!cg_error && cg_count(shape)==6 && hc_same_words(cg_shape_bounds(shape),cg_shape_bounds(reference),48),"Identity map");
            }else {hc_surface(reference,shape);}
            cad_compute_close();pass=pass+1;
        }
        m_reset(mark);i=i+1;
    }
    cg_j_int(stats,"variant_cases",i);cg_j_int(stats,"expected_rejections",rejected);
    return 0;
}
// Sweep one complete turn across zero and both signs. The table path
// and the scalar series must agree even at quadrant endpoints.
fn test_compute_sine_table() {
    hc_begin();
    let n=360001;let job=cg_compute_prepare(cg_task_warp,n,n*24,n*24);
    hc_require(job,"Prepare full-turn warp");
    let at=load64(job);let i=0;
    while i<n {
        store64(at,31234567);store64(at+8,-7654321);store64(at+16,i-180000);
        at=at+24;i=i+1;
    }
    let args=cg_zero_words(8);store64(args,n);store64(args+32,360000);store64(args+40,360000);
    let dst=cg_compute_run(job,n,1,1,args);
    hc_require(dst && ch_sines,"Full-turn sine table");
    at=load64(job);let tmp=m_take(24);i=0;
    while i<n {
        let a=i-180000;
        rm_rotate_to(tmp,at,0,0,0,0,cg_sin(a),cg_cos(a));
        hc_require(hc_same_words(tmp,dst,24),"One-millidegree rotation mismatch");
        i=i+1;at=at+24;dst=dst+24;
    }
    return 0;
}
// The CPU can bound the chord error on a paired mesh. The device
// instead checks every directed midpoint. Exercise both the unchanged
// topology and the first split, then repeat against the same source.
fn test_compute_reused_input(dir) {
    hc_begin();
    let shape=cad_refine(cad_box(32,32,32),3);
    let mesh=cad_mesh(shape,"a","A","#123456");let part=load64(j_get(mesh,"parts")+16);
    let rows=j_get(mesh,"vertices");let faces=j_get(part,"triangles");
    let source=cad_repair(rows,faces,0);let tag=load64(source+24);
    hc_require(!cg_error && cg_count(source)==3072 && load64(load64(tag+16)+72),"Prepared dense mesh");
    let saved=j_encode(cad_mesh(source,"a","A","#123456"));
    let mark=m_mark();let i=0;
    while i<10 {
        let tolerance=100000+i*8211;if i%2 {tolerance=900000;}
        let angle=(i-5)*15931+117;
        hc_require(cad_compute_open("cpu",dir),"Host workers");
        hc_begin();let ref=rm_deform(source,angle,i%3==0,tolerance);
        let work=cg_work;
        hc_require(!cg_error && cg_count(ref)>=3072,"Host deformation");
        cad_compute_close();
        hc_require(cad_compute_open("gpu",dir),"Device midpoints");
        hc_begin();let actual=rm_deform(source,angle,i%3==0,tolerance);
        hc_require(!cg_compute_fallbacks && cg_compute_gpu>=2 && work==cg_work,"Same directed-edge work");
        hc_surface(ref,actual);
        hc_require(m_eq(saved,j_encode(cad_mesh(source,"a","A","#123456"))),"Source immutable across session changes");
        cad_compute_close();m_reset(mark);i=i+1;
    }
    return 0;
}

// A paired deformation accounts for normals once. Check both sides
// of the cold-device threshold using the same read-only input.
fn test_compute_paired_policy(dir) {
    hc_begin();
    let mesh=cad_mesh(cad_refine(cad_box(32,32,32),2),"a","A","#123456");
    let part=load64(j_get(mesh,"parts")+16);
    let source=cad_repair(j_get(mesh,"vertices"),j_get(part,"triangles"),0);
    hc_require(!cg_error && cg_count(source)>=4096,"Dense policy input");
    hc_begin();let ref=rm_deform(source,15000,0,1000000);
    hc_require(!cg_error && cg_count(ref)==cg_count(source),"No added subdivisions");
    hc_require(cad_compute_open("auto",dir),"Paired automatic mode");
    let saving=cg_count(ref)*(50/cp_width);let mark=m_mark();let pass=0;
    while pass<3 {
        cad_compute_reset_stats();hc_begin();
        let before=40000000-saving-1+pass;cg_compute_demand_ns=before;
        let actual=rm_deform(source,15000,0,1000000);
        let device=cp_width<6 && pass>0;
        hc_require(!cg_compute_fallbacks && cg_compute_gpu==device && cg_compute_cpu==2-device,
            "Automatic mapping stays on the host");
        hc_require(load64(cg_compute_counts+(cg_task_normals-1)*8)==device,"Only normals on the device");
        if pass<2 {
            hc_require(cg_compute_demand_ns==before+(cp_width<6)*saving,"Single startup estimate");
        }
        hc_surface(ref,actual);m_reset(mark);pass=pass+1;
    }
    cad_compute_close();return 0;
}

// Put touching segments in different worker ranges. A third, offset
// segment has the same intercept hash. Only a genuine interior overlap
// should fail, even if the partitioned check has to retry serially.
fn test_compute_partitioned_edges(dir) {
    hc_begin();hc_require(cad_compute_open("cpu",dir),"Host line checks");
    let mark=m_mark();let overlap=0;
    while overlap<2 {
        let n=8192;let rows=cg_zero_words(2*n);let i=0;
        cg_vertex_index(32768);
        while i<12288 {
            let x=0;let y=i*8048;let z=0;
            if i==6144 {x=5000-overlap*1000;y=0;}
            if i==12287 {y=12345;z= -12345;}
            let a=cg_weld(cg_v(x,y,z));let b=cg_weld(cg_v(x+5000,y,z));
            store64(rows+8*(i+i/3),cp_edge(a,b));i=i+1;
        }
        let vertices=load64(cg_mesh_vertices+16);
        let copy=m_take(16*n);cg_compute_copy(copy,rows,16*n);
        let hits=cm_repeated_lines(copy,n);
        if cp_width==1 || ch_team>0 {
            hc_require(hits>=3 && hits<n/2,"Retain collinear segments and hash collisions");
        }
        hc_require(cm_dense_intervals(rows,n,vertices)==!overlap && !cg_error,"Exact dense overlap test");
        m_reset(mark);overlap=overlap+1;
    }
    cad_compute_close();
    return 0;
}

// A fresh CPU session may have one lane (taskset), several workers,
// or a serial fallback. No worker may use a recycled arena after return.
fn test_compute_host_lifecycle(dir) {
    let round=0;
    while round<3 {
        hc_require(cad_compute_open("cpu",dir),"Host session");
        let mark=m_mark();let i=0;
        while i<16 {
            let n=2049+i;let buf=m_take(n*8);
            cp_run(cp_sine_job,buf,n,2048);
            let j=0;
            while j<n {
                hc_require(load64(buf+j*8)==cg_sin(j),"Host worker range");
                store64(buf+j*8,-1);j=j+1;
            }
            m_reset(mark);i=i+1;
        }
        cad_compute_close();
        hc_require(!ch_team && !cp_hook && cp_width==1,"Host workers released");
        round=round+1;
    }
    return 0;
}
fn hc_test_clock(id,p,c,d,e,f) {
    if id!=1 || !p {return -1;}
    store64(p,123);store64(p+8,456789012);return 0;
}
fn hc_failed_clock(id,p,c,d,e,f) {return 4294967295;}
fn test_compute_clock() {
    hc_require(cad_clock_open() && cg_timespec,"Resolve the monotonic clock");
    let mark=m_mark();let at=m_now();let actual=cg_now();
    hc_require(actual>=at && actual<=m_now(),"Use the same clock as the portable time budget");
    m_reset(mark);cg_clock=native_callback(hc_test_clock);
    hc_require(cg_now()==123456,"Nanoseconds truncate to milliseconds across arena resets");
    cg_clock=native_callback(hc_failed_clock);
    at=m_now();actual=cg_now();hc_require(actual>=at && actual<=m_now(),"Fall back on a clock error");
    cad_compute_close();hc_require(!cg_clock,"Release the clock hook");
    return 0;
}
fn main(argc,argv) {
    if argc!=2 {m_print(2,"Usage: test-cad-hybrid KERNEL_DIRECTORY\n");return 2;}
    let dir=load64(argv+8);let mark=m_mark();
    test_compute_clock();m_reset(mark);
    test_compute_host_lifecycle(dir);m_reset(mark);
    test_compute_partitioned_edges(dir);m_reset(mark);
    test_compute_policy(dir);m_reset(mark);
    test_compute_warp_fallback(dir);m_reset(mark);
    test_compute_pair_grid(dir);m_reset(mark);
    test_compute_queue(dir);m_reset(mark);
    test_compute_reused_input(dir);m_reset(mark);
    test_compute_paired_policy(dir);m_reset(mark);
    test_compute_clipped(dir);m_reset(mark);
    test_compute_solids(dir);m_reset(mark);
    test_compute_samples();m_reset(mark);
    test_compute_normals();m_reset(mark);
    test_compute_spatial();m_reset(mark);
    test_compute_sine_table();m_reset(mark);
    let stats=cad_compute_stats();let i=1;
    while i<=cg_task_count {
        hc_require(j_integer(j_get(stats,"gpu_kernels"),cg_task_name(i))>0,"A kernel did not execute");i=i+1;
    }
    hc_require(!cg_compute_fallbacks && !cg_compute_cpu,"No silent fallback");
    hc_require(!hsa_stage_buf,"Mapped CAD buffers need no transfer staging");
    cad_compute_close();
    hc_require(!hsa_is_open && hsa_open(),"Reopen the runtime");
    hc_require(cad_compute_open("auto",dir),"Share HSA");
    cad_compute_probe();hc_begin();
    hc_require(cg_count(cad_gyroid(20,20,650,12))==7440 && cg_compute_gpu>0 && cg_compute_cpu>0,"Warm hybrid policy");
    cad_compute_close();hc_require(hsa_is_open,"Leave caller-owned HSA open");
    test_compute_variants(dir,stats);
    hc_require(hsa_is_open,"Variant sessions preserve caller ownership");hsa_close();
    m_print(1,j_encode(stats));m_print(1,"\n");return 0;
}
