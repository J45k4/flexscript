// Native x86-64 Linux host for Flexscript rdna-gfx1201 code objects. The
// runtime, modules, and mapped staging buffers are lazy and survive m_reset.
import "compute.flex";
import "parallel-native.flex";
import "../../lib/hsa.flex";

global ch_directory=0;
global ch_modules=0;
global ch_job=0; // input, output, task, input capacity, output capacity
global ch_owns_runtime=0;
global ch_disabled=0;
global ch_pending=0;
global ch_sines=0;
// Only the first launch negotiates the compact pair grid. A legacy v1
// object ignores the request and needs one Y group for every row.
global ch_pair_grid=0;

fn ch_unavailable(why) {cg_compute_reason=why;return 0;}
fn ch_disable(why) {ch_disabled=why;return ch_unavailable(why);}
fn ch_start() {
    if ch_disabled {return ch_unavailable(ch_disabled);}
    if !hsa_is_open {
        if !hsa_open() {return ch_disable("HSA runtime or device unavailable");}
        ch_owns_runtime=1;
    }
    if !m_eq(hsa_device_name(),"gfx1201") {return ch_disable("GPU requires gfx1201");}
    cg_compute_device="gfx1201";return 1;
}
fn ch_load(task) {
    if ch_disabled {return ch_unavailable(ch_disabled);}
    let slot=ch_modules+(task-1)*8;
    if load64(slot)<0 {return ch_unavailable("Kernel unavailable");}
    if !load64(slot) {
        let path=m_cat(ch_directory,m_cat("/",m_cat(cg_task_name(task),"-v1-gfx1201.hsaco")));
        store64(slot,-1);
        // Missing sidecars are a normal CPU-only installation. Avoid even
        // initializing ROCr in that case.
        if syscall(21,path,4,0,0,0,0)!=0 {return ch_unavailable("Kernel unavailable");}
        if !ch_start() {return 0;}
        let module=hsa_load_hsaco_file(path);
        if !module {return ch_unavailable("Kernel load failed");}
        store64(slot,module);
    }
    return load64(slot);
}
fn ch_reserve(slot,bytes) {
    if load64(slot+24)>=bytes {return 1;}
    let capacity=4096;
    while capacity<bytes {capacity=capacity*2;}
    if load64(slot) {hsa_free(load64(slot));store64(slot,0);store64(slot+24,0);}
    let ptr=hsa_alloc_host(capacity);
    if !ptr {return ch_unavailable("Mapped memory unavailable");}
    store64(slot,ptr);store64(slot+24,capacity);return 1;
}
// This is a private six-word ABI, registered only by the native host.
// The RDNA compiler bounds the flattened thread index against count, so
// count includes row padding. Kernels check their own logical X dimension.
fn ch_submit(task,a,b,c,d,e) {
    if task== -1 {
        if a!=ch_job || !ch_pending {return ch_unavailable("No such pending job");}
        ch_pending=0;
        if hsa_wait() {return ch_disable("Device completion failed");}
        if load64(a+16)==cg_task_pairs && !ch_pair_grid {
            let out=load64(a+8);ch_pair_grid= -1;
            // Each mask uses only 32 bits. Strip the acknowledgement
            // from the staging buffer before it can reach a caller.
            if (load64(out)>>32)==1 {
                store64(out,load64(out)&4294967295);ch_pair_grid=1;
            }
        }
        return load64(a+8);
    }
    if ch_disabled {return ch_unavailable(ch_disabled);}
    if ch_pending || hsa_pending_sync {return ch_unavailable("Compute queue busy");}
    if task {
        if task<1 || task>cg_task_count || a<1 || b<1 || c<1 || b>33554432 || c>33554432 {
            return ch_unavailable("Job exceeds device staging limit");
        }
        if !ch_load(task) || !ch_reserve(ch_job,b) || !ch_reserve(ch_job+8,c) {return 0;}
        store64(ch_job+16,task);return ch_job;
    }
    let x=b;let y=c;let z=d;
    if a!=ch_job || x<1 || x>16777216 || y<1 || y>65535 || z<1 || z>65535 {
        return ch_unavailable("Invalid dispatch dimensions");
    }
    if load64(a+16)==cg_task_pairs {
        store64(e+56,!ch_pair_grid);
        if ch_pair_grid==1 && x>=512 {y=(x+31)>>5;}
    }
    let gx=(x+63)/64;let threads=gx*64*y*z;
    if threads>4294967295 {return ch_unavailable("Dispatch exceeds index range");}
    let mod=load64(ch_modules+(load64(a+16)-1)*8);
    if load64(a+16)==cg_task_warp {
        if !ch_sines && x>=1024 {
            ch_sines=hsa_alloc_host(90001*8);
            if ch_sines {cp_run(cp_sine_job,ch_sines,90001,2048);}
        }
        store64(e+56,ch_sines);
    }
    if hsa_enqueue_3d(mod,gx,y,z,64,1,1,0,load64(a),load64(a+8),threads,e,1) {
        return ch_disable("Device dispatch failed");
    }
    ch_pending=1;return 1;
}
fn cad_compute_close() {
    cp_hook=0;cp_width=1;ch_team_close();cg_clock=0;
    if ch_pending {hsa_wait();ch_pending=0;}
    cg_compute_hook=0;cg_compute_mode=0;
    if ch_job {
        let i=0;
        while i<cg_task_count {
            let mod=load64(ch_modules+i*8);
            if mod>0 {hsa_unload_module(mod);}
            i=i+1;
        }
        hsa_free(load64(ch_job));hsa_free(load64(ch_job+8));
        syscall(11,ch_job,8192,0,0,0,0);
    }
    if ch_sines {hsa_free(ch_sines);ch_sines=0;}
    if ch_owns_runtime {hsa_close();}
    ch_owns_runtime=0;ch_directory=0;ch_modules=0;ch_job=0;ch_disabled=0;ch_pair_grid=0;
    cg_compute_counts=0;cg_compute_device=0;cg_compute_demand_ns=0;cad_compute_reset_stats();
    return 0;
}
fn cad_compute_open(mode,directory) {
    cad_compute_close();
    if m_eq(mode,"cpu") {
        cad_clock_open();
        let scratch=alloc(4096);
        if scratch>0 {
            cp_hook=native_callback(ch_team_run);
            if cp_hook {cp_width=ch_team_width(scratch);}
            syscall(11,scratch,4096,0,0,0,0);
        }
        return 1;
    }
    if m_eq(mode,"auto") {cg_compute_mode=1;}
    else if m_eq(mode,"gpu") {cg_compute_mode=2;}
    else {return 0;}
    let n=m_len(directory);
    if !n || n>=4096 {cg_compute_mode=0;return 0;}
    let base=alloc(8192);
    if base<=0 {cg_compute_mode=0;return 0;}
    // New anonymous pages are zeroed. No pointers into the project arena.
    cad_clock_open();
    ch_job=base;ch_modules=base+40;cg_compute_counts=ch_modules+cg_task_count*8;
    ch_directory=m_copy(base+4096,directory,n+1);
    if hsa_is_open && m_eq(hsa_device_name(),"gfx1201") {cg_compute_device="gfx1201";}
    cp_hook=native_callback(ch_team_run);
    if cp_hook {cp_width=ch_team_width(base);}
    cg_compute_hook=native_callback(ch_submit);
    if !cg_compute_hook {cad_compute_close();return 0;}
    return 1;
}
// Explicit diagnostics may initialize the runtime. Normal startup is lazy.
fn cad_compute_probe() {
    let available=j_object();let i=1;
    while i<=cg_task_count {
        let ok=0;
        if cg_compute_hook && ch_load(i) {ok=1;}
        j_add(available,cg_task_name(i),j_new(5,ok));i=i+1;
    }
    let report=cad_compute_stats();j_add(report,"available",available);return report;
}
