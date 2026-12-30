// Loopback only. Let the OS assign ports so parallel runs do not collide.
import "../../lib/net.flex";

fn test_port(addr,text) {
    let port=load8(addr+2)*256+load8(addr+3);
    let p=text+5;store8(p,0);
    while port {
        p=p-1;store8(p,48+port%10);port=port/10;
    }
    return p;
}

fn test_read(fd,bytes,expected,deadline) {
    let at=0;
    while at<4 {
        let n=tcp_read(fd,bytes+at,4-at,deadline);
        if n<=0 {return 0;}
        at=at+n;
    }
    return net_equal(bytes,expected);
}

fn test_tcp(host,family) {
    let scratch=alloc(128);
    if scratch<0 {return 1;}
    let address=scratch+8;
    let bytes=scratch+48;
    let listener=tcp_listen(host,"0",4);
    if listener<0 {return 2;}
    store64(scratch,32);
    if syscall(51,listener,address,scratch,0,0,0) || load8(address)!=family {return 3;}
    let service=test_port(address,scratch+64);
    if !load8(service) {return 4;}
    if syscall(288,listener,0,0,0x80800,0,0)!= -11 {return 5;}
    let peer=tcp_connect(host,service,2000);
    if peer<0 {return 6;}
    let deadline=net_now()+2000;
    let client=tcp_accept(listener,deadline);
    if client<0 {return 7;}
    store64(scratch,32);
    if syscall(52,client,address,scratch,0,0,0) || load8(address)!=family {return 8;}
    if syscall(0,peer,bytes,4,0,0,0)!= -11 {return 9;}
    if !tcp_write(client,"pong",4,deadline) {return 10;}
    if !net_wait(peer,1,deadline) {return 11;}
    if !test_read(peer,bytes,"pong",deadline) {return 12;}
    if syscall(1,peer,"ping",4,0,0,0)!=4 {return 13;}
    if !test_read(client,bytes,"ping",deadline) {return 14;}
    if syscall(48,peer,1,0,0,0,0) || tcp_read(client,bytes,4,deadline) {return 15;}
    if tcp_close(client) || tcp_close(peer) || tcp_close(listener) {return 16;}
    if tcp_close(listener)!= -9 {return 17;}
    if syscall(11,scratch,128,0,0,0,0) {return 18;}
    return 0;
}

fn test_datagram() {
    let scratch=alloc(128);
    if scratch<0 {return 1;}
    let fd=syscall(41,2,0x80802,0,0,0,0);
    if fd<0 {return 2;}
    let address=scratch+8;
    let rows=scratch+32;
    let bytes=scratch+64;
    store64(address,0x0100007f00000002);
    if syscall(49,fd,address,16,0,0,0) {return 3;}
    store64(scratch,16);
    if syscall(51,fd,address,scratch,0,0,0) {return 4;}
    if syscall(72,fd,3,0,0,0,0)!=2050 {return 5;}
    if syscall(72,fd,4,0,0,0,0) || syscall(72,fd,3,0,0,0,0)!=2 {return 6;}
    store64(scratch,1);
    if syscall(16,fd,0x5421,scratch,0,0,0) || syscall(72,fd,3,0,0,0,0)!=2050 {return 7;}
    store64(rows,-1);store64(rows+8,fd|(1<<32));
    if syscall(7,rows,2,0,0,0,0)!=0 || (load64(rows)>>48) {return 8;}
    if syscall(44,fd,"udp",3,0x4040,address,16)!=3 {return 9;}
    if syscall(7,rows,2,1000,0,0,0)!=1 || !(load64(rows+8)&(1<<48)) {return 10;}
    if syscall(16,fd,0x541b,scratch,0,0,0) || load64(scratch)!=3 {return 11;}
    store64(scratch,16);
    if syscall(45,fd,bytes,8,64,address,scratch)!=3 || !net_equal(bytes,"udp") {return 12;}
    if syscall(44,fd,"abcde",5,0,address,16)!=5 || syscall(7,rows,2,1000,0,0,0)!=1 {return 13;}
    if syscall(45,fd,bytes,2,96,0,0)!=5 || !net_equal(bytes,"abp") {return 14;}
    if tcp_close(fd) {return 15;}
    if syscall(7,rows,2,1000,0,0,0)!=1 || !(load64(rows+8)&(32<<48)) {return 16;}
    if syscall(11,scratch,128,0,0,0,0) {return 17;}
    return 0;
}

fn main() {
    if !net_init() {return 1;}
    let result=test_tcp("127.0.0.1",2);
    if result {return 10+result;}
    result=test_tcp("::1",10);
    if result {return 30+result;}
    result=test_datagram();
    if result {return 50+result;}
    return 0;
}
