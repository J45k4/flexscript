// Laituri 09 direct TCP. The host owns slots 1..5, the client owns slot 0.
// No resolver, background thread or blocking wait in the game loop.
import "../../lib/ffi.flex";
import "../../lib/net.flex";

global qnet_port=0;
global qnet_addr=0;
global qnet_error=0;
// Set before qnet_host to keep a local game or test on this machine.
global qnet_loopback=0;
global qnt_listener= -1;
global qnt_connecting= -1;
global qnt_until=0;
global qnt_serial=0;
global qnt_memory=0;

// Shared scratch (sockaddr, pollfd, option value, size and address text),
// then six records. Each record: fd, epoch, RX start/end, TX start/end,
// eight incoming frames and four outgoing frames. Cap both directions at
// their larger wire size so a slot never needs to allocate while playing.
global QNT_FRAME=1216;
global QNT_SLOT=14640;
global QNT_RX=48;
global QNT_TX=9776;
fn qnt_slot(slot) {
    if !qnt_memory || slot<0 || slot>5 {return 0;}
    return qnt_memory+64+slot*QNT_SLOT;
}
fn qnet_open(slot) {
    let p=qnt_slot(slot);return p && load64(p)>=0;
}
fn qnet_epoch(slot) {
    if !qnet_open(slot) {return 0;}
    return load64(qnt_slot(slot)+8);
}
fn qnet_drop(slot) {
    if slot==0 && qnt_connecting>=0 {
        tcp_close(qnt_connecting);qnt_connecting= -1;qnt_until=0;
    }
    let p=qnt_slot(slot);
    if p && load64(p)>=0 {tcp_close(load64(p));store64(p,-1);}
    return 0;
}
fn qnet_stop() {
    if qnt_listener>=0 {tcp_close(qnt_listener);qnt_listener= -1;}
    let i=0;
    while i<6 {qnet_drop(i);i=i+1;}
    qnet_addr=0;qnet_port=0;
    if qnt_memory {syscall(11,qnt_memory,64+6*QNT_SLOT,0,0,0,0);qnt_memory=0;}
    return 0;
}
fn qnt_fail(msg) {qnet_stop();qnet_error=msg;return 0;}
fn qnt_begin(port) {
    qnet_stop();qnet_error=0;
    if port<0 || port>65535 {return qnt_fail("Virheellinen porttinumero");}
    if !net_init() {return qnt_fail("Verkkoa ei voitu alustaa");}
    let data=alloc(64+6*QNT_SLOT);
    if data<=0 {return qnt_fail("Muisti ei riitä verkkopeliin");}
    qnt_memory=data;qnet_port=port;
    let i=0;
    while i<6 {store64(qnt_slot(i),-1);i=i+1;}
    store64(data,2);store64(data+8,0);
    store8(data+2,port>>8);store8(data+3,port&255);
    return 1;
}
// Parse exactly four decimal octets. Restrict joins to unicast IPv4.
fn qnt_parse(host,addr) {
    if !host {return 0;}
    let i=0;
    while i<4 {
        let n=0;let a=0;
        while load8(host)>=48 && load8(host)<=57 {
            a=a*10+load8(host)-48;n=n+1;host=host+1;
            if n>3 || a>255 {return 0;}
        }
        if !n || (!i && (!a || a>=224)) {return 0;}
        store8(addr+i,a);i=i+1;
        if i<4 {
            if load8(host)!=46 {return 0;}
            host=host+1;
        }
    }
    return !load8(host);
}
// Offer a private LAN address as a hint only. Read local interface tables
// without contacting a remote endpoint or resolving the machine name.
fn qnt_private(addr) {
    let a=load8(addr);let b=load8(addr+1);
    if a==192 && b==168 {return 3;}
    if a==10 {return 2;}
    if a==172 && b>=16 && b<32 {return 1;}
    return 0;
}
fn qnt_display(addr) {
    let text=qnt_memory+40;let p=text;let i=0;
    while i<4 {
        let a=load8(addr+i);
        if i {store8(p,46);p=p+1;}
        if a>=100 {store8(p,48+a/100);p=p+1;}
        if a>=10 {store8(p,48+a/10%10);p=p+1;}
        store8(p,48+a%10);p=p+1;i=i+1;
    }
    store8(p,0);qnet_addr=text;return 1;
}
fn qnt_interfaces() {
    let score=0;let size=qnt_memory+32;
    if net_windows {
        let lib=ffi_open("iphlpapi.dll");if !lib {return 0;}
        let table=ffi_symbol(lib,"GetIpAddrTable");
        let data=alloc(16384);store64(size,16384);
        if table && data>0 && !ffi_call_i32(table,data,size,0,0,0,0) {
            // MIB_IPADDRTABLE starts with a DWORD count, then 24-byte rows.
            let i=0;let count=load64(data)&0xffffffff;
            while i<count && i<682 {
                let row=data+4+i*24;let rank=qnt_private(row);
                if rank>score && !(load8(row+22)&0x48) {qnt_display(row);score=rank;}
                i=i+1;
            }
        }
        if data>0 {syscall(11,data,16384,0,0,0,0);}
        ffi_close(lib);
    }else {
        let list=ffi_symbol(net_libc,"getifaddrs");let release=ffi_symbol(net_libc,"freeifaddrs");
        if list && release && !ffi_call_i32(list,size,0,0,0,0,0) {
            let item=load64(size);let family_offset=platform_macos();
            while item {
                let addr=load64(item+24);
                if addr && load8(addr+family_offset)==2 && (load8(item+16)&1) {
                    let rank=qnt_private(addr+4);
                    if rank>score {qnt_display(addr+4);score=rank;}
                }
                item=load64(item);
            }
            ffi_call(release,load64(size),0,0,0,0,0);
        }
    }
    return score;
}
fn qnt_attach(slot,fd) {
    let p=qnt_slot(slot);let one=qnt_memory+24;store64(one,1);
    syscall(54,fd,6,1,one,4,0); // TCP_NODELAY is optional.
    qnt_serial=qnt_serial+1;store64(p,fd);store64(p+8,qnt_serial);
    store64(p+16,0);store64(p+24,0);store64(p+32,0);store64(p+40,0);
    return 1;
}
fn qnet_host(port) {
    if !qnt_begin(port) {return 0;}
    let fd=syscall(41,2,0x80801,0,0,0,0);qnt_listener=fd;
    if fd<0 {return qnt_fail("Palvelinta ei voitu avata");}
    let m=qnt_memory;store64(m+24,1);store64(m+32,16);
    if qnet_loopback {store8(m+4,127);store8(m+7,1);}
    if syscall(54,fd,1,2,m+24,4,0) || syscall(49,fd,m,16,0,0,0) ||
       syscall(50,fd,5,0,0,0,0) || syscall(51,fd,m,m+32,0,0,0) {
        return qnt_fail("Porttia ei voitu avata");
    }
    qnet_port=load8(m+2)*256+load8(m+3);
    if qnet_loopback {qnt_display(m+4);}else {qnt_interfaces();}
    return 1;
}
fn qnet_join(host,port) {
    if !qnt_begin(port) {return 0;}
    if !port || !qnt_parse(host,qnt_memory+4) {return qnt_fail("Tarkista IPv4-osoite ja portti");}
    let fd=syscall(41,2,0x80801,0,0,0,0);
    if fd<0 {return qnt_fail("Yhteyttä ei voitu avata");}
    let status=syscall(42,fd,qnt_memory,16,0,0,0);
    if !status {return qnt_attach(0,fd);}
    qnt_connecting=fd;
    if status!= -115 && status!= -4 {return qnt_fail("Yhteys palvelimeen epäonnistui");}
    return 1;
}
fn qnt_connect(now) {
    if !qnt_until {qnt_until=now+5000;}
    let fd=qnt_connecting;let m=qnt_memory;
    store64(m+16,fd|(4<<32)); // POLLOUT with a zero timeout
    let ready=syscall(7,m+16,1,0,0,0,0);
    if !ready || ready== -4 {
        if now>=qnt_until {return qnt_fail("Yhteyden aikakatkaisu");}
        return 1;
    }
    store64(m+24,0);store64(m+32,4);
    if ready<0 || !(load8(m+22)&4) || syscall(55,fd,1,4,m+24,m+32,0) || load64(m+24) {
        return qnt_fail("Yhteys palvelimeen epäonnistui");
    }
    qnt_connecting= -1;qnt_until=0;return qnt_attach(0,fd);
}

