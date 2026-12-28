// RFC 1928, no authentication, CONNECT only. The caller reads exactly the
// outstanding prefix. A pipelined first data packet stays in the socket.
import "forward.flex";

// Total bytes needed for the next decision, or a negative SOCKS reply.
// The largest greeting is 257 bytes, the largest request 262 bytes.
fn stu_need(greeting,p,n) {
    if greeting {
        if n<2 {return 2;}
        if load8(p)!=5 || !load8(p+1) {return -255;}
        return 2+load8(p+1);
    }
    if n<4 {return 4;}
    if load8(p)!=5 || load8(p+2)!=0 {return -1;}
    if load8(p+1)!=1 {return -7;}
    let kind=load8(p+3);
    if kind==1 {return 10;}
    if kind==4 {return 22;}
    if kind!=3 {return -8;}
    if n<5 {return 5;}
    if !load8(p+4) {return -8;}
    return 7+load8(p+4);
}
// A successful selection identifies an actual offered NO AUTH method.
requires n>=2 && n<=257 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>=2 && result<n && load8(p+result)==0);
fn stu_no_auth(p,n) {
    let i=2;
    invariant i>=2 && i<=n;
    decreases n-i;
    while i<n {
        if !load8(p+i) {return i;}
        i=i+1;
    }
    return 0;
}

// The direct-tcpip request uses an unbracketed host. Compress the first
// longest run of at least two zero groups in a binary IPv6 address.
fn stu_group(p,v) {
    let n=0;
    if v>=4096 {store8(p,cr_hex_digit(v>>12));n=1;}
    if v>=256 {store8(p+n,cr_hex_digit((v>>8)&15));n=n+1;}
    if v>=16 {store8(p+n,cr_hex_digit((v>>4)&15));n=n+1;}
    store8(p+n,cr_hex_digit(v&15));
    return n+1;
}
fn stu_ipv6(addr,out) {
    let gap=-1;let longest=1;let run=0;let i=0;
    while i<8 {
        if snd_u16(addr+2*i) {run=0;}
        else {
            run=run+1;
            if run>longest {longest=run;gap=i+1-run;}
        }
        i=i+1;
    }
    let n=0;i=0;
    while i<8 {
        if i==gap {
            store8(out+n,58);store8(out+n+1,58);
            n=n+2;i=i+longest;
        }else {
            if n && load8(out+n-1)!=58 {store8(out+n,58);n=n+1;}
            n=n+stu_group(out+n,snd_u16(addr+2*i));i=i+1;
        }
    }
    store8(out+n,0);
    return n;
}

// Decode only a complete request. Domain names are validated locally but
// resolved by the SSH peer. Never truncate at a client-supplied NUL.
fn stu_target(p,n,out) {
    if n<8 || n>262 || stu_need(0,p,n)!=n {return 0;}
    let port=snd_u16(p+n-2);
    if !port {return 0;}
    let kind=load8(p+3);
    if kind==1 {sfr_origin(p,out);}
    else if kind==4 {stu_ipv6(p+4,out);}
    else {
        let size=n-7;
        if snd_hostname(p+5,size)<0 && !snd_numeric(p+5,size,port,out) {return 0;}
        cr_copy(out,p+5,size);store8(out+size,0);
    }
    return port;
}

// direct-tcpip does not report the outgoing socket's bound address.
// Use an unspecified IPv4 address and port for BND.ADDR and BND.PORT.
fn stu_reply(p,greeting,code) {
    store8(p,5);store8(p+1,code);
    if greeting {return 2;}
    store64(p+2,256);
    return 10;
}
