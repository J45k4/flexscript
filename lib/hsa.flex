// Direct Linux HSA / ROCm runtime adapter for AMD RDNA4 (.hsaco) code objects.
// Drives /opt/rocm/lib/libhsa-runtime64.so.1 directly via Flexscript FFI:
// zero HIP runtime, zero LLVM, zero external C shim.
import "ffi.flex";
import "ffi-words.flex";

global hsa_library = 0;
global hsa_status = 0;
global hsa_error_text = 0;
global hsa_is_open = 0;
global hsa_ffi_ctx = 0;

global hsa_cpu_agent = 0;
global hsa_gpu_agent = 0;
global hsa_gpu_profile = 0;
global hsa_gpu_name = 0;
global hsa_gpu_pool = 0;
global hsa_gpu_pool_bytes = 0;
global hsa_kernarg_pool = 0;
global hsa_host_pool = 0;
global hsa_queue = 0;
global hsa_queue_base = 0;
global hsa_queue_doorbell = 0;
global hsa_queue_size = 0;
global hsa_comp_sig = 0;
global hsa_kernarg_ring = 0;
global hsa_kernarg_slot = 0;
global hsa_kernarg_slots = 64;
global hsa_kernarg_stride = 384;
global hsa_stage_buf = 0;
global hsa_stage_bytes = 16777216;
global hsa_last_pidx = -1;
global hsa_pending_sync = 0;
global hsa_pool_search_kind = 0;
global hsa_cb_agent = 0;
global hsa_cb_pool = 0;

fn hsa_u16_le(p, v) {
    store8(p, v & 255);
    store8(p + 1, (v >> 8) & 255);
    return 0;
}
fn hsa_u32_le(p, v) {
    store8(p, v & 255);
    store8(p + 1, (v >> 8) & 255);
    store8(p + 2, (v >> 16) & 255);
    store8(p + 3, (v >> 24) & 255);
    return 0;
}
fn hsa_get_u32_le(p) {
    return load8(p) | (load8(p + 1) << 8) | (load8(p + 2) << 16) | (load8(p + 3) << 24);
}
fn hsa_zero(p, n) {
    let i = 0;
    while i + 8 <= n { store64(p + i, 0); i = i + 8; }
    while i < n { store8(p + i, 0); i = i + 1; }
    return 0;
}
fn hsa_sym(name) {
    if !hsa_library {
        hsa_library = ffi_open("/opt/rocm/lib/libhsa-runtime64.so.1");
        if !hsa_library { hsa_library = ffi_open("libhsa-runtime64.so.1"); }
        if !hsa_library { hsa_library = ffi_open("libhsa-runtime64.so"); }
    }
    if !hsa_library {
        hsa_status = -10001;
        hsa_error_text = "libhsa-runtime64.so.1 unavailable";
        return 0;
    }
    let s = ffi_symbol(hsa_library, name);
    if !s {
        hsa_status = -10002;
        hsa_error_text = name;
        return 0;
    }
    return s;
}
fn hsa_call(name, a, b, c, d, e, f) {
    let s = hsa_sym(name);
    if !s { return hsa_status; }
    hsa_status = ffi_call_u32(s, a, b, c, d, e, f);
    if hsa_status { hsa_error_text = name; }
    return hsa_status;
}
fn hsa_call_i64(name, a, b, c, d, e, f) {
    let s = hsa_sym(name);
    if !s { return -1; }
    hsa_status = 0;
    return ffi_call(s, a, b, c, d, e, f);
}
fn hsa_error() {
    if hsa_status == -10001 { return "libhsa-runtime64.so.1 unavailable"; }
    if hsa_status == -10002 {
        if hsa_error_text { return hsa_error_text; }
        return "required HSA symbol unavailable";
    }
    if hsa_status == -10003 { return "HSA device or memory pool not found"; }
    let s = hsa_sym("hsa_status_string");
    if s && hsa_status > 0 {
        let p = alloc(8);
        store64(p, 0);
        let rc = ffi_call_u32(s, hsa_status, p, 0, 0, 0, 0);
        let str = load64(p);
        syscall(11, p, 8, 0, 0, 0, 0);
        if !rc && str { return str; }
    }
    if hsa_error_text { return hsa_error_text; }
    return "unknown HSA error";
}

