// Run with QEMU user mode or inside the Linux test guest. Every protection
// check runs in a new disposable process.
import "auxiliary.flex";
global pie_state=0x10000010;

fn pie_literal() {return "A\0B";}
fn pie_add(n) {pie_state=pie_state+n;return pie_state;}
fn pie_maps(report,argv) {
    let fd=syscall(56,-100,"/proc/self/maps",0,0,0,0);
    if fd== -2 || fd== -13 || fd== -1 {return 75;}
    if fd<0 {return 95;}
    store64(report+56,argv);store64(report+64,report);
    if syscall(64,1,report,72,0,0,0)!=72 {return 96;}
    let n=syscall(63,fd,report,4096,0,0,0);
    while n>0 {
        if syscall(64,1,report,n,0,0,0)!=n {return 97;}
        n=syscall(63,fd,report,4096,0,0,0);
    }
    return n!=0 || syscall(57,fd,0,0,0,0,0);
}

fn main(argc,argv) {
    if argc!=2 {return 80;}
    let mode=load8(load64(argv+8));
    let ph=pie_aux(argc,argv,3);
    if ph<=64 || pie_aux(argc,argv,4)!=56 || pie_aux(argc,argv,5)!=4 {return 81;}
    let base=ph-64;
    let rw=ph+2*56;
    let data=base+load64(rw+16);
    let guard=data+load64(rw+40)-65536;
    let word=load64(guard);
    if !word || load64(argv-32)!=word {return 82;}
    // At main entry argv is the initial SP plus eight. The saved frame
    // record takes 16 bytes, followed by the canary immediately below it.
    if mode==99 {store64(argv-32,0);return 83;} // corrupt main's saved guard
    if mode==104 {store8(base,0);return 84;}
    if mode==116 {store8(base+load64(ph+56+16),0);return 85;}
    if mode==103 {store8(guard,0);return 86;}
    if mode==122 {store8(guard+65535,0);return 87;}
    if mode!=114 && mode!=109 && mode!=120 {return 88;}
    // The old fixed address is now just an integer. Other globals, literals
    // and ordinary writable pages must survive sealing the last RW page.
    if pie_state!=0x10000010 || pie_add(7)!=0x10000017 || pie_state!=0x10000017 {return 89;}
    let first=pie_literal();let second="A\0B";
    if first==second || load8(first+1) || load8(first+2)!=66 {return 90;}
    store8(first,67);store8(second+2,68);
    if pie_literal()!=first || load8(pie_literal())!=67 || load8(second)!=65 || load8(first+2)!=66 {return 91;}
    store8(data,41);store8(argv,42);
    if load8(data)!=41 || load8(argv)!=42 {return 92;}
    if mode==120 {return 42;} // Full-system guest, no binary console output.
    let report=alloc(4096);
    if report<=0 {return 93;}
    store64(report,ph);store64(report+8,pie_aux(argc,argv,7)); // AT_BASE
    store64(report+16,pie_aux(argc,argv,9)); // AT_ENTRY
    store64(report+24,first);store64(report+32,second);
    store64(report+40,guard);store64(report+48,word);
    if mode==109 {return pie_maps(report,argv);}
    if syscall(64,1,report,56,0,0,0)!=56 {return 94;}
    return 0;
}
