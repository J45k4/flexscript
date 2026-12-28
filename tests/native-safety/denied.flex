// No grants at all. Denial precedes translation, even for an impossible
// buffer. Only the internal allocator, exact release and exit are available.
fn main() {
    let p=alloc(32);if p<=0 {return 1;}
    if syscall(0,0,-1,1,0,0,0)!= -1 || syscall(1,1,-1,1,0,0,0)!= -1 {return 2;}
    if syscall(318,p,32,0,0,0,0)!= -1 || syscall(228,1,p,0,0,0,0)!= -1 {return 3;}
    if syscall(2,"/",0,0,0,0,0)!= -1 || syscall(257,-100,"/",0,0,0,0)!= -1 {return 4;}
    if syscall(41,2,1,0,0,0,0)!= -1 || syscall(42,3,p,16,0,0,0)!= -1 {return 5;}
    if syscall(9,0,8,3,34,-1,0)!= -1 || syscall(10,p,32,1,0,0,0)!= -1 {return 6;}
    if syscall(39,0,0,0,0,0,0)!= -1 || syscall(317,0,0,0,0,0,0)!= -1 {return 7;}
    if syscall(7,p,1,0,0,0,0)!= -1 || syscall(72,3,3,0,0,0,0)!= -1 {return 8;}
    if syscall(0x10000003c,99,0,0,0,0,0)!= -1 || syscall(-1,0,0,0,0,0,0)!= -1 {return 9;}
    if syscall(11,p,32,0,0,0,0) {return 10;}
    return 42;
}
