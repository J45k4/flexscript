// Pass libc.so.6 getpid on Linux or kernel32.dll GetCurrentProcessId on Windows.
fn weighted(a,b,c,d,e,f) {
    return a+2*b+3*c+4*d+5*e+6*f;
}

fn main(argc,argv) {
    if argc!=3 || load64(argv+24) {return 1;}
    let library=ffi_open(load64(argv+8));
    if !library {return 2;}
    let pid=ffi_symbol(library,load64(argv+16));
    if !pid || ffi_call_u32(pid,0,0,0,0,0,0)!=syscall(39,0,0,0,0,0,0) {return 3;}
    let p=alloc(4096);
    if p<=0 || load64(p) {return 4;}
    store64(p,ffi_call(native_callback(weighted),1,2,3,4,5,6));
    if syscall(1,1,"ok\n",3,0,0,0)!=3 {return 5;}
    return load64(p);
}
