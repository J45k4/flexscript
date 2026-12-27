import "../net.flex";

fn sn_test_ip(s,row) {return snd_numeric(s,snd_len(s),0x1234,row);}
fn sn_test_addresses(row) {
    if !sn_test_ip("0.12.255.3",row) || load8(row)!=2 || snd_u16(row+2)!=0x1234
        || cr_load32be(row+4)!=0x000cff03 || load64(row+8) {return 2;}
    if sn_test_ip("01.2.3.4",row) || sn_test_ip("1.2.3.256",row)
        || sn_test_ip("1.2.3.4.",row) || sn_test_ip("1..2.3.4",row)
        || sn_test_ip("127.1",row) || sn_test_ip("1.222..4",row) {return 3;}
    if !sn_test_ip("::",row) || load8(row)!=10 || snd_u16(row+2)!=0x1234
        || load64(row+8) || load64(row+16) || load64(row+24) {return 4;}
    if !sn_test_ip("2001:DB8::a:1",row) || cr_load64be(row+8)!=0x20010db800000000
        || cr_load64be(row+16)!=0xa0001 {return 5;}
    if !sn_test_ip("::ffff:127.0.0.1",row) || load64(row+8)
        || cr_load64be(row+16)!=0xffff7f000001 {return 6;}
    if !sn_test_ip("1:2:3:4:5:6:7:8",row) || cr_load64be(row+8)!=0x0001000200030004
        || cr_load64be(row+16)!=0x0005000600070008 {return 7;}
    if !sn_test_ip("1:2:3:4:5:6:255.255.255.255",row) || !sn_test_ip("a:b::",row)
        || sn_test_ip("1:2:3:4:5:6:7:8::",row) || sn_test_ip("1:2:3:4:5:6:7:8:9",row)
        || sn_test_ip("1:2:3:4:5:6:7",row) || sn_test_ip("::1::2",row)
        || sn_test_ip("::1:",row) || sn_test_ip("::abcde",row) || sn_test_ip("::x",row)
        || sn_test_ip(":::1",row) || sn_test_ip("::1.2.3.4:5",row)
        || sn_test_ip("1:2:3:4:5:6::1.2.3.4",row) || sn_test_ip("::01.2.3.4",row) {return 8;}
    return 0;
}
fn sn_test_config(p) {
    if snd_hostname("a-b.123.",8)!=7 || snd_hostname("3com",4)!=4 || snd_hostname("a..b",4)>=0
        || snd_hostname("a-.",3)>=0 || snd_hostname("a.-b",4)>=0 || snd_hostname("1.2.3",5)>=0
        || snd_hostname("x ",2)>=0 || snd_hostname(".",1)>=0 || snd_hostname("a..",3)>=0 {return 9;}
    cr_fill(p,97,255);
    if snd_len(p)!= -1 || snd_hostname(p,64)!= -1 || snd_hostname(p,63)!=63 {return 10;}
    store8(p+63,46);store8(p+127,46);store8(p+191,46);store8(p+253,46);store8(p+254,0);
    if snd_len(p)!=254 || snd_hostname(p,254)!=253 || snd_query(p+256,p,253,28,65535)!=271 {return 11;}
    store8(p+253,97);if snd_hostname(p,254)!= -1 {return 12;}
    let hosts="  # host\n127.0.0.3 host2 # host\n127.0.0.1\tother\tHOST. #comment\r\n::1 host\n127.0.0.1 host\nbad host";
    if snd_config(hosts,snd_len(hosts),"Host",4,22,p)!=2 || load8(p)!=2 || snd_u16(p+2)!=22
        || cr_load32be(p+4)!=0x7f000001 || load8(p+32)!=10 || load8(p+55)!=1 {return 13;}
    let conf="search host\nnameserver bad\n nameserver ::1 \r\nnameserver 127.0.0.1; comment\nnameserver ::1\nnameserver 127.0.0.2\nnameserver 127.0.0.3";
    if snd_config(conf,snd_len(conf),0,0,53,p)!=3 || load8(p)!=10 || load8(p+23)!=1
        || load8(p+32)!=2 || snd_u16(p+34)!=53 || cr_load32be(p+68)!=0x7f000002 {return 14;}
    return 0;
}
fn sn_test_name_limits(p) {
    let marks=p+4096;let out=p+8192;
    cr_fill(marks,0,4096);store8(out+256,170);
    // Four labels with 63, 63, 63 and 61 data bytes fill a 255-byte name.
    cr_fill(p+12,97,256);
    store8(p+12,63);store8(p+76,63);store8(p+140,63);store8(p+204,61);store8(p+266,0);
    if snd_name(p,267,12,out,marks)!=267 || load8(out)!=255 || load8(out+255)!=0
        || load8(out+256)!=170 {return 44;}
    store8(p+204,62);store8(p+266,97);store8(p+267,0);
    if snd_name(p,268,12,out,marks)!= -1 || load8(out+256)!=170 {return 45;}
    // Every new pointer targets the immediately preceding encoded name.
    cr_fill(marks,0,4096);store8(p+12,0);
    if snd_name(p,13,12,out,marks)!=13 {return 46;}
    let previous=12;let cursor=13;let hops=0;
    while hops<16 {
        snd_put16(p+cursor,0xc000+previous);
        if snd_name(p,cursor+2,cursor,out,marks)!=cursor+2 || load8(out)!=1 || load8(out+1) {return 47;}
        previous=cursor;cursor=cursor+2;hops=hops+1;
    }
    snd_put16(p+cursor,0xc000+previous);
    if snd_name(p,cursor+2,cursor,out,marks)!= -1 {return 48;}
    return 0;
}
fn sn_test_reply(q) {
    let buf=q+280;let rows=q+4376;let scratch=rows+512;
    let qn=snd_query(q,"AbC.example",11,1,0x1234);
    if qn!=29 || snd_u16(q)!=0x1234 || snd_u16(q+2)!=256 || snd_u16(q+4)!=1
        || load8(q+12)!=3 || !crypto_equal(q+13,"abc",3) || load8(q+16)!=7
        || !crypto_equal(q+17,"example",7) || load8(q+24) || cr_load32be(q+25)!=65537 {return 15;}
    cr_copy(buf,q,qn);snd_put16(buf+2,0x8180);snd_put16(buf+6,1);
    let rr=buf+qn;let n=qn+16;
    snd_put16(rr,0xc00c);snd_put16(rr+2,1);snd_put16(rr+4,1);
    cr_store32be(rr+6,100);snd_put16(rr+10,4);cr_store32be(rr+12,0x7f000001);
    store8(buf+13,65);
    if snd_reply(buf,n,q,qn,22,rows,scratch)!=1 || snd_u16(rows+2)!=22
        || cr_load32be(rows+4)!=0x7f000001 {return 16;}
    // Every truncation ends immediately before an inaccessible page.
    let page=cr_alloc(8192);
    if !page || syscall(10,page+4096,4096,0,0,0,0)!=0 {return 17;}
    let i=0;
    while i<n {
        let input=page+4096-i;
        cr_copy(input,buf,i);
        if snd_reply(input,i,q,qn,22,rows,scratch)!= -1 {return 18;}
        i=i+1;
    }
    if syscall(11,page,8192,0,0,0,0)!=0 {return 19;}
    if snd_reply(buf,n+1,q,qn,22,rows,scratch)!= -1 || snd_reply(buf,4097,q,qn,22,rows,scratch)!= -1 {return 20;}
    snd_put16(buf+2,0x8380);
    if snd_reply(buf,qn,q,qn,22,rows,scratch)!= -2 {return 21;}
    store8(buf+13,66);
    if snd_reply(buf,qn,q,qn,22,rows,scratch)!= -1 {return 22;}
    store8(buf+13,65);snd_put16(buf+2,0x8180);
    // Both a self-reference and a pointer into label contents are invalid.
    snd_put16(rr,0xc000+qn);if snd_reply(buf,n,q,qn,22,rows,scratch)!= -1 {return 23;}
    snd_put16(rr,0xc00d);if snd_reply(buf,n,q,qn,22,rows,scratch)!= -1 {return 24;}
    snd_put16(rr,0xc010);if snd_reply(buf,n,q,qn,22,rows,scratch)!=0 {return 25;}
    snd_put16(rr,0xc00c);snd_put16(rr+4,3);
    if snd_reply(buf,n,q,qn,22,rows,scratch)!=0 {return 26;}
    snd_put16(rr+4,1);snd_put16(rr+10,3);
    if snd_reply(buf,n-1,q,qn,22,rows,scratch)!= -1 {return 27;}
    snd_put16(rr+10,4);snd_put16(buf+6,0);snd_put16(buf+10,1);
    if snd_reply(buf,n,q,qn,22,rows,scratch)!=0 {return 28;}
    return 0;
}
fn sn_test_flags(fd) {
    let flags=syscall(72,fd,3,0,0,0,0);
    return flags>=0 && (flags&2048)!=0 && syscall(72,fd,1,0,0,0,0)==1;
}
fn sn_test_stream(listener,port,host,p) {
    let client=ssh_tcp_connect(host,port,2000);
    if client<0 || !sn_test_flags(client) || ssh_tcp_port(client)<=0 {return 32;}
    let peer=ssh_tcp_accept(listener,2000);
    if peer<0 || !sn_test_flags(peer) || ssh_tcp_port(peer)!=port {return 33;}
    let now=sn_now();let end=now+2000;
    if sn_wait(client,4,now) || !sn_wait(client,4,end) || sn_read(peer,p,1,now)!= -1
        || sn_write(client,"x",1,now) || sn_read(peer,p,1,now+5)!= -1 {return 34;}
    if !sn_write(client,"abc",3,end) || !sn_wait(peer,1,end)
        || sn_read(peer,p,2,end)!=2 || sn_read(peer,p+2,8,end)!=1 || !crypto_equal(p,"abc",3) {return 35;}
    if !sn_write(client,0,0,end) || sn_write(client,0,1,end) || sn_write(client,p,-1,end)
        || sn_read(peer,0,1,end)!= -1 || sn_read(peer,p,-1,end)!= -1 {return 36;}
    // The failed send on a half-closed socket must not raise SIGPIPE.
    if syscall(48,client,1,0,0,0,0) || sn_write(client,"x",1,end) || sn_read(peer,p,1,end)!=0
        || !sn_write(peer,"z",1,end) || sn_read(client,p,1,end)!=1 || load8(p)!=122 {return 37;}
    sn_close(peer);sn_close(client);
    if sn_wait(client,4,end) || ssh_tcp_port(client)!= -1 {return 38;}
    return 0;
}
fn sn_test_tcp(p) {
    if ssh_tcp_listen(-1,1)!= -1 || ssh_tcp_listen(65536,1)!= -1 || ssh_tcp_listen(0,0)!= -1
        || ssh_tcp_accept(-1,1)!= -1 || ssh_tcp_port(-1)!= -1 || sn_wait(-1,1,1)
        || ssh_tcp_connect(0,22,1)!= -1 || ssh_tcp_connect("",22,1)!= -1
        || ssh_tcp_connect("127.0.0.1",0,1)!= -1 || ssh_tcp_connect("::1",65536,1)!= -1
        || ssh_tcp_connect("127.0.0.1",22,0)!= -1 {return 29;}
    let listener=ssh_tcp_listen(0,4);let port=ssh_tcp_port(listener);
    if listener<0 || !sn_test_flags(listener) || port<=0 || port>65535 {return 30;}
    store64(p+32,32);
    if syscall(51,listener,p,p+32,0,0,0)!=0 || load64(p+32)!=16 || cr_load32be(p+4)!=0x7f000001
        || ssh_tcp_listen(port,4)!= -1 || ssh_tcp_accept(listener,5)!= -1 {return 31;}
    let rc=sn_test_stream(listener,port,"127.0.0.1",p);
    if !rc {rc=sn_test_stream(listener,port,"LoCalHost.",p);}
    sn_close(listener);
    if !rc && ssh_tcp_connect("127.0.0.1",port,1000)!= -1 {return 39;}
    return rc;
}
fn sn_test_pressure(p) {
    // A small socketpair buffer forces a partial send followed by EAGAIN.
    if syscall(53,1,0x80801,0,p,0,0) {return 40;}
    let a=load64(p)&0xffffffff;let b=load64(p)>>32;
    store64(p,4096);
    if syscall(54,a,1,7,p,4,0) {return 41;}
    cr_fill(p,90,131072);
    let start=sn_now();
    if sn_write(a,p,131072,start+20) || sn_now()<start+20 {return 42;}
    let got=sn_read(b,p+131072,131072,sn_now()+1000);
    if got<=0 || got>=131072 || !crypto_equal(p,p+131072,got) {return 43;}
    sn_close(a);sn_close(b);return 0;
}

