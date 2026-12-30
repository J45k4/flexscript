// The platform runtimes reserve this host query. The original Linux seed
// compiler can still build this module without a new language intrinsic.
fn platform_windows() {return syscall(0x46534f53,0,0,0,0,0,0)==1;}
fn platform_macos() {return syscall(0x46534f53,0,0,0,0,0,0)==2;}