// 6-arg SysV callbacks for hsa_iterate_agents and hsa_amd_agent_iterate_memory_pools.
fn hsa_agent_cb(agent, data, c, d, e, f) {
    let info = alloc(64);
    hsa_zero(info, 64);
    if !hsa_call("hsa_agent_get_info", agent, 17, info, 0, 0, 0) {
        let dev = hsa_get_u32_le(info);
        if dev == 0 && !hsa_cpu_agent {
            hsa_cpu_agent = agent;
        } else if dev == 1 && !hsa_gpu_agent {
            hsa_gpu_agent = agent;
            hsa_zero(info, 64);
            if !hsa_call("hsa_agent_get_info", agent, 4, info, 0, 0, 0) {
                hsa_gpu_profile = hsa_get_u32_le(info);
            }
            if !hsa_gpu_name { hsa_gpu_name = alloc(64); }
            hsa_zero(hsa_gpu_name, 64);
            hsa_call("hsa_agent_get_info", agent, 0, hsa_gpu_name, 0, 0, 0);
        }
    }
    syscall(11, info, 64, 0, 0, 0, 0);
    return 0;
}
fn hsa_pool_cb(pool, data, c, d, e, f) {
    let info = alloc(32);
    hsa_zero(info, 32);
    let ok = 1;
    if hsa_call("hsa_amd_memory_pool_get_info", pool, 0, info, 0, 0, 0) { ok = 0; }
    let seg = hsa_get_u32_le(info);
    if ok && seg != 0 { ok = 0; } // HSA_AMD_SEGMENT_GLOBAL == 0
    if ok {
        hsa_zero(info, 32);
        if hsa_call("hsa_amd_memory_pool_get_info", pool, 5, info, 0, 0, 0) { ok = 0; }
        if !load8(info) { ok = 0; } // RUNTIME_ALLOC_ALLOWED
    }
    if ok {
        hsa_zero(info, 32);
        if hsa_call("hsa_amd_memory_pool_get_info", pool, 1, info, 0, 0, 0) { ok = 0; }
        let flags = hsa_get_u32_le(info);
        hsa_zero(info, 32);
        hsa_call("hsa_amd_memory_pool_get_info", pool, 2, info, 0, 0, 0);
        let bytes = load64(info);
        if hsa_pool_search_kind == 1 {
            // GPU VRAM pool: largest allocatable global pool.
            if bytes > hsa_gpu_pool_bytes {
                hsa_gpu_pool = pool;
                hsa_gpu_pool_bytes = bytes;
            }
        } else if hsa_pool_search_kind == 2 {
            // CPU pools: kernarg (flag 1) and fine-grained host staging (flag 2).
            if (flags & 1) && !hsa_kernarg_pool { hsa_kernarg_pool = pool; }
            if (flags & 2) && !(flags & 1) && !hsa_host_pool { hsa_host_pool = pool; }
            else if (flags & 2) && !hsa_host_pool { hsa_host_pool = pool; }
        }
    }
    syscall(11, info, 32, 0, 0, 0, 0);
    return 0;
}

fn hsa_pool_alloc(pool, bytes) {
    if !pool || bytes <= 0 { hsa_status = -10003; return 0; }
    let p = alloc(8);
    store64(p, 0);
    let rc = hsa_call("hsa_amd_memory_pool_allocate", pool, bytes, 0, p, 0, 0);
    let ptr = load64(p);
    syscall(11, p, 8, 0, 0, 0, 0);
    if rc { return 0; }
    return ptr;
}
fn hsa_allow_gpu(ptr) {
    if !ptr || !hsa_gpu_agent { return -1; }
    let ag = alloc(8);
    store64(ag, hsa_gpu_agent);
    let rc = hsa_call("hsa_amd_agents_allow_access", 1, ag, 0, ptr, 0, 0);
    syscall(11, ag, 8, 0, 0, 0, 0);
    return rc;
}

