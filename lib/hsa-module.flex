import "hsa.flex";

// Use the caller's HSA session and kernel directory, just like the renderer.
// Loading a missing module is recoverable. Keep no borrowed path in HSA.
fn hsa_module_from_dir(dir,name) {
    if !hsa_is_open || dir<=0 || name<=0 || !load8(dir) || !load8(name) {return 0;}
    let path=alloc(4096);if path<=0 {return 0;}
    let n=0;
    while n<4095 && load8(dir+n) {store8(path+n,load8(dir+n));n=n+1;}
    if n<4095 && load8(path+n-1)!=47 {store8(path+n,47);n=n+1;}
    while n<4095 && load8(name) {store8(path+n,load8(name));n=n+1;name=name+1;}
    let mod=0;
    if !load8(name) {
        store8(path+n,0);mod=hsa_load_hsaco_file(path);
        if hsa_error_text==path {hsa_error_text=0;}
    }
    syscall(11,path,4096,0,0,0,0);return mod;
}
