import "../../lib/platform/host.flex";
// WebGPU FFI adapter (libwebgpu.so). Provides the same render_* surface
// as OpenGL 4.5 / WebGL2 for browser or native WebGPU hosts.
global render__wgpu_lib=0;
global render__wgpu_checked=0;
global render__wgpu_cache=0;

fn render__wgpu_env_gl() {
    let libc=ffi_open("libc.so.6");if !libc {return 0;}
    let sym=ffi_symbol(libc,"getenv");if !sym {ffi_close(libc);return 0;}
    let val=ffi_call(sym,"FLEX_RENDER_BACKEND",0,0,0,0,0);
    let is_gl=0;
    if val && load8(val)==103 && load8(val+1)==108 && load8(val+2)==0 {is_gl=1;}
    ffi_close(libc);return is_gl;
}

fn render__wgpu_available() {
    if platform_windows() {return 0;}
    if !render__wgpu_checked {
        render__wgpu_checked=1;
        if !render__wgpu_env_gl() {
            render__wgpu_lib=ffi_open("libwebgpu.so");
            if render__wgpu_lib {render__wgpu_cache=gui__zero(alloc(4096),4096);}
        }
    }
    return render__wgpu_lib!=0;
}

fn render__wgpu_sym(name) {
    if !render__wgpu_lib {return 0;}
    let slot=((name>>3)^(name>>12))&255;let probes=0;
    while probes<256 {
        let entry=render__wgpu_cache+slot*16;let key=load64(entry);
        if key==name {return load64(entry+8);}
        if !key {
            let fn_ptr=ffi_symbol(render__wgpu_lib,name);
            if !fn_ptr {return 0;}
            store64(entry,name);store64(entry+8,fn_ptr);return fn_ptr;
        }
        slot=(slot+1)&255;probes=probes+1;
    }
    return ffi_symbol(render__wgpu_lib,name);
}

fn render__wgpu_call(name,a,b,c,d,e,f) {
    let s=render__wgpu_sym(name);if !s {return 0;}
    return ffi_call(s,a,b,c,d,e,f);
}

fn render_is_webgpu(d) {return d && load64(d+56)!=0;}