fn hsa_open() {
    if hsa_is_open { return 1; }
    hsa_status = 0;
    hsa_error_text = 0;
    hsa_cpu_agent = 0;
    hsa_gpu_agent = 0;
    hsa_gpu_profile = 0;
    hsa_gpu_pool = 0;
    hsa_gpu_pool_bytes = 0;
    hsa_kernarg_pool = 0;
    hsa_host_pool = 0;
    hsa_queue = 0;
    hsa_comp_sig = 0;
    hsa_kernarg_ring = 0;
    hsa_kernarg_slot = 0;
    hsa_stage_buf = 0;
    hsa_last_pidx = -1;
    hsa_pending_sync = 0;

    if !hsa_ffi_ctx { hsa_ffi_ctx = ffi_words_context(); }
    if !hsa_ffi_ctx { hsa_status = -10003; hsa_error_text = "ffi_words_context failed"; return 0; }

    if hsa_call("hsa_init", 0, 0, 0, 0, 0, 0) { return 0; }
    hsa_cb_agent = native_callback(hsa_agent_cb);
    hsa_cb_pool = native_callback(hsa_pool_cb);
    if !hsa_cb_agent || !hsa_cb_pool {
        hsa_status = -10003;
        hsa_error_text = "HSA callbacks unavailable on this target";
        hsa_call("hsa_shut_down", 0, 0, 0, 0, 0, 0);
        return 0;
    }
    if hsa_call("hsa_iterate_agents", hsa_cb_agent, 0, 0, 0, 0, 0) {
        hsa_call("hsa_shut_down", 0, 0, 0, 0, 0, 0);
        return 0;
    }
    if !hsa_gpu_agent || !hsa_cpu_agent {
        hsa_status = -10003;
        hsa_error_text = "HSA GPU/CPU agent not found";
        hsa_call("hsa_shut_down", 0, 0, 0, 0, 0, 0);
        return 0;
    }
    hsa_pool_search_kind = 1;
    hsa_call("hsa_amd_agent_iterate_memory_pools", hsa_gpu_agent, hsa_cb_pool, 0, 0, 0, 0);
    hsa_pool_search_kind = 2;
    hsa_call("hsa_amd_agent_iterate_memory_pools", hsa_cpu_agent, hsa_cb_pool, 0, 0, 0, 0);
    if !hsa_gpu_pool || !hsa_kernarg_pool || !hsa_host_pool {
        hsa_status = -10003;
        hsa_error_text = "HSA memory pools missing";
        hsa_call("hsa_shut_down", 0, 0, 0, 0, 0, 0);
        return 0;
    }

    let qsize = 1024;
    let info = alloc(8);
    hsa_zero(info, 8);
    if !hsa_call("hsa_agent_get_info", hsa_gpu_agent, 14, info, 0, 0, 0) {
        let qmax = hsa_get_u32_le(info);
        if qmax > 0 && qmax < qsize { qsize = qmax; }
    }
    // hsa_queue_create(agent, size, type, callback, data, priv_size, group_size, &queue)
    let qcreate_sym = hsa_sym("hsa_queue_create");
    // Resolve queue and completion operations before publishing a packet.
    if !qcreate_sym || !hsa_sym("hsa_queue_add_write_index_relaxed")
        || !hsa_sym("hsa_signal_store_screlease") || !hsa_sym("hsa_signal_wait_scacquire") {
        syscall(11, info, 8, 0, 0, 0, 0);
        hsa_call("hsa_shut_down", 0, 0, 0, 0, 0, 0);
        return 0;
    }
    let args = alloc(64);
    store64(args + 0, hsa_gpu_agent);
    store64(args + 8, qsize);
    store64(args + 16, 0); // HSA_QUEUE_TYPE_MULTI
    store64(args + 24, 0);
    store64(args + 32, 0);
    store64(args + 40, -1 & 4294967295); // UINT32_MAX: let runtime size
    store64(args + 48, -1 & 4294967295);
    store64(info, 0); // previous contents were a queue size, never a queue pointer
    store64(args + 56, info);
    let qrc = ffi_words_call(hsa_ffi_ctx, qcreate_sym, args, 8) & 4294967295;
    syscall(11, args, 64, 0, 0, 0, 0);
    if !qrc { hsa_queue = load64(info); }
    syscall(11, info, 8, 0, 0, 0, 0);
    if qrc || !hsa_queue {
        hsa_status = qrc;
        hsa_error_text = "hsa_queue_create";
        hsa_call("hsa_shut_down", 0, 0, 0, 0, 0, 0);
        return 0;
    }
    // From here on partial setup failures unwind through hsa_close().
    hsa_is_open = 1;
    hsa_queue_base = load64(hsa_queue + 8);
    hsa_queue_doorbell = load64(hsa_queue + 16);
    hsa_queue_size = hsa_get_u32_le(hsa_queue + 24);

    let sigp = alloc(8);
    store64(sigp, 0);
    if hsa_call("hsa_signal_create", 1, 0, 0, sigp, 0, 0) {
        syscall(11, sigp, 8, 0, 0, 0, 0);
        hsa_close();
        return 0;
    }
    hsa_comp_sig = load64(sigp);
    syscall(11, sigp, 8, 0, 0, 0, 0);

    hsa_kernarg_ring = hsa_pool_alloc(hsa_kernarg_pool, hsa_kernarg_slots * hsa_kernarg_stride);
    if !hsa_kernarg_ring { hsa_close(); return 0; }
    if hsa_allow_gpu(hsa_kernarg_ring) { hsa_close(); return 0; }

    hsa_status = 0;
    hsa_error_text = 0;
    return 1;
}

