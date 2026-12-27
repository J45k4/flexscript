// The default CAD library stays usable in the VM and WebAssembly. A native
// host can opt into a device by importing cad/hybrid.flex and opening it.
// No document can select a code object or supply a callback.
import "math.flex";

global cg_task_gyroid=1;
global cg_task_cells=2;
global cg_task_normals=3;
global cg_task_pairs=4;
global cg_task_slices=5;
global cg_task_warp=6;
global cg_task_count=6;

global cg_compute_mode=0; // 0 CPU, 1 automatic, 2 prefer GPU even for small jobs
global cg_compute_hook=0;
global cg_compute_cpu=0;
global cg_compute_gpu=0;
global cg_compute_fallbacks=0;
global cg_compute_reason=0;
global cg_compute_device=0;
global cg_compute_counts=0;
global cg_compute_demand_ns=0;

fn cg_task_name(task) {
    if task==cg_task_gyroid {return "gyroid";}
    if task==cg_task_cells {return "cells";}
    if task==cg_task_normals {return "normals";}
    if task==cg_task_pairs {return "pairs";}
    if task==cg_task_slices {return "slices";}
    if task==cg_task_warp {return "warp";}
    return "unknown";
}
fn cg_task_minimum(task) {
    if task==cg_task_gyroid {return 32768;}
    if task==cg_task_cells {return 32768;}
    if task==cg_task_normals {return 4096;}
    if task==cg_task_pairs {return 16384;}
    if task==cg_task_slices {return 65536;}
    if task==cg_task_warp {return 1024;}
    return 0x7fffffffffffffff;
}
fn cad_compute_reset_stats() {
    cg_compute_cpu=0;cg_compute_gpu=0;cg_compute_fallbacks=0;cg_compute_reason=0;
    if cg_compute_counts {
        let i=0;while i<cg_task_count {store64(cg_compute_counts+i*8,0);i=i+1;}
    }
    return 0;
}
fn cad_compute_stats() {
    let report=j_object();let mode="cpu";let kernels=j_object();
    if cg_compute_mode==1 {mode="auto";}
    if cg_compute_mode==2 {mode="gpu";}
    cg_j_text(report,"mode",mode);
    if cg_compute_device {cg_j_text(report,"device",cg_compute_device);}
    if cg_compute_reason {cg_j_text(report,"last_fallback",cg_compute_reason);}
    cg_j_int(report,"cpu_jobs",cg_compute_cpu);cg_j_int(report,"gpu_jobs",cg_compute_gpu);
    cg_j_int(report,"fallbacks",cg_compute_fallbacks);
    let task=1;
    while task<=cg_task_count {
        let count=0;if cg_compute_counts {count=load64(cg_compute_counts+(task-1)*8);}
        cg_j_int(kernels,cg_task_name(task),count);task=task+1;
    }
    j_add(report,"gpu_kernels",kernels);return report;
}
// Estimate amortization from repeated eligible work. Opening ROCr for a
// single small edit can cost more than building the entire part. These
// conservative per-item savings are policy hints, never geometry inputs.
fn cg_compute_worth(task,items,ns) {
    if items<cg_task_minimum(task) {return 0;}
    if cg_compute_device || cg_compute_demand_ns>=40000000 {return 1;}
    cg_compute_demand_ns=cg_compute_demand_ns+items*ns;
    return cg_compute_demand_ns>=40000000;
}
fn cg_compute_eligible(task,items) {
    let ns=3;
    if task==cg_task_gyroid {ns=9;}
    if task==cg_task_normals {ns=100;}
    if task==cg_task_pairs {ns=6;}
    if task==cg_task_warp {ns=180;}
    return cg_compute_worth(task,items,ns);
}
// One job at a time, just like the shared CAD arena. Both mapped
// buffers belong to the host. A result is borrowed until the next prepare.
// Every caller has an equivalent CPU path for either failure point.
fn cg_compute_prepare(task,items,input_bytes,output_bytes) {
    if !cg_compute_mode || !cg_compute_hook || (cg_compute_mode==1 && !cg_compute_eligible(task,items)) {
        cg_compute_cpu=cg_compute_cpu+1;return 0;
    }
    let job=ffi_call(cg_compute_hook,task,items,input_bytes,output_bytes,0,0);
    if !job {cg_compute_cpu=cg_compute_cpu+1;cg_compute_fallbacks=cg_compute_fallbacks+1;}
    return job;
}
fn cg_compute_enqueue(job,x,y,z,words) {
    if !job {return 0;}
    if ffi_call(cg_compute_hook,0,job,x,y,z,words) {return job;}
    cg_compute_cpu=cg_compute_cpu+1;cg_compute_fallbacks=cg_compute_fallbacks+1;
    return 0;
}
fn cg_compute_collect(job) {
    if !job {return 0;}
    let out=ffi_call(cg_compute_hook,-1,job,0,0,0,0);
    if out {
        cg_compute_gpu=cg_compute_gpu+1;
        let slot=cg_compute_counts+(load64(job+16)-1)*8;
        store64(slot,load64(slot)+1);
    }else {
        cg_compute_cpu=cg_compute_cpu+1;cg_compute_fallbacks=cg_compute_fallbacks+1;
    }
    return out;
}
fn cg_compute_run(job,x,y,z,words) {
    return cg_compute_collect(cg_compute_enqueue(job,x,y,z,words));
}
// Aligned staging between the CAD arena and a mapped device buffer.
fn cg_compute_copy(dst,src,bytes) {
    let end=src+bytes;
    while src+32<=end {
        store64(dst,load64(src));store64(dst+8,load64(src+8));
        store64(dst+16,load64(src+16));store64(dst+24,load64(src+24));
        dst=dst+32;src=src+32;
    }
    while src<end {store64(dst,load64(src));dst=dst+8;src=src+8;}
    return 0;
}