// Fixed-size reference vectors from inet_pton, including malformed text.
// Each record is length, 46 text bytes, family (zero for rejection), address.
fn sn_test_vectors(path,p) {
    let row=p+65544;
    let n=sn_file(path,p,sn_now()+1000,row);
    if n<=0 || n%64 {return 50;}
    let i=0;
    while i<n {
        let len=load8(p+i);let family=load8(p+i+47);
        if len>46 {return 51;}
        let accepted=snd_numeric(p+i+1,len,22,row);
        if accepted!=(family!=0) {return 52;}
        if accepted {
            if load8(row)!=family || snd_u16(row+2)!=22 {return 53;}
            if family==2 {
                if !crypto_equal(row+4,p+i+48,4) {return 54;}
            }else if !crypto_equal(row+8,p+i+48,16) {return 55;}
        }
        i=i+64;
    }
    return 0;
}

// tests/ssh/net.py supplies disposable configuration paths and loopback
// ports for a resolver and a TCP peer. Report failure distinctly from EOF.
fn sn_test_number(s) {
    let v=0;
    while load8(s) {
        if !snd_digit(load8(s)) || v>6553 {return -1;}
        v=v*10+load8(s)-48;s=s+1;
    }
    return v;
}
fn sn_test_fixture(argv,p) {
    let fd=sn_connect_with(load64(argv+8),sn_test_number(load64(argv+16)),sn_test_number(load64(argv+24)),
        load64(argv+32),load64(argv+40),sn_test_number(load64(argv+48)));
    if fd<0 {return 60;}
    if !sn_test_flags(fd) || ssh_tcp_port(fd)<=0 {return 61;}
    store64(p,4096);
    if syscall(54,fd,1,7,p,4,0) {return 62;}
    let i=0;
    while i<262144 {store8(p+i,i);i=i+1;}
    let end=sn_now()+4000;
    if !sn_write(fd,p,262144,end) || !sn_exact(fd,p,4,end,p+8)
        || !crypto_equal(p,"done",4) || sn_read(fd,p,1,end)!=0 {return 63;}
    sn_close(fd);return 0;
}
fn main(argc,argv) {
    let p=cr_alloc(262144);if !p {return 1;}
    let rc=0;
    if argc==7 {rc=sn_test_fixture(argv,p);}
    else if argc==2 {rc=sn_test_vectors(load64(argv+8),p);}
    else {
        rc=sn_test_addresses(p);
        if !rc {rc=sn_test_config(p);}
        if !rc {rc=sn_test_name_limits(p);}
        if !rc {rc=sn_test_reply(p);}
        if !rc {rc=sn_test_tcp(p);}
        if !rc {rc=sn_test_pressure(p);}
    }
    cr_free(p,262144);
    return rc;
}