fn hsa_close() {
    if hsa_pending_sync { hsa_wait(); }
    if hsa_stage_buf { hsa_call("hsa_amd_memory_pool_free", hsa_stage_buf, 0, 0, 0, 0, 0); hsa_stage_buf = 0; }
    if hsa_kernarg_ring { hsa_call("hsa_amd_memory_pool_free", hsa_kernarg_ring, 0, 0, 0, 0, 0); hsa_kernarg_ring = 0; }
    if hsa_comp_sig { hsa_call("hsa_signal_destroy", hsa_comp_sig, 0, 0, 0, 0, 0); hsa_comp_sig = 0; }
    if hsa_queue { hsa_call("hsa_queue_destroy", hsa_queue, 0, 0, 0, 0, 0); hsa_queue = 0; }
    if hsa_is_open {
        hsa_call("hsa_shut_down", 0, 0, 0, 0, 0, 0);
        hsa_is_open = 0;
    }
    return 0;
}

fn hsa_vram_total() { return hsa_gpu_pool_bytes; }
fn hsa_device_name() { return hsa_gpu_name; }

fn hsa_alloc_gpu(bytes) {
    if bytes <= 0 { return 0; }
    let aligned = (bytes + 4095) & -4096;
    return hsa_pool_alloc(hsa_gpu_pool, aligned);
}
fn hsa_alloc_host(bytes) {
    if bytes <= 0 { return 0; }
    let aligned = (bytes + 4095) & -4096;
    let ptr = hsa_pool_alloc(hsa_host_pool, aligned);
    if ptr && hsa_allow_gpu(ptr) { hsa_free(ptr); return 0; }
    return ptr;
}
fn hsa_free(ptr) {
    if !ptr { return 0; }
    return hsa_call("hsa_amd_memory_pool_free", ptr, 0, 0, 0, 0, 0);
}
fn hsa_copy_bytes(dst, src, n) {
    let i = 0;
    while i + 8 <= n { store64(dst + i, load64(src + i)); i = i + 8; }
    while i < n { store8(dst + i, load8(src + i)); i = i + 1; }
    return 0;
}
// Mapped host buffers need no bulk transfer scratch. Reserve it only for
// callers that actually upload or download device-local allocations.
fn hsa_ensure_staging() {
    if !hsa_is_open || hsa_stage_bytes <= 0 { return 0; }
    if !hsa_stage_buf { hsa_stage_buf = hsa_alloc_host(hsa_stage_bytes); }
    return hsa_stage_buf;
}
fn hsa_upload(gpu_dst, host_src, bytes) {
    if bytes <= 0 { return 0; }
    if !hsa_ensure_staging() { return -1; }
    let off = 0;
    while off < bytes {
        let chunk = bytes - off;
        if chunk > hsa_stage_bytes { chunk = hsa_stage_bytes; }
        hsa_copy_bytes(hsa_stage_buf, host_src + off, chunk);
        if hsa_call("hsa_memory_copy", gpu_dst + off, hsa_stage_buf, chunk, 0, 0, 0) { return hsa_status; }
        off = off + chunk;
    }
    return 0;
}
fn hsa_download(host_dst, gpu_src, bytes) {
    if bytes <= 0 { return 0; }
    if !hsa_ensure_staging() { return -1; }
    let off = 0;
    while off < bytes {
        let chunk = bytes - off;
        if chunk > hsa_stage_bytes { chunk = hsa_stage_bytes; }
        if hsa_call("hsa_memory_copy", hsa_stage_buf, gpu_src + off, chunk, 0, 0, 0) { return hsa_status; }
        hsa_copy_bytes(host_dst + off, hsa_stage_buf, chunk);
        off = off + chunk;
    }
    return 0;
}
fn hsa_zero_gpu(gpu_ptr, bytes) {
    if !gpu_ptr || bytes <= 0 { return 0; }
    let words = (bytes + 3) / 4;
    return hsa_call("hsa_amd_memory_fill", gpu_ptr, 0, words, 0, 0, 0);
}

