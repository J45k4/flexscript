// Native AArch64 PID 1 for the diskless SSH test VM. Only this fixture uses
// AArch64 syscall numbers directly. All SSH peers go through the builder.
import "../arm64/guest.flex";

fn ag_run(path,w) {
    store64(w,path);store64(w+8,0);
    let pid=syscall(220,17,0,0,0,0,0);
    if pid<0 {return stop("fork test");}
    if !pid {
        syscall(221,path,w,w+8,0,0,0);
        syscall(93,127,0,0,0,0,0);return 1;
    }
    store64(w,0);
    if syscall(260,pid,w,0,0,0,0)!=pid || load64(w) {
        show(path);show(" exit ");number(load64(w)>>8);show(" signal ");number(load64(w)&127);show("\n");
        return stop(path);
    }
    return 0;
}
fn main(argc,argv) {
    guest_pages(argc,argv);
    if syscall(40,"proc","/proc","proc",14,0,0) {return stop("mount private procfs");}
    let fd=syscall(198,2,1,0,0,0,0);
    let w=alloc(64);if fd<3 || w<1 {return stop("IPv4 socket");}
    store64(w,0x6f6c); // lo
    if syscall(29,fd,0x8913,w,0,0,0) {return stop("read loopback flags");}
    store8(w+16,load8(w+16)|1);
    if syscall(29,fd,0x8914,w,0,0,0) || syscall(57,fd,0,0,0,0,0) {return stop("bring up loopback");}
    ag_run("/probe",w);ag_run("/network",w);
    show("ARM64 SSH PASS\n");finish();return 0;
}
