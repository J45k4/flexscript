// A remote listener has one configured destination on this machine.
// Resolve it at registration so neither DNS nor file I/O runs in step().
import "forward.flex";

fn stu_lookup(host,hn,port,rows,end,w) {
    let servers=w+65544;let v6=servers+96;let clock=v6+512;
    let n=sn_file("/etc/hosts",w,end,clock);
    if n<0 {return 0;}
    let count=snd_config(w,n,host,hn,port,rows);
    if count {return count;}
    n=sn_file("/etc/resolv.conf",w,end,clock);
    if n<=0 {return 0;}
    let ns=snd_config(w,n,0,0,53,servers);
    if !ns {return 0;}
    let first=sn_slice(sn_clock(clock),end,2);
    count=sn_dns(host,hn,1,port,rows,servers,ns,first,w,clock);
    if count<0 {count=0;}
    if count==16 {return count;}
    let extra=sn_dns(host,hn,28,port,v6,servers,ns,end,w,clock);
    if extra<=0 {return count;}
    if extra>16-count {extra=16-count;}
    cr_copy(rows+32*count,v6,32*extra);
    return count+extra;
}
fn stu_resolve(host,port,rows,ms) {
    let n=snd_len(host);if n<=0 {return 0;}
    if n>=4 && load8(host)==91 && load8(host+n-1)==93 {
        return snd_ipv6(host+1,n-2,snd_address(rows,10,port));
    }
    if snd_numeric(host,n,port,rows) {return 1;}
    let hn=snd_hostname(host,n);
    if hn<0 {return 0;}
    if snd_localhost(host,hn) {
        sn_loopback(rows,port);
        store8(snd_address(rows+32,10,port)+15,1);
        return 2;
    }
    let end=sn_deadline(sn_now(),ms);
    if end<0 {return 0;}
    if sn_windows() {
        let clock=cr_alloc(16);if !clock {return 0;}
        let answers=sn_win_lookup(host,port,rows,end,clock);
        cr_free(clock,16);
        return answers;
    }
    let w=cr_alloc(66168);if !w {return 0;}
    let count=stu_lookup(host,hn,port,rows,end,w);
    cr_free(w,66168);
    return count;
}

// A POLLOUT indication alone doesn't distinguish success from refusal.
// Check completion with zero timeout, then require a clean SO_ERROR.
fn stu_connected(fd,w) {
    store64(w,fd|(4<<32));
    let ready=syscall(7,w,1,0,0,0,0);
    if !ready || ready== -4 {return 0;}
    if ready!=1 || !sn_ready(4,load8(w+6)) || !sfr_socket_is(fd,4,0,w) {return -1;}
    return 1;
}

// q holds fd (-1 before connecting), overall deadline at 32, next address
// index at 64 and per-address deadline at 96. Try at most 16 addresses
// under one deadline. 1 connected, 0 wait for POLLOUT, -1 refuse the open.
fn stu_dial(q,now,w) {
    let rule=load64(q+16);let count=load64(rule+24);
    let end=load64(q+32);
    if now>=end {return -1;}
    let fd=load64(q);
    if fd>=0 {
        let state=stu_connected(fd,w);
        if state>0 {return 1;}
        if !state && now<load64(q+96) {return 0;}
        sn_close(fd);store64(q,-1);
    }
    let i=load64(q+64);
    while i<count {
        let row=rule+32+32*i;let family=load8(row);
        fd=syscall(41,family,0x80801,0,0,0,0);
        if fd>=0 {
            let code=syscall(42,fd,row,sn_size(family),0,0,0);
            if !code || code== -115 || code== -4 {
                store64(q,fd);store64(q+64,i+1);
                store64(q+96,sn_slice(now,end,count-i));
                return code==0;
            }
            sn_close(fd);
        }
        i=i+1;
    }
    return -1;
}