// Module record (64 bytes): exec, reader, kernel object, private, group,
// kernarg size, owned file mapping and mapping length.
// The caller must retain buf until hsa_unload_module. The file loader
// below transfers its mapping to the module and releases it on unload.
fn hsa_load_hsaco(buf, len) {
    if !hsa_is_open || !buf || len <= 0 { hsa_status = -10003; return 0; }
    let tmp = alloc(16);
    store64(tmp, 0); store64(tmp + 8, 0);
    if hsa_call("hsa_code_object_reader_create_from_memory", buf, len, tmp, 0, 0, 0) {
        syscall(11, tmp, 16, 0, 0, 0, 0); return 0;
    }
    let reader = load64(tmp);
    store64(tmp, 0);
    if hsa_call("hsa_executable_create_alt", hsa_gpu_profile, 0, 0, tmp, 0, 0) {
        hsa_call("hsa_code_object_reader_destroy", reader, 0, 0, 0, 0, 0);
        syscall(11, tmp, 16, 0, 0, 0, 0); return 0;
    }
    let exec = load64(tmp);
    if hsa_call("hsa_executable_load_agent_code_object", exec, hsa_gpu_agent, reader, 0, 0, 0) {
        hsa_call("hsa_executable_destroy", exec, 0, 0, 0, 0, 0);
        hsa_call("hsa_code_object_reader_destroy", reader, 0, 0, 0, 0, 0);
        syscall(11, tmp, 16, 0, 0, 0, 0); return 0;
    }
    if hsa_call("hsa_executable_freeze", exec, 0, 0, 0, 0, 0) {
        hsa_call("hsa_executable_destroy", exec, 0, 0, 0, 0, 0);
        hsa_call("hsa_code_object_reader_destroy", reader, 0, 0, 0, 0, 0);
        syscall(11, tmp, 16, 0, 0, 0, 0); return 0;
    }
    let ag = alloc(8); store64(ag, hsa_gpu_agent);
    store64(tmp, 0);
    let rc = hsa_call("hsa_executable_get_symbol_by_name", exec, "flex_kernel.kd", ag, tmp, 0, 0);
    syscall(11, ag, 8, 0, 0, 0, 0);
    if rc {
        hsa_call("hsa_executable_destroy", exec, 0, 0, 0, 0, 0);
        hsa_call("hsa_code_object_reader_destroy", reader, 0, 0, 0, 0, 0);
        syscall(11, tmp, 16, 0, 0, 0, 0); return 0;
    }
    let sym = load64(tmp);
    hsa_zero(tmp, 16);
    rc = hsa_call("hsa_executable_symbol_get_info", sym, 22, tmp, 0, 0, 0); // KERNEL_OBJECT
    let kobj = load64(tmp);
    hsa_zero(tmp, 16);
    rc = rc | hsa_call("hsa_executable_symbol_get_info", sym, 14, tmp, 0, 0, 0); // PRIV_SEG_SIZE
    let priv = hsa_get_u32_le(tmp);
    hsa_zero(tmp, 16);
    rc = rc | hsa_call("hsa_executable_symbol_get_info", sym, 13, tmp, 0, 0, 0); // GROUP_SEG_SIZE
    let grp = hsa_get_u32_le(tmp);
    hsa_zero(tmp, 16);
    rc = rc | hsa_call("hsa_executable_symbol_get_info", sym, 11, tmp, 0, 0, 0); // KERNARG_SEG_SIZE
    let karg = hsa_get_u32_le(tmp);
    syscall(11, tmp, 16, 0, 0, 0, 0);

    let mod = alloc(64);
    if rc || mod <= 0 || !kobj || !karg || karg > hsa_kernarg_stride {
        if mod > 0 { syscall(11, mod, 64, 0, 0, 0, 0); }
        hsa_call("hsa_executable_destroy", exec, 0, 0, 0, 0, 0);
        hsa_call("hsa_code_object_reader_destroy", reader, 0, 0, 0, 0, 0);
        hsa_status = -10003;
        hsa_error_text = "Invalid HSA kernel descriptor";
        return 0;
    }
    store64(mod + 0, exec);
    store64(mod + 8, reader);
    store64(mod + 16, kobj);
    store64(mod + 24, priv);
    store64(mod + 32, grp);
    store64(mod + 40, karg);
    store64(mod + 48, 0);
    store64(mod + 56, 0);
    return mod;
}

