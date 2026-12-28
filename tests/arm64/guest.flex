// Shared by the raw init programs in the offline ARM64 Linux tests.
import "auxiliary.flex";

fn finish() {return syscall(142,0xfee1dead,0x28121969,0x4321fedc,0,0,0);}
fn show(s) {
    let n=0;while load8(s+n) {n=n+1;}
    return syscall(64,1,s,n,0,0,0);
}
fn number(n) {
    if n<0 {show("-");n= -n;}
    if n>=10 {number(n/10);}
    let digit="0";store8(digit,48+n%10);
    return syscall(64,1,digit,1,0,0,0);
}
fn stop(why) {
    show("ARM64 GUEST FAILURE ");show(why);show("\n");
    finish();
    syscall(93,1,0,0,0,0,0);return -1;
}
fn guest_pages(argc,argv) {
    // These fixtures create files at the root of their private initramfs.
    if syscall(172,0,0,0,0,0,0)!=1 {syscall(93,100,0,0,0,0,0);}
    let n=pie_aux(argc,argv,6); // AT_PAGESZ
    if n!=4096 && n!=16384 && n!=65536 {return stop("unexpected kernel page size");}
    show("ARM64 PAGE SIZE ");number(n);show("\n");
    return n;
}
