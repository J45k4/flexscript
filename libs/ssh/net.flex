// Native TCP and bounded DNS. The ARM64 build translates Linux x86-64
// calls with linux-arm64.flex, Windows uses Winsock. Descriptors are created with
// SOCK_NONBLOCK | SOCK_CLOEXEC and remain owned by the caller on success.
import "dns.flex";

fn sn_fd(fd) {return fd>=0 && fd<=2147483647;}
fn sn_close(fd) {return syscall(3,fd,0,0,0,0,0);}
fn sn_clock(p) {
    if syscall(228,1,p,0,0,0,0)!=0 {return -1;} // CLOCK_MONOTONIC
    let s=load64(p);let ns=load64(p+8);
    if s<0 || s>9223372036854775 || ns<0 || ns>=1000000000
        || (s==9223372036854775 && ns>=808000000) {return -1;}
    return s*1000+ns/1000000;
}
fn sn_now() {
    let p=cr_alloc(16);if !p {return -1;}
    let now=sn_clock(p);cr_free(p,16);return now;
}
fn sn_deadline(now,timeout) {
    if now<0 || timeout<=0 || timeout>0x7fffffffffffffff-now {return -1;}
    return now+timeout;
}
fn sn_left(now,deadline) {
    if now<0 || now>=deadline {return 0;}
    if deadline-now>2147483647 {return 2147483647;}
    return deadline-now;
}
// Divide the remaining time among alternatives. A quick failure leaves the
// unused part of its share for subsequent attempts.
fn sn_slice(now,deadline,slots) {
    if now<0 || now>=deadline || slots<1 {return -1;}
    if slots==1 {return deadline;}
    if deadline-now<slots {return now+1;}
    return now+(deadline-now)/slots;
}
fn sn_ready(events,revents) {
    // Let recv, send or SO_ERROR report a hangup/error, including an EOF.
    return !(revents&32) && (revents&(events|24))!=0;
}
fn sn_poll(fd,events,deadline,p) {
    while 1 {
        let left=sn_left(sn_clock(p),deadline);
        if !left {return 0;}
        store64(p,fd|(events<<32));
        let r=syscall(7,p,1,left,0,0,0);
        if r==1 {return sn_ready(events,(load64(p)>>48)&65535);}
        if r!=-4 && !(r==0 && left==2147483647) {return 0;}
    }
    return 0;
}
fn sn_wait(fd,events,deadline_ms) {
    if !sn_fd(fd) || events<=0 || events>32767 || deadline_ms<=0 {return 0;}
    let p=cr_alloc(16);if !p {return 0;}
    let ready=sn_poll(fd,events,deadline_ms,p);
    cr_free(p,16);return ready;
}

fn sn_progress(n,at,got) {
    let next=at+got;
    if got<=0 || next<=at || next>n {return -1;}
    return next;
}
// A read returns one available prefix. A write advances until complete.
// MSG_DONTWAIT keeps the deadline effective even on an imported socket.
fn sn_transfer(fd,buf,n,deadline,writing,p) {
    let at=0;
    while at<n {
        if !sn_left(sn_clock(p),deadline) {return -1;}
        let got=0;let events=1;
        if writing {
            events=4;
            got=syscall(44,fd,buf+at,n-at,0x4040,0,0); // MSG_NOSIGNAL | MSG_DONTWAIT
        }else {
            got=syscall(45,fd,buf,n,64,0,0);
            if got>=0 && got<=n {return got;}
        }
        if got==-11 {
            if !sn_poll(fd,events,deadline,p) {return -1;}
        }else if got!=-4 {
            at=sn_progress(n,at,got);
            if at<0 {return -1;}
        }
    }
    return at;
}
fn sn_io(fd,buf,n,deadline,writing) {
    if !sn_fd(fd) || !cr_span(buf,n) || deadline<=0 {return -1;}
    if !n {return 0;}
    let p=cr_alloc(16);if !p {return -1;}
    let r=sn_transfer(fd,buf,n,deadline,writing,p);
    cr_free(p,16);return r;
}
fn sn_read(fd,out,n,absolute_deadline_ms) {
    return sn_io(fd,out,n,absolute_deadline_ms,0);
}
fn sn_write(fd,buf,n,absolute_deadline_ms) {
    return n>=0 && sn_io(fd,buf,n,absolute_deadline_ms,1)==n;
}