fn hsa_load_hsaco_file(path) {
    let fd = syscall(2, path, 0, 0, 0, 0, 0);
    if fd < 0 { hsa_status = -10003; hsa_error_text = path; return 0; }
    let len = syscall(8, fd, 0, 2, 0, 0, 0);
    syscall(8, fd, 0, 0, 0, 0, 0);
    if len <= 0 { syscall(3, fd, 0, 0, 0, 0, 0); return 0; }
    let buf = alloc(len);
    if buf <= 0 { syscall(3, fd, 0, 0, 0, 0, 0); return 0; }
    let got = 0;
    let reading = 1;
    while got < len && reading {
        let r = syscall(0, fd, buf + got, len - got, 0, 0, 0);
        if r <= 0 { reading = 0; }
        else { got = got + r; }
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    if got != len { syscall(11, buf, len, 0, 0, 0, 0); return 0; }
    let mod = hsa_load_hsaco(buf, len);
    if mod { store64(mod + 48, buf); store64(mod + 56, len); }
    else { syscall(11, buf, len, 0, 0, 0, 0); }
    return mod;
}

fn hsa_unload_module(mod) {
    if !mod { return 0; }
    if load64(mod + 0) { hsa_call("hsa_executable_destroy", load64(mod + 0), 0, 0, 0, 0, 0); }
    if load64(mod + 8) { hsa_call("hsa_code_object_reader_destroy", load64(mod + 8), 0, 0, 0, 0, 0); }
    if load64(mod + 48) { syscall(11, load64(mod + 48), load64(mod + 56), 0, 0, 0, 0); }
    syscall(11, mod, 64, 0, 0, 0, 0);
    return 0;
}

fn hsa_ring() {
    if hsa_last_pidx >= 0 {
        hsa_call_i64("hsa_signal_store_screlease", hsa_queue_doorbell, hsa_last_pidx, 0, 0, 0, 0);
    }
    return 0;
}

fn hsa_wait() {
    if !hsa_pending_sync { return 0; }
    // A wait may wake spuriously. Never reuse a mapped output buffer
    // while the completion signal is still positive (condition LT 1).
    let value = 1;
    while value > 0 {
        value = hsa_call_i64("hsa_signal_wait_scacquire", hsa_comp_sig, 2, 1, -1, 0, 0);
    }
    hsa_pending_sync = 0;
    if value < 0 { hsa_status = value; hsa_error_text = "HSA dispatch failed"; return -1; }
    return 0;
}

// Enqueue a 3D kernel dispatch matching Flexscript's rdna-gfx1201 kernarg ABI.
// If sync==0, caller pipelines multiple dispatches and flushes with a sync==1
// dispatch or signaled hsa_enqueue_3d. Never enqueue more than hsa_kernarg_slots
// unwaited dispatches without syncing.
fn hsa_dispatch_3d(mod, gx, gy, gz, bx, by, bz, group_bytes, input, output, count, words8, sync) {
    let rc = hsa_enqueue_3d(mod, gx, gy, gz, bx, by, bz, group_bytes, input, output, count, words8, sync);
    if rc || !sync { return rc; }
    return hsa_wait();
}

// With signal=1 publish the packet and ring the doorbell now, but let the
// caller overlap independent host work before hsa_wait(). Only one signaled
// group may be in flight on this adapter's shared completion signal.
fn hsa_enqueue_3d(mod, gx, gy, gz, bx, by, bz, group_bytes, input, output, count, words8, signal) {
    if hsa_pending_sync { hsa_status = -10003; return -1; }
    if !hsa_is_open || !mod { hsa_status = -10003; return -1; }
    let slot = hsa_kernarg_ring + (hsa_kernarg_slot % hsa_kernarg_slots) * hsa_kernarg_stride;
    hsa_kernarg_slot = hsa_kernarg_slot + 1;
    store64(slot + 0, input);
    store64(slot + 8, output);
    store64(slot + 16, count);
    let i = 0;
    while i < 8 {
        let w = 0;
        if words8 { w = load64(words8 + i * 8); }
        store64(slot + 24 + i * 8, w);
        i = i + 1;
    }
    // Hidden HSA v5 kernargs expected by rdna-elf.flex
    hsa_u32_le(slot + 88, gx);
    hsa_u32_le(slot + 92, gy);
    hsa_u32_le(slot + 96, gz);
    hsa_u16_le(slot + 100, bx);
    hsa_u16_le(slot + 102, by);
    hsa_u16_le(slot + 104, bz);

    let pidx = hsa_call_i64("hsa_queue_add_write_index_relaxed", hsa_queue, 1, 0, 0, 0, 0);
    if pidx < 0 { return -1; }
    let pkt = hsa_queue_base + (pidx & (hsa_queue_size - 1)) * 64;
    let grp = load64(mod + 32);
    if group_bytes > grp { grp = group_bytes; }

    hsa_u16_le(pkt + 8, bz);
    hsa_u16_le(pkt + 10, 0);
    hsa_u32_le(pkt + 12, gx * bx); // grid_size is total work-items in HSA
    hsa_u32_le(pkt + 16, gy * by);
    hsa_u32_le(pkt + 20, gz * bz);
    hsa_u32_le(pkt + 24, load64(mod + 24)); // private_segment_size
    hsa_u32_le(pkt + 28, grp);                // group_segment_size
    store64(pkt + 32, load64(mod + 16));      // kernel_object
    store64(pkt + 40, slot);                  // kernarg_address
    store64(pkt + 48, 0);                     // reserved2
    if signal {
        hsa_call_i64("hsa_signal_store_screlease", hsa_comp_sig, 1, 0, 0, 0, 0);
        store64(pkt + 56, hsa_comp_sig);
        hsa_pending_sync = 1;
    } else {
        store64(pkt + 56, 0);
    }
    // One aligned x86-64 store publishes the valid header last, together
    // with setup (3D) and the first two workgroup dimensions. Byte stores
    // could expose a dispatch before its barrier and fence bits are ready.
    store64(pkt, 0x31502 | (bx << 32) | (by << 48));
    hsa_last_pidx = pidx;
    if signal { hsa_ring(); }
    return 0;
}
