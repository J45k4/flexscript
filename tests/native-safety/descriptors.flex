// Deliberately use the same code for read and write fixtures. The inherited
// file is open read/write. Only the grant determines what reaches Linux.
fn main(argc,argv) {
    if argc!=3 {return 1;}
    let p=load64(argv+16);let fd=0;
    while load8(p) {fd=fd*10+load8(p)-48;p=p+1;}
    let buf=alloc(8);if buf<=0 {return 2;}
    let writing=load8(load64(argv+8))==119;
    if syscall(!writing,fd,buf,1,0,0,0)!= -1 || syscall(writing,fd+1,-1,1,0,0,0)!= -1 {return 3;}
    if syscall(writing,fd+0x100000000,-1,1,0,0,0)!= -1
        || syscall(0x100000000+writing,fd,-1,1,0,0,0)!= -1
        || syscall(0x40000000+writing,fd,-1,1,0,0,0)!= -1 {return 4;}
    if syscall(2,"/",0,0,0,0,0)!= -1 || syscall(3,fd,0,0,0,0,0)!= -1
        || syscall(44,fd,buf,0,0,0,0)!= -1 {return 5;}
    if writing {store64(buf,0x4847464544434241);}
    if syscall(writing,fd,buf,8,0,0,0)!=8 || load64(buf)!=0x4847464544434241 {return 6;}
    return syscall(11,buf,8,0,0,0,0);
}
