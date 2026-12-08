// Optional native force kernel over the public ribbon object's layout.
import "../ribbon.flex";
import "../../../lib/ffi.flex";

fn rc_native_open(path) {
    let library=ffi_open(path);
    if !library { return 0; }
    let begin=ffi_symbol(library,"native_ribbon_group_begin");
    let end=ffi_symbol(library,"native_ribbon_group_end");
    let mode=ffi_symbol(library,"native_ribbon_folded");
    if !begin || !end || !mode { ffi_close(library); return 0; }
    let backend=alloc(32);
    if backend<=0 { ffi_close(library); return 0; }
    store64(backend,library);
    store64(backend+8,begin);
    store64(backend+16,end);
    store64(backend+24,ffi_call(mode,0,0,0,0,0,0));
    return backend;
}

fn rc_native_step_group(backend,chains,count) {
    if !backend || count<1 || count>128 { return 0; }
    let mode=load64(backend+24);
    let i=0;
    while i<count {
        let chain=load64(chains+i*8);
        if !chain || load64(chain+112)!=mode { return 0; }
        i=i+1;
    }
    let world=ffi_call(load64(backend+8),chains,count,0,0,0,0);
    if !world { return 0; }
    let result=ph_step(world);
    ffi_call(load64(backend+16),chains,count,0,0,0,0);
    return result;
}

fn rc_native_close(backend) {
    ffi_close(load64(backend));
    return syscall(11,backend,32,0,0,0,0);
}
