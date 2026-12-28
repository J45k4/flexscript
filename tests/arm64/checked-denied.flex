fn main() {
    let p=alloc(32);
    if p<=0 || store64(p+24,42)!=load64(p+24) {return 1;}
    // An ungranted request must be denied before using any guest buffer.
    if syscall(63,7,-1,1,0,0,0)!= -1 || syscall(64,8,-1,1,0,0,0)!= -1
        || syscall(113,1,-1,0,0,0,0)!= -1 || syscall(278,-1,16,0,0,0,0)!= -1
        || syscall(206,5,-1,1,0,0,0)!= -1 || syscall(207,5,-1,1,0,0,0)!= -1
        || syscall(25,5,3,0,0,0,0)!= -1 || syscall(57,5,0,0,0,0,0)!= -1
        || syscall(73,-1,1,-1,0,8,0)!= -1 || syscall(210,5,2,0,0,0,0)!= -1 {return 2;}
    if syscall(215,p,32,0,0,0,0) {return 3;}
    return 42;
}
