// Shared by the two result-comparison guests. Each input and output
// buffer has one spare byte so a longer file fails the length check.
import "guest.flex";

fn decimal(p,n) {
    if n>=10 {p=decimal(p,n/10);}
    store8(p,48+n%10);store8(p+1,0);return p+1;
}
fn read_vector(name,p,n) {
    let fd=syscall(56,-100,name,0,0,0,0);
    if fd<0 || syscall(63,fd,p,n+1,0,0,0)!=n || syscall(57,fd,0,0,0,0,0) {return stop(name);}
    return 0;
}
// args has room for argv[0], four arguments, a null terminator, an
// empty environment at offset 48 and the wait status at offset 56.
fn check(path,expected,actual,args,status,n) {
    if n<0 || n>4096 || status<0 || status>255 {return stop("bad comparison");}
    let fd=syscall(56,-100,"/actual",578,384,0,0);
    if fd<3 {return stop("capture file");}
    store64(args,path);store64(args+48,0);store64(args+56,0);
    let child=syscall(220,17,0,0,0,0,0);
    if child<0 {return stop("clone");}
    if !child {
        if syscall(24,fd,1,0,0,0,0)==1 {
            syscall(57,fd,0,0,0,0,0);
            syscall(221,path,args,args+48,0,0,0);
        }
        syscall(93,99,0,0,0,0,0);
    }
    if syscall(260,child,args+56,0,0,0,0)!=child || load64(args+56)!=(status<<8) {
        show("wait status ");number(load64(args+56));show(" ");return stop(path);
    }
    if syscall(62,fd,0,0,0,0,0) || syscall(63,fd,actual,n+1,0,0,0)!=n
        || syscall(57,fd,0,0,0,0,0) {return stop(path);}
    let i=0;
    while i<n {
        if load8(actual+i)!=load8(expected+i) {return stop(path);}
        i=i+1;
    }
    return 0;
}
