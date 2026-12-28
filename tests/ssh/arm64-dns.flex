// Test-only, one-question loopback resolver in the guest. Deliberately send
// an unrelated UDP transaction, then signal truncation and require a TCP
// retry of the original question before answering with a compressed A RR.
import "ssh/net.flex";

fn ag_question(q,n,w) {
    if n<12 || n>512 {return 0;}
    let size=snd_query(w,"peer.test",9,1,snd_u16(q));
    return n==size && crypto_equal(q,w,n);
}
fn ag_resolver(udp,tcp,p) {
    let q=p+2;let w=p+544;let addr=p+832;let len=addr+32;let clock=len+8;
    let end=sn_deadline(sn_now(),10000);
    if !sn_wait(udp,1,end) {return 1;}
    store64(len,32);
    let n=syscall(45,udp,q,512,96,addr,len);
    if load64(len)!=16 || cr_load32be(addr+4)!=0x7f000001 || !ag_question(q,n,w) {return 2;}
    snd_put16(q+2,0x8380);
    store8(q,load8(q)^1);
    if syscall(44,udp,q,n,0x4040,addr,16)!=n {return 3;}
    store8(q,load8(q)^1);
    if syscall(44,udp,q,n,0x4040,addr,16)!=n {return 4;}
    let fd=ssh_tcp_accept(tcp,5000);
    if fd<0 || !sn_exact(fd,p,2,end,clock) || snd_u16(p)!=n
       || !sn_exact(fd,q,n,end,clock) || !crypto_equal(q,w,n) {return 5;}
    snd_put16(p,n+16);snd_put16(q+2,0x8180);snd_put16(q+6,1);
    let rr=q+n;
    snd_put16(rr,0xc00c);snd_put16(rr+2,1);snd_put16(rr+4,1);
    cr_store32be(rr+6,60);snd_put16(rr+10,4);cr_store32be(rr+12,0x7f000001);
    if !sn_write(fd,p,1,end) || !sn_write(fd,p+1,n+17,end) {return 6;}
    return sn_close(fd);
}
fn ag_lookup(port,p) {
    let tcp=ssh_tcp_listen(53,1);
    let udp=syscall(41,2,0x80802,0,0,0,0);
    sn_loopback(p,53);
    if tcp<0 || udp<0 || syscall(49,udp,p,16,0,0,0) {return -1;}
    let pid=syscall(57,0,0,0,0,0,0);
    if !pid {syscall(60,ag_resolver(udp,tcp,p),0,0,0,0,0);return -1;}
    sn_close(tcp);sn_close(udp);
    if pid<0 {return -1;}
    let fd=ssh_tcp_connect("peer.test",port,10000);
    if !ag_wait(pid,0,p) {return -1;}
    return fd;
}
