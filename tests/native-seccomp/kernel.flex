// Compile this probe in raw mode. Install the exact sock_filter bytes
// extracted from a checked ELF, then issue Linux syscalls directly. Each
// failure has a distinct exit status, even when stderr is unavailable.
fn probe_policy(path) {
    let fd=syscall(2,path,0,0,0,0,0);
    if fd<0 {return 0;}
    let p=alloc(32769);
    let program=alloc(16);
    if p<=0 || program<=0 {return 0;}
    let n=0;let done=0;
    while !done && n<32769 {
        let got=syscall(0,fd,p+n,32769-n,0,0,0);
        if got==0 {done=1;}
        else if got>0 {n=n+got;}
        else if got!= -4 {return 0;}
    }
    if syscall(3,fd,0,0,0,0,0) || n<=0 || (n&7) {return 0;}
    store64(program,n/8);store64(program+8,p);
    return program;
}

// FD 19 is the reader, 20 the writer and 21 a preconnected socket.
// The original descriptor numbers remain open but have no grants.
fn probe_fds(b) {
    if syscall(293,b,2048,0,0,0,0) {return 0;} // pipe2 O_NONBLOCK
    if syscall(33,load64(b)&0xffffffff,19,0,0,0,0)!=19 {return 0;}
    if syscall(33,load64(b)>>32,20,0,0,0,0)!=20 {return 0;}
    if syscall(53,1,1,0,b,0,0) {return 0;} // AF_UNIX SOCK_STREAM
    if syscall(33,load64(b)&0xffffffff,21,0,0,0,0)!=21 {return 0;}
    return syscall(1,load64(b)>>32,"K",1,0,0,0)==1;
}
fn probe_memory() {
    let p=syscall(9,0,4096,3,34,-1,0);
    if p<=0 {return 10;}
    store64(p,42);
    if syscall(10,p,4096,1,0,0,0)!= -1 {return 11;}
    if load64(p)!=42 || syscall(11,p,4096,0,0,0,0) {return 12;}
    if syscall(9,0,4096,1,34,-1,0)!= -1 {return 13;}
    if syscall(9,0,4096,7,34,-1,0)!= -1 {return 14;}
    if syscall(9,0,4096,3,33,-1,0)!= -1 {return 15;}
    if syscall(9,0,4096,3,34,0xffffffff,0)!= -1 {return 16;}
    if syscall(9,0,4096,3,34,-1,4096)!= -1 {return 17;}
    let hi=1<<32;
    if syscall(9,hi,4096,3,34,-1,0)!= -1 {return 18;}
    if syscall(9,0,4096,hi+3,34,-1,0)!= -1 {return 19;}
    if syscall(9,0,4096,3,hi+34,-1,0)!= -1 {return 20;}
    if syscall(9,0,4096,3,34,-1,hi)!= -1 {return 21;}
    return 0;
}
fn probe_io(b,mode) {
    let expected= -1;
    if mode&1 {expected=0;}
    if syscall(0,0,b,0,0,0,0)!=expected {return 30;}
    if syscall(1,1,b,0,0,0,0)!=expected || syscall(1,2,b,0,0,0,0)!=expected {return 31;}
    if syscall(0,1,b,0,0,0,0)!= -1 || syscall(1,0,b,0,0,0,0)!= -1 {return 32;}
    if syscall(0,20,b,0,0,0,0)!= -1 || syscall(1,19,b,0,0,0,0)!= -1 {return 33;}
    if syscall(0,21,b,0,0,0,0)!= -1 || syscall(1,21,b,0,0,0,0)!= -1 {return 34;}
    if syscall(0,(1<<32)+19,b,0,0,0,0)!= -1 || syscall(1,(1<<32)+20,b,0,0,0,0)!= -1 {return 35;}
    if mode&4 {
        if syscall(1,20,"Q",1,0,0,0)!=1 || syscall(0,19,b,1,0,0,0)!=1 || load8(b)!=81 {return 36;}
    }else if syscall(1,20,b,0,0,0,0)!= -1 || syscall(0,19,b,0,0,0,0)!= -1 {return 37;}
    expected= -1;
    if mode&8 {expected=0;}
    if syscall(228,1,b,0,0,0,0)!=expected {return 38;}
    expected= -1;
    if mode&16 {expected=16;}
    if syscall(318,b,16,0,0,0,0)!=expected {return 39;}
    if syscall(228,2,b,0,0,0,0)!= -1 || syscall(228,(1<<32)+1,b,0,0,0,0)!= -1 {return 71;}
    if syscall(318,b,0,2,0,0,0)!= -1 || syscall(318,b,0,1<<32,0,0,0)!= -1 {return 72;}
    return 0;
}
fn probe_control(b,enabled) {
    let hi=1<<32;
    store64(b,21|(1<<32));store64(b+8,0);
    if syscall(7,b,0,0,0,0,0)!= -1 || syscall(7,b,2,0,0,0,0)!= -1 {return 40;}
    if syscall(7,b,hi+1,0,0,0,0)!= -1 {return 41;}
    if syscall(7,b,1,-1,0,0,0)!= -1 || syscall(7,b,1,hi,0,0,0)!= -1 {return 73;}
    if syscall(72,19,3,0,0,0,0)!= -1 || syscall(72,21+hi,3,0,0,0,0)!= -1 {return 42;}
    if syscall(72,21,1,0,0,0,0)!= -1 || syscall(72,21,0,0,0,0,0)!= -1 {return 43;}
    if syscall(72,21,3,1,0,0,0)!= -1 || syscall(72,21,2,0,0,0,0)!= -1 {return 44;}
    if syscall(72,21,4,2,0,0,0)!= -1 || syscall(72,21,4,2048,0,0,0)!= -1 {return 45;}
    if syscall(72,21,hi+3,0,0,0,0)!= -1 || syscall(72,21,4,hi+2050,0,0,0)!= -1 {return 46;}
    if !enabled {
        if syscall(7,b,1,0,0,0,0)!= -1 || syscall(72,21,3,0,0,0,0)!= -1 {return 47;}
        return 0;
    }
    if syscall(7,b,1,0,0,0,0)!=1 || !(load8(b+6)&1) {return 48;}
    if syscall(72,21,3,0,0,0,0)!=2 {return 49;}
    if syscall(72,21,4,2050,0,0,0) || syscall(72,21,3,0,0,0,0)!=2050 {return 50;}
    if syscall(72,21,2,1,0,0,0) {return 51;}
    return 0;
}
fn probe_socket(b,enabled) {
    let hi=1<<32;
    if syscall(44,20,b,1,64,0,0)!= -1 || syscall(45,19,b,1,64,0,0)!= -1 {return 60;}
    if syscall(44,hi+21,b,1,64,0,0)!= -1 || syscall(45,hi+21,b,1,64,0,0)!= -1 {return 61;}
    if syscall(44,21,b,1,64,hi,0)!= -1 || syscall(45,21,b,1,64,0,hi)!= -1 {return 62;}
    if syscall(44,21,b,1,64,0,1)!= -1 || syscall(45,21,b,1,64,b,0)!= -1 {return 63;}
    if syscall(48,20,2,0,0,0,0)!= -1 || syscall(3,19,0,0,0,0,0)!= -1 {return 64;}
    if syscall(48,hi+21,2,0,0,0,0)!= -1 || syscall(3,hi+21,0,0,0,0,0)!= -1 {return 65;}
    if syscall(48,21,3,0,0,0,0)!= -1 || syscall(48,21,hi+2,0,0,0,0)!= -1 {return 74;}
    if syscall(44,21,b,1,1,0,0)!= -1 || syscall(45,21,b,1,0x4000,0,0)!= -1 {return 75;}
    if syscall(44,21,b,1,hi+64,0,0)!= -1 || syscall(45,21,b,1,hi+64,0,0)!= -1 {return 76;}
    if !enabled {
        if syscall(44,21,b,1,64,0,0)!= -1 || syscall(45,21,b,1,64,0,0)!= -1 {return 66;}
        if syscall(48,21,2,0,0,0,0)!= -1 || syscall(3,21,0,0,0,0,0)!= -1 {return 67;}
        return 0;
    }
    if syscall(45,21,b,1,64,0,0)!=1 || load8(b)!=75 {return 68;}
    if syscall(44,21,b,1,0x4040,0,0)!=1 {return 69;}
    if syscall(48,21,2,0,0,0,0) || syscall(3,21,0,0,0,0,0) {return 70;}
    return 0;
}
fn main(argc,argv) {
    if argc!=3 {return 1;}
    let program=probe_policy(load64(argv+8));
    let text=load64(argv+16);
    let mode=0;
    while load8(text) {mode=mode*10+load8(text)-48;text=text+1;}
    let b=alloc(64);
    if !program || b<=0 || !probe_fds(b) {return 2;}
    if (mode&2) && syscall(44,21,"C",1,64,0,0)!=1 {return 7;} // outer policy control
    if syscall(157,38,1,0,0,0,0) {return 3;}
    if syscall(317,1,0,program,0,0,0) {return 4;}
    if syscall(39,0,0,0,0,0,0)!= -1 || syscall(257,-100,"/dev/null",0,0,0,0)!= -1 {return 5;}
    if syscall(157,39,0,0,0,0,0)!= -1 || syscall(317,1,0,program,0,0,0)!= -1 {return 6;}
    let status=probe_memory();if status {return status;}
    status=probe_io(b,mode);if status {return status;}
    status=probe_control(b,mode&2);if status {return status;}
    status=probe_socket(b,mode&2);if status {return status;}
    if mode&1 {syscall(231,0,0,0,0,0,0);}
    else {syscall(60,0,0,0,0,0,0);}
    return 99;
}
