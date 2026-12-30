// The Windows resolver hands back owned, Linux-layout address records.
// Exercise the syscall boundary using only localhost and literal loopback.
import "../../lib/net.flex";

fn test_dns_lookup(name,expected,rows) {
    let host=alloc(32);
    if host<0 {return 1;}
    net_copy(host,name,net_length(name));
    let token=syscall(0x46534e01,host,0xfedc,0,0,0,0);
    if token<=0 {return 2;}
    // Both immediate cancellation and freeing the name must be safe while
    // the worker is inside Winsock.
    syscall(11,host,32,0,0,0,0);
    let count=0;let end=net_now()+3000;
    while !count && net_now()<end {
        count=syscall(0x46534e02,token,rows,0,0,0,0);
        if !count {syscall(24,0,0,0,0,0,0);}
    }
    if syscall(0x46534e03,token,0,0,0,0,0) {return 3;}
    if count<1 || count>16 {return 4;}
    let i=0;
    while i<count {
        let row=rows+i*32;
        if load8(row+1) || load8(row+2)!=0xfe || load8(row+3)!=0xdc {return 5;}
        if load8(row)!=2 && load8(row)!=10 {return 6;}
        if expected && load8(row)!=expected {return 7;}
        if expected==2 && (load64(row+4)&0xffffffff)!=0x0100007f {return 8;}
        if expected==10 && (load64(row+8) || load64(row+16)!=0x0100000000000000) {return 9;}
        i=i+1;
    }
    return 0;
}

fn main() {
    let rows=alloc(512);
    if rows<0 {return 1;}
    if syscall(0x46534e01,"",80,0,0,0,0) || syscall(0x46534e01,"localhost",65536,0,0,0,0) {return 2;}
    let i=0;
    while i<16 {
        let pending=syscall(0x46534e01,"localhost",80,0,0,0,0);
        if pending<=0 || syscall(0x46534e03,pending,0,0,0,0,0) {return 3;}
        i=i+1;
    }
    let result=test_dns_lookup("localhost",0,rows);
    if result {return 10+result;}
    result=test_dns_lookup("127.0.0.1",2,rows);
    if result {return 20+result;}
    result=test_dns_lookup("::1",10,rows);
    if result {return 30+result;}
    return syscall(11,rows,512,0,0,0,0);
}