fn sn_size(family) {
    if family==2 {return 16;}
    if family==10 {return 28;}
    return 0;
}
fn sn_loopback(row,port) {
    let addr=snd_address(row,2,port);
    store8(addr,127);store8(addr+3,1);
    return row;
}
fn ssh_tcp_listen(port,backlog) {
    if port<0 || port>65535 || backlog<1 || backlog>2147483647 {return -1;}
    let p=cr_alloc(40);if !p {return -1;}
    sn_loopback(p,port);store64(p+32,1);
    let fd=syscall(41,2,0x80801,0,0,0,0);
    if fd>=0 {
        if syscall(54,fd,1,2,p+32,4,0)!=0 || syscall(49,fd,p,16,0,0,0)!=0
            || syscall(50,fd,backlog,0,0,0,0)!=0 {sn_close(fd);fd=-1;}
    }else {fd=-1;}
    cr_free(p,40);return fd;
}
fn ssh_tcp_port(fd) {
    if !sn_fd(fd) {return -1;}
    let p=cr_alloc(40);if !p {return -1;}
    store64(p+32,32);let port=-1;
    if syscall(51,fd,p,p+32,0,0,0)==0 {
        let size=sn_size(load64(p)&65535);
        if size && load64(p+32)==size {port=snd_u16(p+2);}
    }
    cr_free(p,40);return port;
}
fn sn_accept(listener,deadline,p) {
    // accept4's flags apply to the new socket only. A blocking listener
    // could sleep indefinitely after a competing accept consumed readiness.
    let flags=syscall(72,listener,3,0,0,0,0);
    if flags<0 || !(flags&2048) {return -1;}
    while sn_left(sn_clock(p),deadline) {
        let fd=syscall(288,listener,0,0,0x80800,0,0);
        if fd>=0 {return fd;}
        if fd==-11 {
            if !sn_poll(listener,1,deadline,p) {return -1;}
        }else if fd!=-4 && fd!=-103 {return -1;}
    }
    return -1;
}
fn ssh_tcp_accept(listener,timeout_ms) {
    if !sn_fd(listener) || timeout_ms<=0 {return -1;}
    let p=cr_alloc(16);if !p {return -1;}
    let deadline=sn_deadline(sn_clock(p),timeout_ms);
    let fd=sn_accept(listener,deadline,p);
    cr_free(p,16);return fd;
}

// Both a successful and a refused nonblocking connect can signal POLLOUT.
fn sn_connect_one(row,deadline,p) {
    let family=load8(row);let size=sn_size(family);
    if !size || !sn_left(sn_clock(p),deadline) {return -1;}
    let fd=syscall(41,family,0x80801,0,0,0,0);
    if fd<0 {return -1;}
    let code=syscall(42,fd,row,size,0,0,0);
    if !code {return fd;}
    if (code==-115 || code==-4) && sn_poll(fd,4,deadline,p) {
        store64(p,0);store64(p+8,4);
        if syscall(55,fd,1,4,p,p+8,0)==0 && load64(p+8)==4 && load64(p)==0 {return fd;}
    }
    sn_close(fd);return -1;
}
fn sn_dial(rows,count,deadline,p) {
    let i=0;
    while i<count {
        let end=sn_slice(sn_clock(p),deadline,count-i);
        if end<0 {return -1;}
        let fd=sn_connect_one(rows+32*i,end,p);
        if fd>=0 {return fd;}
        i=i+1;
    }
    return -1;
}

// Files are local system configuration. Read one extra byte to reject an
// oversized file without treating a truncated last line as a valid entry.
fn sn_file_read(fd,buf,deadline,p) {
    let at=0;
    while at<65537 && sn_left(sn_clock(p),deadline) {
        let got=syscall(0,fd,buf+at,65537-at,0,0,0);
        if !got {return at;}
        if got!=-4 {
            at=sn_progress(65537,at,got);
            if at<0 {return -1;}
        }
    }
    return -1;
}
fn sn_file(path,buf,deadline,p) {
    while sn_left(sn_clock(p),deadline) {
        let fd=syscall(2,path,0x80800,0,0,0,0);
        if fd>=0 {
            let n=sn_file_read(fd,buf,deadline,p);sn_close(fd);return n;
        }
        if fd==-2 {return 0;}
        if fd!=-4 {return -1;}
    }
    return -1;
}

