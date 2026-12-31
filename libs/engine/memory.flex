fn en_alloc(bytes) {let p=alloc(bytes);if p<=0 {return 0;}return p;}
fn en_release(p,bytes) {if p && bytes {return syscall(11,p,bytes,0,0,0,0);}return 0;}
