// Run only inside the private kernel test image. Descriptor 5 is one end
// of a connected socket, 7 holds ABCDEFGH, and 8 records entry into main.
global visits=0;
fn sum(a,b,c,d,e,f) {
    visits=visits+1;
    return a+2*b+3*c+4*d+5*e+6*f;
}
fn negative(a,b,c,d,e,f) {return 0xabcdef0180000001;}
fn choose(which) {
    if which {return native_callback(sum);}
    return native_callback(negative);
}
fn recurse(n) {
    if !n {return 0;}
    return recurse(n-1)+1;
}
fn socket_cases(p) {
    if syscall(63,5,p,1,0,0,0)!= -1 || syscall(64,5,p,1,0,0,0)!= -1
        || syscall(25,5,0,7,0,0,0)!= -1 || syscall(25,5,2,0,0,0,0)!= -1
        || syscall(25,5,4,0,0,0,0)!= -1 || syscall(25,5,0x100000003,0,0,0,0)!= -1 {return 31;}
    if syscall(206,5,p,1,0,p,16)!= -1 || syscall(207,5,p,1,64,p,p+8)!= -1
        || syscall(207,5,p,1,0x100000040,0,0)!= -1 || syscall(206,5,p,1,1,0,0)!= -1
        || syscall(210,5,3,0,0,0,0)!= -1 || syscall(57,7,0,0,0,0,0)!= -1 {return 32;}
    if syscall(25,5,2,1,0,0,0) || syscall(25,5,4,2050,0,0,0)
        || !(syscall(25,5,3,0,0,0,0)&2048) {return 33;}
    store64(p,7|(1<<32));store64(p+8,0);store64(p+16,0);
    if syscall(73,p,1,p+8,0,8,0)!= -1 {return 34;}
    store64(p,5|(2<<32));
    if syscall(73,p,1,p+8,0,8,0)!= -1 {return 35;}
    store64(p,5|(1<<32));
    if syscall(73,p,2,p+8,0,8,0)!= -1 || syscall(73,p,1,0,0,8,0)!= -1
        || syscall(73,p,1,p+8,p,8,0)!= -1 || syscall(73,p,1,p+8,0,0,0)!= -1 {return 36;}
    store64(p+16,1000000000);
    if syscall(73,p,1,p+8,0,8,0)!= -1 {return 37;}
    store64(p+16,0);store64(p+8,-1);
    if syscall(73,p,1,p+8,0,8,0)!= -1 {return 38;}
    store64(p+8,1);
    if syscall(73,p,1,p+8,0,8,0)!=1 || load64(p)!=(5|(1<<32)|(1<<48)) {return 39;}
    if syscall(207,5,p,2,66,0,0)!=2 || (load64(p)&65535)!=0x6968
        || syscall(207,5,p,2,64,0,0)!=2 || syscall(206,5,"ok",2,0x4040,0,0)!=2 {return 40;}
    if syscall(210,5,1,0,0,0,0) || syscall(57,5,0,0,0,0,0)
        || syscall(25,5,3,0,0,0,0)!= -9 {return 41;}
    return 42;
}
fn valid(p,s,argv) {
    if load64(argv+32) || load8(load64(argv+16)) || load8(load64(argv+24)+4)!=97
        || load8(load64(argv+24)+5) || !load8(load64(argv)) {return 11;}
    if load8(s)!=65 || load8(s+1) || load8(s+2)!=66 || load8(s+3) {return 12;}
    store8(s+2,67);if load8(s+2)!=67 {return 13;}
    if alloc(0)!= -22 || alloc(-1)!= -22 || alloc(0x100000000)!= -22 {return 14;}
    if load64(p+9) || store8(p,0x102)!=0x102 || load8(p)!=2
        || store64(p+9,0x0102030405060708)!=load64(p+9) || load8(p+16)!=1 {return 15;}
    if recurse(150)!=150 || ffi_call(choose(1),1,2,3,4,5,6)!=91 || visits!=1
        || ffi_call_i32(choose(0),0,0,0,0,0,0)!= -2147483647
        || ffi_call_u32(choose(0),0,0,0,0,0,0)!=2147483649 {return 16;}
    if syscall(215,p,17,0,0,0,0) {return 17;}
    let q=alloc(65537);
    if q<=0 || p==q || load64(q+65529) || store64(q+65529,42)!=load64(q+65529) {return 18;}
    if syscall(113,1,q+1,0,0,0,0) || syscall(278,q,17,0,0,0,0)!=17
        || syscall(278,0,0,0,0,0,0) || syscall(113,0x100000001,-1,0,0,0,0)!= -1
        || syscall(278,-1,17,0x100000001,0,0,0)!= -1 {return 19;}
    if syscall(63,7,q+1,8,0,0,0)!=8 || load64(q+1)!=0x4847464544434241
        || syscall(64,8,q+1,8,0,0,0)!=8 || syscall(64,8,0,0,0,0,0)
        || syscall(63,7,0,0,0,0,0) {return 20;}
    if syscall(64,7,-1,1,0,0,0)!= -1 || syscall(63,8,-1,1,0,0,0)!= -1
        || syscall(64,0x100000008,-1,1,0,0,0)!= -1 || syscall(0x100000040,8,-1,1,0,0,0)!= -1 {return 21;}
    if syscall(56,-100,"/data",0,0,0,0)!= -1 || syscall(198,1,1,0,0,0,0)!= -1
        || syscall(203,5,q,8,0,0,0)!= -1 || syscall(172,0,0,0,0,0,0)!= -1
        || syscall(222,0,4096,3,34,-1,0)!= -1 || syscall(226,q,4096,1,0,0,0)!= -1 {return 22;}
    let result=socket_cases(q);
    if syscall(215,q,65537,0,0,0,0) {return 23;}
    return result;
}
fn main(argc,argv) {
    if argc!=4 {return 1;}
    if syscall(64,8,"!",1,0,0,0)!=1 {return 2;}
    let p=alloc(17);let s="A\0B";let t=load64(argv+8);
    if p<=0 || !t {return 3;}
    let op=load8(t);
    if op==48 {return valid(p,s,argv);}
    if op==65 {load8(p+17);}
    if op==66 {load64(p+10);}
    if op==67 {store8(p-1,0);}
    if op==68 {store64(p+10,1);}
    if op==69 {load8(0);}
    if op==70 {load8(-1);}
    if op==71 {load8(p+0xffffffffff);}
    if op==72 {load8(s+4);}
    if op==73 {store8(s+4,0);}
    if op==74 {load8(t+2);}
    if op==75 {load8(load64(argv+16)+1);}
    if op==76 {load64(argv+40);}
    if op==77 {store64(argv-8,0);}
    if op==78 {syscall(215,p,16,0,0,0,0);}
    if op==79 {syscall(215,p+1,16,0,0,0,0);}
    if op==80 {syscall(215,s,4,0,0,0,0);}
    if op==81 {syscall(215,argv,40,0,0,0,0);}
    if op==82 {syscall(215,p,17,0,0,0,0);syscall(215,p,17,0,0,0,0);}
    if op==83 {syscall(215,p,17,0,0,0,0);let q=alloc(17);store8(q+16,42);load8(p+16);}
    if op==84 {syscall(215,p,17,0,0,0,0);store64(p,0);}
    if op==85 {syscall(215,p,17,0,0,0,0);syscall(64,8,p,1,0,0,0);}
    if op==86 {syscall(63,7,p+14,4,0,0,0);}
    if op==87 {syscall(64,8,p,-1,0,0,0);}
    if op==88 {syscall(113,1,p+2,0,0,0,0);}
    if op==89 {syscall(278,p+1,17,0,0,0,0);}
    if op==90 {ffi_call(0,1,2,3,4,5,6);}
    if op==97 {ffi_call_i32(p,1,2,3,4,5,6);}
    if op==98 {ffi_call_u32(choose(1)+0x100000000,1,2,3,4,5,6);}
    if op==99 {recurse(65536);}
    if op==100 {syscall(206,5,p,18,0,0,0);}
    if op==101 {syscall(207,5,p+16,2,64,0,0);}
    if op==102 {syscall(73,p+10,1,p,0,8,0);}
    if op==103 {store64(p,5|(1<<32));syscall(73,p,1,p+2,0,8,0);}
    if op==104 {syscall(215,p,0x100000011,0,0,0,0);}
    if op==105 {syscall(215,t,2,0,0,0,0);}
    if op==106 {load64(alloc(65537)+65530);}
    return 4;
}