fn qnt_accept() {
    // At most five accepts per frame, even when the game is already full.
    let budget=5;
    while budget {
        let fd=syscall(288,qnt_listener,0,0,0x80800,0,0);
        if fd== -11 || fd== -4 {return 1;}
        if fd== -103 {return 1;}
        if fd<0 {return qnt_fail("Palvelin ei voi ottaa yhteyksiä vastaan");}
        let slot=1;
        while slot<=5 && qnet_open(slot) {slot=slot+1;}
        if slot>5 {tcp_close(fd);}else {qnt_attach(slot,fd);}
        budget=budget-1;
    }
    return 1;
}
fn qnt_disconnect(slot) {
    if !slot {qnet_error="Yhteys palvelimeen katkesi";}
    return qnet_drop(slot);
}
fn qnt_flush(slot,p) {
    let a=load64(p+32);let b=load64(p+40);
    if b==a {return 1;}
    // MSG_NOSIGNAL on Linux. Winsock ignores this flag in the adapter.
    let n=syscall(44,load64(p),p+QNT_TX+a,b-a,16384,0,0);
    if n== -11 || n== -4 {return 1;}
    if n<=0 {return qnt_disconnect(slot);}
    if a+n==b {store64(p+32,0);store64(p+40,0);}
    else {store64(p+32,a+n);}
    return 1;
}
fn qnet_send(slot,ptr) {
    if !ptr || !qnet_open(slot) {return 0;}
    let p=qnt_slot(slot);let size=QNT_FRAME;if !slot {size=128;}
    let used=load64(p+40);
    if used>=4*size {return 0;}
    net_copy(p+QNT_TX+used,ptr,size);store64(p+40,used+size);
    if !used {return qnt_flush(slot,p);}
    return 1;
}
fn qnt_read(slot,p) {
    let size=128;if !slot {size=QNT_FRAME;}
    let a=load64(p+16);let left=load64(p+24)-a;
    // Deliver complete frames before observing FIN. Only an incomplete
    // tail ever needs to be moved, at most once per slot and pump.
    if left>=size {return 1;}
    if a {
        if left {net_copy(p+QNT_RX,p+QNT_RX+a,left);}
        store64(p+16,0);store64(p+24,left);
    }
    let n=syscall(0,load64(p),p+QNT_RX+left,8*size-left,0,0,0);
    if n== -11 || n== -4 {return 1;}
    if n<=0 {return qnt_disconnect(slot);}
    store64(p+24,left+n);return 1;
}
fn qnet_recv(slot,ptr) {
    if !ptr || !qnet_open(slot) {return 0;}
    let p=qnt_slot(slot);let size=128;if !slot {size=QNT_FRAME;}
    let a=load64(p+16);
    if load64(p+24)-a<size {return 0;}
    net_copy(ptr,p+QNT_RX+a,size);store64(p+16,a+size);return 1;
}
// All time values are monotonic milliseconds from the same game clock.
fn qnet_pump(now) {
    if !qnt_memory {return 0;}
    if qnt_connecting>=0 && !qnt_connect(now) {return 0;}
    let slot=0;let last=0;
    if qnt_listener>=0 {
        if !qnt_accept() {return 0;}
        slot=1;last=5;
    }
    while slot<=last {
        let p=qnt_slot(slot);
        if load64(p)>=0 && qnt_read(slot,p) {qnt_flush(slot,p);}
        slot=slot+1;
    }
    return qnt_listener>=0 || qnt_connecting>=0 || qnet_open(0);
}