// DNS over a connected ephemeral UDP socket. The kernel filters other
// sources. Never fall back to a predictable ID or block for entropy.
fn sn_dns_id(p,deadline,clock) {
    let at=0;
    while at<2 {
        if !sn_left(sn_clock(clock),deadline) {return -1;}
        let got=syscall(318,p+at,2-at,1,0,0,0);
        if got!=-4 {
            at=sn_progress(2,at,got);
            if at<0 {return -1;}
        }
    }
    return snd_u16(p);
}
fn sn_datagram(fd,buf,n,writing,deadline,clock) {
    while sn_left(sn_clock(clock),deadline) {
        let r=0;let events=1;
        if writing {
            events=4;r=syscall(44,fd,buf,n,0x4040,0,0);
        }else {
            // MSG_TRUNC reports the full length even when the buffer fills.
            r=syscall(45,fd,buf,n,96,0,0);
        }
        if r>=0 {return r;}
        if r==-11 {
            if !sn_poll(fd,events,deadline,clock) {return -1;}
        }else if r!=-4 {return -1;}
    }
    return -1;
}
fn sn_dns_udp(fd,q,qn,port,rows,deadline,buf,clock) {
    if sn_datagram(fd,q,qn,1,deadline,clock)!=qn {return -1;}
    let tries=0;
    while tries<8 {
        let n=sn_datagram(fd,buf,4096,0,deadline,clock);
        if n<0 {return -1;}
        let found=snd_reply(buf,n,q,qn,port,rows,buf+4096);
        if found!=-1 {return found;}
        tries=tries+1;
    }
    return -1;
}
fn sn_exact(fd,buf,n,deadline,p) {
    let at=0;
    while at<n {
        let got=sn_transfer(fd,buf+at,n-at,deadline,0,p);
        if got<=0 {return 0;}
        at=at+got;
    }
    return 1;
}
fn sn_dns_tcp(fd,q,qn,port,rows,deadline,buf,clock) {
    snd_put16(q-2,qn);
    if sn_transfer(fd,q-2,qn+2,deadline,1,clock)!=qn+2 || !sn_exact(fd,buf,2,deadline,clock) {return -1;}
    let n=snd_u16(buf);
    if n<12 || n>4096 || !sn_exact(fd,buf,n,deadline,clock) {return -1;}
    return snd_reply(buf,n,q,qn,port,rows,buf+4096);
}
fn sn_dns_server(server,q,qn,port,rows,deadline,buf,clock) {
    let family=load8(server);
    let fd=syscall(41,family,0x80802,0,0,0,0);
    if fd<0 {return -1;}
    let found=-1;
    if syscall(42,fd,server,sn_size(family),0,0,0)==0 {
        found=sn_dns_udp(fd,q,qn,port,rows,deadline,buf,clock);
    }
    sn_close(fd);
    if found==-2 {
        fd=sn_connect_one(server,deadline,clock);
        if fd<0 {return -1;}
        found=sn_dns_tcp(fd,q,qn,port,rows,deadline,buf,clock);
        sn_close(fd);
    }
    return found;
}
fn sn_dns(host,hn,kind,port,rows,servers,count,deadline,buf,clock) {
    // Reuse the file buffer for the TCP length prefix, query, reply and
    // decoder scratch. A UDP truncation retry shares the same cutoff.
    let q=buf+2;let i=0;
    while i<count {
        let now=sn_clock(clock);let end=sn_slice(now,deadline,count-i);
        if end<0 {return -1;}
        if end-now>1500 {end=now+1500;}
        let id=sn_dns_id(q,end,clock);
        if id<0 {return -1;}
        let qn=snd_query(q,host,hn,kind,id);
        if qn<0 {return -1;}
        let found=sn_dns_server(servers+i*32,q,qn,port,rows,end,buf+280,clock);
        if found>=0 {return found;}
        i=i+1;
    }
    return -1;
}

