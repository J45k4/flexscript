// One fresh process per mode and workload. Nanoseconds span the complete
// CAD operation, including staging, GPU waits, and CPU topology checks.
// Result fingerprints, scratch recycling and printing are outside the clock.
import "cad";
import "cad/hybrid.flex";

fn hb_time(clock) {
    syscall(228,1,clock,0,0,0,0);
    return load64(clock)*1000000000+load64(clock+8);
}
fn hb_error(reason) {
    m_print(2,reason);m_print(2,"\n");cad_compute_close();return 1;
}
fn hb_boxes(n) {
    let boxes=cg_reserve(n*17);let i=0;
    while i<n*17 {
        let p=m_take(48);let x=((i+n)*(i+82)%1001)*50000;let y=i*35000;let z=(i%7)*150000;
        store64(p,x);store64(p+8,y);store64(p+16,z);
        store64(p+24,x+4500000);store64(p+32,y+5000000);store64(p+40,z+4100000);
        cg_push(boxes,p);i=i+1;
    }
    return boxes;
}
fn hb_run(op,n,boxes) {
    if boxes {return cad_overlap_batch(boxes,n,17,100000);}
    if m_eq(op,"gyroid") && n>=4 && n<=32 {return cad_gyroid(20,20,650,n);}
    if m_eq(op,"twist") {return cad_twist(cad_box(12,6,24),135,n);}
    if m_eq(op,"bend") {return cad_bend(cad_box(30,8,4),-132,n);}
    return cg_fail("Invalid operation or size");
}
fn hb_mix(hash,ptr,count) {
    let end=ptr+count*8;
    while ptr<end {hash=(hash^load64(ptr))*1099511628211;ptr=ptr+8;}
    return hash;
}
fn hb_digest(result,boxes) {
    let hash=1469598103934665603;
    if boxes {
        let n=load64(result+8);
        return hb_mix(hash,load64(result),((n+31)>>5)*n*17)&9223372036854775807;
    }
    let i=0;
    while i<cg_count(result) {
        let face=cg_at(result,i);let j=0;
        hash=hb_mix(hash,load64(face+8),3);
        while j<3 {hash=hb_mix(hash,cg_at(load64(face),j),4);j=j+1;}
        i=i+1;
    }
    return hb_mix(hash,load64(load64(result+24)+16)+40,1)&9223372036854775807;
}
fn main(argc,argv) {
    if argc!=7 {return hb_error("Usage: bench-cad-hybrid KERNEL_DIR MODE OP SIZE WARMUPS REPEATS");}
    let op=load64(argv+24);let n=m_number(load64(argv+32));
    let warmup=m_number(load64(argv+40));let repeats=m_number(load64(argv+48));
    if n<1 || n>10000 || warmup<0 || warmup>1000 || repeats<1 || repeats>1000 {return hb_error("Invalid run size");}
    cad_begin();let boxes=0;
    if m_eq(op,"pairs") {
        if n<2 || n>512 {return hb_error("Use 2 to 512 boxes per frame");}
        boxes=hb_boxes(n);
    }
    let clock=m_take(16);let times=m_take((warmup+repeats)*8);let mark=m_mark();
    if !cad_compute_open(load64(argv+16),load64(argv+8)) {return hb_error("Unable to configure compute");}
    let first=0;let first_gpu=0;let signature=0;let i=0;let count=0;let transition=0;
    while i<=warmup+repeats {
        if i==warmup+1 {cad_compute_reset_stats();}
        cad_begin();cg_work_limit=40000000;cg_triangle_limit=100000;
        cg_vertex_limit=65536;cg_deadline=m_now()+30000;
        let start=hb_time(clock);let result=hb_run(op,n,boxes);let elapsed=hb_time(clock)-start;
        if cg_error {return hb_error(cg_error);}
        if !result || cg_compute_fallbacks {return hb_error("Missing result or unexpected device fallback");}
        if cg_compute_gpu && !transition {transition=i+1;}
        let hash=hb_digest(result,boxes);
        if !i {
            first=elapsed;first_gpu=cg_compute_gpu;signature=hash;
            if boxes {count=n*(n-1)/2*17;}else {count=cg_count(result);}
        }else if hash!=signature {return hb_error("Geometry changed between rebuilds");}
        if i {store64(times+(i-1)*8,elapsed);}
        m_reset(mark);i=i+1;
    }
    let stats=cad_compute_stats();let report=j_object();let samples=j_array();let ramp=j_array();
    cg_j_text(report,"operation",op);cg_j_int(report,"size",n);cg_j_int(report,"count",count);
    cg_j_text(report,"fingerprint",m_int(signature));
    cg_j_int(report,"cold_ns",first);cg_j_int(report,"cold_gpu_jobs",first_gpu);
    cg_j_int(report,"first_gpu_iteration",transition);cg_j_int(report,"warmups",warmup);
    i=0;while i<warmup {j_add(ramp,0,j_number(load64(times+i*8)));i=i+1;}
    j_add(report,"warmup_ns",ramp);
    while i<warmup+repeats {j_add(samples,0,j_number(load64(times+i*8)));i=i+1;}
    j_add(report,"warm_ns",samples);j_add(report,"warm_stats",stats);
    m_print(1,j_encode(report));m_print(1,"\n");cad_compute_close();return 0;
}
