// PID 1 for the disposable, networkless Linux guest. Keep the launcher raw
// so it can create an isolated socket pair and examine each child's status.
import "guest.flex";
global runs=0;

fn place(fd,dst) {
    if fd==dst {return 0;}
    if fd<0 || syscall(24,fd,dst,0,0,0,0)!=dst || syscall(57,fd,0,0,0,0,0) {stop("descriptor setup");}
    return 0;
}
// Install the exact bytes extracted from a checked ELF in a separate raw
// child. This exercises the kernel decision independently of the wrappers.
fn probe() {
    let table=alloc(12288);let prog=alloc(16);let p=alloc(32);
    let fd=syscall(56,-100,"/filter",0,0,0,0);
    let n=syscall(63,fd,table,12288,0,0,0);
    if n!=1086*8 || syscall(57,fd,0,0,0,0,0) {return 51;}
    store64(prog,n/8);store64(prog+8,table);
    if syscall(167,38,1,0,0,0,0) || syscall(277,1,0,prog,0,0,0) {return 52;}
    if syscall(172,0,0,0,0,0,0)!= -1 || syscall(56,-100,"/data",0,0,0,0)!= -1
        || syscall(198,1,1,0,0,0,0)!= -1 || syscall(226,p,4096,1,0,0,0)!= -1 {return 53;}
    if syscall(64,7,p,0,0,0,0)!= -1 || syscall(63,8,p,0,0,0,0)!= -1
        || syscall(64,0x100000008,p,0,0,0,0)!= -1 || syscall(64,8,p,0,0,0,0) {return 54;}
    if syscall(73,p,2,p+8,0,8,0)!= -1 || syscall(73,p,1,p+8,0,0,0)!= -1
        || syscall(73,p,1,p+8,p,8,0)!= -1 || syscall(25,5,0,3,0,0,0)!= -1
        || syscall(206,5,p,1,0,p,16)!= -1 || syscall(207,5,p,1,0x100000040,0,0)!= -1 {return 55;}
    if syscall(113,1,p,0,0,0,0) || syscall(278,p,32,0,0,0,0)!=32
        || syscall(113,0x100000001,p,0,0,0,0)!= -1 || syscall(278,p,1,2,0,0,0)!= -1 {return 56;}
    let q=alloc(32);
    if q<=0 || syscall(215,q,32,0,0,0,0) {return 57;}
    return 42;
}
fn run_case(path,key,expected,entered,short_args) {
    let p=alloc(128);
    store64(p,path);store64(p+8,p+80);store64(p+16,"");store64(p+24,"alpha");
    if short_args {store64(p+16,0);}
    store8(p+80,key);store64(p+40,"PRIVATE=outside");
    syscall(62,7,0,0,0,0,0);syscall(62,8,0,0,0,0,0);
    if syscall(64,8,"?",1,0,0,0)!=1 || syscall(62,8,0,0,0,0,0) {stop("marker setup");}
    let child=syscall(220,17,0,0,0,0,0); // clone(SIGCHLD)
    if child<0 {stop("clone");}
    if !child {
        if key==49 {syscall(93,probe(),0,0,0,0,0);}
        if key==50 {
            store64(p+88,16777216);store64(p+96,16777216);
            if syscall(261,0,9,p+88,0,0,0) {syscall(93,97,0,0,0,0,0);}
        }
        syscall(221,path,p,p+40,0,0,0);
        syscall(93,99,0,0,0,0,0);
    }
    if syscall(260,child,p+64,0,0,0,0)!=child {stop("wait4");}
    let status=load64(p+64);
    syscall(62,8,0,0,0,0,0);
    let marker=63;if entered {marker=33;} // '?' before entry, '!' once main runs
    let matched=status==expected<<8;
    if expected<0 {matched=(status&127)== -expected;} // ignore the core dump flag
    if syscall(63,8,p+88,1,0,0,0)!=1 || load8(p+88)!=marker || !matched {
        show("case ");show(path);show(" ");show(p+80);show(" exit ");number(status>>8);
        show(" signal ");number(status&127);show(" marker ");number(load8(p+88));show("\n");
        stop("child status");
    }
    runs=runs+1;
    return syscall(215,p,128,0,0,0,0);
}
fn run(path,key,expected,entered) {return run_case(path,key,expected,entered,0);}
fn exercise_layout() {
    // The control takes the same startup path and writes to ordinary data.
    run_case("/pie",120,42,0,1);
    run_case("/pie",104,-11,0,1); // ELF metadata
    run_case("/pie",116,-11,0,1); // executable code
    run_case("/pie",103,-11,0,1); // first byte of the sealed region
    run_case("/pie",122,-11,0,1); // last byte of the sealed region
    run_case("/pie",99,127,0,1);  // changed saved stack guard
    return 0;
}
fn exercise(path) {
    let p=alloc(32);
    if syscall(199,1,1,0,p,0,0) {stop("socketpair");}
    place(load64(p)&0xffffffff,5);
    let peer=load64(p)>>32;
    if syscall(64,peer,"hi",2,0,0,0)!=2 {stop("socket write");}
    run(path,48,42,1);
    if syscall(207,peer,p,2,64,0,0)!=2 || (load64(p)&65535)!=0x6b6f {stop("socket reply");}
    if syscall(63,8,p,8,0,0,0)!=8 || load64(p)!=0x4847464544434241 {stop("file contents");}
    let cases="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij";let i=0;
    while load8(cases+i) {
        run(path,load8(cases+i),127,1);
        i=i+1;
    }
    syscall(57,5,0,0,0,0,0);syscall(57,peer,0,0,0,0,0);
    return 0;
}
fn main(argc,argv) {
    guest_pages(argc,argv);
    place(syscall(56,-100,"/data",0,0,0,0),7);
    place(syscall(56,-100,"/marker",578,384,0,0),8);
    exercise_layout();
    exercise("/app");
    exercise("/full");
    run("/probe",49,42,0);
    run("/none",48,42,0);
    run("/app",50,127,0);
    run("/priv",48,127,0);
    run("/seal",48,127,0);
    run("/frame",48,127,1);
    run("/parent",48,127,1);
    run("/return",48,127,1);
    if runs!=88 {stop("test count");}
    show("ARM64 CHECKED PASS ");number(runs);show("\n");
    finish();
    return 0;
}