fn sn_resolve(host,hn,port,deadline,hosts,resolv,dns_port,rows,clock,buf) {
    let n=sn_file(hosts,buf,deadline,clock);
    if n<0 {return -1;}
    let count=snd_config(buf,n,host,hn,port,rows);
    if count {return sn_dial(rows,count,deadline,clock);}
    n=sn_file(resolv,buf,deadline,clock);
    if n<=0 {return -1;}
    let servers=rows+512;
    let ns=snd_config(buf,n,0,0,dns_port,servers);
    if !ns {return -1;}
    let first=sn_slice(sn_clock(clock),deadline,2);
    count=sn_dns(host,hn,1,port,rows,servers,ns,first,buf,clock);
    let fd=sn_dial(rows,count,first,clock);
    if fd>=0 {return fd;}
    count=sn_dns(host,hn,28,port,rows,servers,ns,deadline,buf,clock);
    return sn_dial(rows,count,deadline,clock);
}
// Host extensions use the computed-call interface so the Linux ARM64
// adapter still rejects unknown Linux syscall literals at build time.
fn sn_host_call(id,a,b) {return syscall(id,a,b,0,0,0,0);}
fn sn_windows() {return sn_host_call(0x46534f53,0,0)==1;}
fn sn_win_lookup(host,port,rows,deadline,clock) {
    if !sn_left(sn_clock(clock),deadline) {return 0;}
    let token=sn_host_call(0x46534e01,host,port);
    if token<=0 {return 0;}
    let count=0;
    while !count && sn_left(sn_clock(clock),deadline) {
        count=sn_host_call(0x46534e02,token,rows);
        if !count {
            store64(clock,0);store64(clock+8,1000000);
            syscall(35,clock,0,0,0,0,0);
        }
    }
    sn_host_call(0x46534e03,token,0);
    if count<0 || count>16 {return 0;}
    return count;
}
fn sn_target(host,n,port,deadline,hosts,resolv,dns_port,rows) {
    // Sixteen targets, three nameservers and a 16-byte clock/poll buffer.
    let clock=rows+608;
    if n>=4 && load8(host)==91 && load8(host+n-1)==93 {
        if !snd_ipv6(host+1,n-2,snd_address(rows,10,port)) {return -1;}
        return sn_connect_one(rows,deadline,clock);
    }
    if snd_numeric(host,n,port,rows) {return sn_connect_one(rows,deadline,clock);}
    let hn=snd_hostname(host,n);
    if hn<0 {return -1;}
    // RFC 6761. Never send localhost or its subdomains to a resolver.
    if snd_localhost(host,hn) {
        sn_loopback(rows,port);
        store8(snd_address(rows+32,10,port)+15,1);
        return sn_dial(rows,2,deadline,clock);
    }
    if !hosts && !resolv {
        if sn_windows() {
            let count=sn_win_lookup(host,port,rows,deadline,clock);
            return sn_dial(rows,count,deadline,clock);
        }
        hosts="/etc/hosts";resolv="/etc/resolv.conf";
    }
    let buf=cr_alloc(65537);if !buf {return -1;}
    let fd=sn_resolve(host,hn,port,deadline,hosts,resolv,dns_port,rows,clock,buf);
    cr_free(buf,65537);return fd;
}
// Explicit paths and resolver port let isolated tests exercise the complete
// lookup and connect path without editing system files or using public DNS.
fn sn_connect_with(host,port,timeout_ms,hosts,resolv,dns_port) {
    if port<1 || port>65535 || timeout_ms<=0 || dns_port<1 || dns_port>65535 {return -1;}
    let n=snd_len(host);if n<=0 {return -1;}
    let rows=cr_alloc(624);if !rows {return -1;}
    let deadline=sn_deadline(sn_clock(rows+608),timeout_ms);
    let fd=-1;
    if deadline>=0 {fd=sn_target(host,n,port,deadline,hosts,resolv,dns_port,rows);}
    cr_free(rows,624);return fd;
}
fn ssh_tcp_connect(host,port,timeout_ms) {
    return sn_connect_with(host,port,timeout_ms,0,0,53);
}
