// One binary exercises valid paths and independent fatal paths. The marker
// distinguishes a rejected operation from a failed exec or failed startup.
import "../../lib/bytes.flex";

global visits=0;
lowering state "lowering.active" "native-x86_64";
lowering machine "machine.call1" "native-x86_64";
lowering threads "linux.thread.available" "native-x86_64";
fn state() {return 0;}
fn machine(f,arg) {return 73;}
fn threads() {return 0;}
fn first(a,b,c,d,e,f) {
    visits=visits+1;
    return a+2*b+3*c+4*d+5*e+6*f;
}
fn second(a,b,c,d,e,f) {
    visits=visits+1;
    return 0xabcdef0180000001;
}
fn choose(which) {
    if which {return native_callback(first);}
    return native_callback(second);
}
fn depth(n) {
    if !n {return 0;}
    return depth(n-1)+1;
}
fn indexed(p,i) {return load64(p+(i<<3));}
fn nested(p,v) {
    return store64(p+1,load8(p)+v*load64(p+9)) + load8(p)*(load64(p+1)+v);
}
fn registers(p,s) {
    let a=1;let b=2;let c=3;let d=4;let e=5;let f=6;let g=7;let h=8;
    let i=0;
    while i<32 {
        store8(p+i,i+1);
        a=a+load8(p+i);b=b+load8(p+i);c=c+load8(p+i);d=d+load8(p+i);
        let q=alloc(1);
        if q<=0 || syscall(11,q,1,0,0,0,0)!=0 {return 0;}
        e=e+load8(p+i);f=f+load8(p+i);g=g+load8(p+i);h=h+load8(p+i);
        i=i+1;
    }
    return a+b+c+d+e+f+g+h==36+8*528 && load8(s)==65;
}
fn good(p,s,argv) {
    if s==0 || load8(s+1)!=0 || load8(s+2)!=66 || load8(s+3)!=0 {return 1;}
    store8(s+2,67);if load8(s+2)!=67 {return 2;}
    if load64(argv+16)!=0 || !load8(load64(argv)) {return 3;}
    if alloc(0)!= -22 || alloc(-1)!= -22 || alloc(0x100000000)!= -22 {return 4;}
    if store8(p,0x102)!=0x102 || load8(p)!=2 || store64(p+9,4)!=4 || nested(p,3)!=48 {return 5;}
    if state() || threads() || machine(0,0)!=73 {return 6;}
    if bytes_fill(p,3,17)!=p || bytes_copy(p+1,s,4)!=p+1 || bytes_load32(p+1)!=0x00430041 {return 7;}
    if bytes_store32(p+13,0x12345678)!=0x12345678 || bytes_load32(p+13)!=0x12345678 {return 8;}
    if depth(128)!=128 {return 9;}
    let t=choose(1);
    if ffi_call(t,1,2,3,4,5,6)!=91 || ffi_call_i32(choose(0),0,0,0,0,0,0)!= -2147483647
        || ffi_call_u32(choose(0),0,0,0,0,0,0)!=2147483649 || visits!=3 {return 10;}
    if syscall(11,p,17,0,0,0,0) {return 11;}
    let q=alloc(32);
    if q<=0 || q==p || !registers(q,s) {return 12;}
    if syscall(228,1,q+16,0,0,0,0)!=0 || load64(q+16)<0 {return 13;}
    if syscall(318,q+1,31,0,0,0,0)!=31 || syscall(318,0,0,0,0,0,0)!=0 {return 14;}
    if syscall(0,0,q+28,4,0,0,0)!=4 || bytes_load32(q+28)!=0x44434241 {return 15;}
    if syscall(1,1,0,0,0,0,0)!=0 || syscall(1,1,q+28,4,0,0,0)!=4 {return 16;}
    if syscall(11,q,32,0,0,0,0)!=0 {return 17;}
    if syscall(228,0x100000001,-1,0,0,0,0)!= -1 || syscall(318,-1,1,0x100000000,0,0,0)!= -1 {return 18;}
    let edge=alloc(4097);
    if edge<=0 || load64(edge+4089)!=0 || store64(edge+4089,0x0123456789abcdef)!=load64(edge+4089)
        || load8(edge+4096)!=1 || syscall(11,edge,4097,0,0,0,0)!=0 {return 19;}
    if syscall(0,0,0,0,0,0,0) || syscall(1,1,0,0,0,0,0) {return 20;}
    return 42;
}
fn main(argc,argv) {
    if argc!=2 {return 21;}
    let p=alloc(17);let s="A\0B";let t=load64(argv+8);
    if p<=0 || !t {return 22;}
    let op=load8(t);
    if syscall(1,1,"ready\n",6,0,0,0)!=6 {return 23;}
    if op==48 {return good(p,s,argv);}
    if op==65 {load8(p+17);}
    if op==66 {load64(p+10);}
    if op==67 {store8(p-1,0);}
    if op==68 {store64(p+10,1);}
    if op==69 {indexed(p,2);}
    if op==70 {bytes_copy(p+16,s,2);}
    if op==71 {bytes_fill(p,0,18);}
    if op==72 {bytes_load32(p+14);}
    if op==73 {bytes_store32(p+14,4);}
    if op==74 {load8(s+4);}
    if op==75 {store8(s+4,0);}
    if op==76 {load8(t+2);}
    if op==77 {load64(argv+24);}
    if op==78 {store64(argv-8,0);}
    if op==79 {load8(0);}
    if op==80 {load8(-1);}
    if op==81 {load8(p+0x100000000);}
    if op==82 {syscall(11,p,16,0,0,0,0);}
    if op==83 {syscall(11,p+1,16,0,0,0,0);}
    if op==84 {syscall(11,p,18,0,0,0,0);}
    if op==85 {syscall(11,s,4,0,0,0,0);}
    if op==86 {syscall(11,argv,24,0,0,0,0);}
    if op==87 {syscall(11,p,17,0,0,0,0);syscall(11,p,17,0,0,0,0);}
    if op==88 {syscall(11,p,17,0,0,0,0);let q=alloc(17);store8(q,42);load8(p);}
    if op==89 {syscall(11,p,17,0,0,0,0);store64(p,0);}
    if op==90 {syscall(11,p,17,0,0,0,0);syscall(1,1,p,1,0,0,0);}
    if op==97 {syscall(0,0,p+14,4,0,0,0);}
    if op==98 {syscall(1,1,p,18,0,0,0);}
    if op==99 {syscall(318,p+1,17,0,0,0,0);}
    if op==100 {syscall(228,1,p+2,0,0,0,0);}
    if op==101 {syscall(1,1,p,-1,0,0,0);}
    if op==102 {ffi_call(0,1,2,3,4,5,6);}
    if op==103 {ffi_call_i32(p,1,2,3,4,5,6);}
    if op==104 {ffi_call_u32(choose(1)+0x100000000,1,2,3,4,5,6);}
    if op==105 {depth(65536);}
    if op==106 {load64(alloc(7));}
    if op==107 {store8(alloc(1)+1,17);}
    if op==108 {syscall(11,t,2,0,0,0,0);}
    if op==109 {syscall(11,p,0,0,0,0,0);}
    if op==110 {syscall(11,p,0x100000011,0,0,0,0);}
    if op==111 {load64(s);}
    if op==112 {store64(choose(1),0);}
    if op==113 {load64(alloc(4097)+4090);}
    if op==114 {store64(alloc(4097)+4090,1);}
    if op==115 {syscall(318,p,0x7fffffffffffffff,0,0,0,0);}
    if op==116 {syscall(0,0,p,0x8000000000000000,0,0,0);}
    if op==117 {load8(p+0xffffffffff);}
    if op==118 {syscall(11,p,17,0,0,0,0);let q=alloc(17);store8(q+16,42);load8(p+16);}
    return 24;
}
