// Win64 Winsock adapter. The application sees Linux x86-64 socket numbers,
// sockaddr layouts and pollfd entries. A SOCKET itself is pointer-sized.
global __ws_dll=0;
global __ws_error=0;
global __ws_lock=0;
global __ws_unlock=0;
global __ws_table=0;
global __ws_ioctl=0;
global __ws_close=0;
global __ws_poll=0;
global __ws_send=0;
global __ws_recv=0;
global __ws_dns_active=0;

fn __ws_api(name) {return ffi_symbol(__ws_dll,name);}

// Called once by process startup, before any worker threads or getaddrinfo.
// WSAStartup is held for the process lifetime, as are the DLL and table.
fn __win_socket_init() {
    if __ws_table {return 1;}
    __ws_dll=ffi_open("ws2_32.dll");
    if !__ws_dll {return 0;}
    let startup=__ws_api("WSAStartup");
    __ws_error=__ws_api("WSAGetLastError");
    __ws_ioctl=__ws_api("ioctlsocket");
    __ws_close=__ws_api("closesocket");
    __ws_poll=__ws_api("WSAPoll");
    __ws_send=__ws_api("send");
    __ws_recv=__ws_api("recv");
    __ws_lock=__win_api("AcquireSRWLockExclusive");
    __ws_unlock=__win_api("ReleaseSRWLockExclusive");
    if !startup || !__ws_error || !__ws_ioctl || !__ws_close || !__ws_poll
        || !__ws_send || !__ws_recv || !__ws_lock || !__ws_unlock {return 0;}
    // Zero-initialized SRWLOCK, then WSADATA, then 1024 descriptor records.
    let p=alloc(512+1024*32);
    if p<0 {return 0;}
    if ffi_call_i32(startup,0x202,p+8,0,0,0,0) {
        ffi_call(__win_release,p,0,0x8000,0,0,0);
        return 0;
    }
    __ws_table=p;return 1;
}

// Convert WSABASEERR values into negative errno. WSAEWOULDBLOCK becomes
// EINPROGRESS specifically for nonblocking connect.
fn __ws_errno(code) {
    if !code {return 0;}
    if code==10004 {return -4;}
    if code==10009 {return -9;}
    if code==10013 {return -13;}
    if code==10014 {return -14;}
    if code==10022 {return -22;}
    if code==10024 {return -24;}
    if code==10035 {return -11;}
    if code==10036 {return -115;}
    if code==10037 {return -114;}
    if code>=10038 && code<=10057 {return -(code-9950);}
    if code==10058 {return -32;}
    if code==10060 {return -110;}
    if code==10061 {return -111;}
    if code==10064 {return -112;}
    if code==10065 {return -113;}
    if code==10093 {return -100;}
    return -5;
}
fn __ws_failure() {return __ws_errno(ffi_call_i32(__ws_error,0,0,0,0,0,0));}
fn __ws_status(r) {if r<0 {return __ws_failure();}return r;}
fn __ws_u32(p) {return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);}
fn __ws_put32(p,n) {
    store8(p,n);store8(p+1,n>>8);store8(p+2,n>>16);store8(p+3,n>>24);return 0;
}

// A slot holds SOCKET, type and flags (-1 after close), owner + in-flight
// reference count and a DWORD for ioctlsocket. Poll and blocking I/O pin
// their slots without holding the table lock across a wait.
fn __ws_acquire() {return ffi_call(__ws_lock,__ws_table,0,0,0,0,0);}
fn __ws_release() {return ffi_call(__ws_unlock,__ws_table,0,0,0,0,0);}
fn __ws_pin(fd,closing) {
    if fd<1024 || fd>=2048 {return 0;}
    let slot=__ws_table+512+(fd-1024)*32;
    __ws_acquire();
    if !load64(slot+16) || load64(slot+8)<0 {slot=0;}
    else if closing {store64(slot+8,-1);}
    else {store64(slot+16,load64(slot+16)+1);}
    __ws_release();
    return slot;
}
fn __ws_drop(slot) {
    __ws_acquire();
    let refs=load64(slot+16)-1;
    let s=load64(slot);
    store64(slot+16,refs);
    __ws_release();
    if !refs {return __ws_status(ffi_call_i32(__ws_close,s,0,0,0,0,0));}
    return 0;
}
fn __ws_flags(slot,flags) {
    // Must hold the table lock. Explicitly reset an accepted socket's
    // inherited nonblocking state when accept4 did not request it.
    store64(slot+24,(flags&2048)!=0);
    if ffi_call_i32(__ws_ioctl,load64(slot),0x8004667e,slot+24,0,0,0) {return __ws_failure();}
    store64(slot+8,flags&0x8080f);return 0;
}
fn __ws_inheritance(s,cloexec) {
    if !ffi_call_i32(__win_api("SetHandleInformation"),s,1,!cloexec,0,0,0) {return -5;}
    return 0;
}
fn __ws_publish(s,flags) {
    if s== -1 {return __ws_failure();}
    // Explicitly set this for accepted sockets too, independent of listener flags.
    if __ws_inheritance(s,flags&0x80000) {
        ffi_call_i32(__ws_close,s,0,0,0,0,0);
        return -5;
    }
    let result=-24;
    __ws_acquire();
    let i=0;
    while i<1024 && load64(__ws_table+512+i*32+16) {i=i+1;}
    if i<1024 {
        let slot=__ws_table+512+i*32;
        store64(slot,s);
        result=__ws_flags(slot,flags);
        if !result {
            store64(slot+16,1);
            result=1024+i;
        }
    }
    __ws_release();
    if result<0 {ffi_call_i32(__ws_close,s,0,0,0,0,0);}
    return result;
}
fn __ws_control(slot,n,cmd,value) {
    if n==72 && cmd==0x46534f43 {return load64(slot);} // borrowed SOCKET for native adapters
    if n==16 && cmd==0x541b {return __ws_status(ffi_call_i32(__ws_ioctl,load64(slot),0x4004667f,value,0,0,0));}
    let result=-22;
    __ws_acquire();
    let flags=load64(slot+8);
    if flags<0 {result=-9;}
    else if n==72 && cmd==1 {result=(flags>>19)&1;} // F_GETFD
    else if n==72 && cmd==2 { // F_SETFD
        result=__ws_inheritance(load64(slot),value&1);
        if !result {store64(slot+8,(flags& ~0x80000)|((value&1)<<19));}
    }
    else if n==72 && cmd==3 {result=2|(flags&2048);} // F_GETFL
    else if n==72 && cmd==4 {result=__ws_flags(slot,(flags& ~2048)|(value&2048));}
    else if n==16 && cmd==0x5421 && value {
        result=__ws_flags(slot,(flags& ~2048)|((__ws_u32(value)!=0)<<11));
    }
    __ws_release();
    return result;
}

// Convert only the family field. Never mutate the caller's address during
// bind/connect/sendto. Winsock getaddrinfo may already supply AF_INET6=23.
fn __ws_address(n,s,addr,size,bytes,count,flags) {
    if !addr || size<2 {return -22;}
    let family=load8(addr)|(load8(addr+1)<<8);
    if family!=2 && family!=10 && family!=23 {return -97;}
    let length=16;
    if family!=2 {length=28;}
    if size<length {return -22;}
    let copied=0;
    if family==10 {
        copied=alloc(length);
        if copied<0 {return -12;}
        let i=0;
        while i<length {store8(copied+i,load8(addr+i));i=i+1;}
        store8(copied,23);addr=copied;
    }
    let result=0;
    if n==44 {result=ffi_call_i32(__ws_api("sendto"),s,bytes,count,flags,addr,length);}
    else if n==42 {result=ffi_call_i32(__ws_api("connect"),s,addr,length,0,0,0);}
    else {result=ffi_call_i32(__ws_api("bind"),s,addr,length,0,0,0);}
    result=__ws_status(result);
    if copied {ffi_call(__win_release,copied,0,0x8000,0,0,0);}
    if n==42 && result== -11 {return -115;}
    return result;
}
fn __ws_received(addr,size) {
    if addr && size && __ws_u32(size)>=2 && load8(addr)==23 {store8(addr,10);}
    return 0;
}
fn __ws_option(n,s,level,opt,p,size) {
    // SO_REUSEADDR on Windows can take over an active listener. Translate
    // the SDK's server option into SO_EXCLUSIVEADDRUSE instead.
    let key=0;
    if level==1 {
        level=0xffff;
        if opt==2 {key= -5;}
        else if opt==3 {key=0x1008;}
        else if opt==4 {key=0x1007;}
        else if opt==5 {key=16;}
        else if opt==6 {key=32;}
        else if opt==7 {key=0x1001;}
        else if opt==8 {key=0x1002;}
        else if opt==9 {key=8;}
    }else if level==6 && opt==1 {key=1;} // TCP_NODELAY
    else if level==41 && opt==26 {key=27;} // IPV6_V6ONLY
    if !key {return -92;}
    if !p || !size {return -14;}
    if n==54 {
        if size<4 {return -22;}
        return __ws_status(ffi_call_i32(__ws_api("setsockopt"),s,level,key,p,4,0));
    }
    if __ws_u32(size)<4 {return -22;}
    if ffi_call_i32(__ws_api("getsockopt"),s,level,key,p,size,0) {return __ws_failure();}
    if key==0x1007 && __ws_u32(size)>=4 {__ws_put32(p,-__ws_errno(__ws_u32(p)));}
    return 0;
}

fn __ws_events(events) {
    let win=0;
    if events&1 {win=win|0x100;}
    if events&2 {win=win|0x200;}
    if events&4 {win=win|0x10;}
    return win;
}
fn __ws_revents(events) {
    let linux=0;
    if events&0x100 {linux=linux|1;}
    if events&0x200 {linux=linux|2;}
    if events&0x10 {linux=linux|4;}
    if events&1 {linux=linux|8;}
    if events&2 {linux=linux|16;}
    if events&4 {linux=linux|32;}
    return linux;
}
fn __ws_wait(rows,count,timeout) {
    // Linux entries are eight bytes; Win64 rows have an eight-byte SOCKET,
    // a pair of shorts and padding. Compact only live entries for WSAPoll.
    if count<0 || count>2048 || timeout>2147483647 {return -22;}
    if rows==0 && count {return -14;}
    if timeout<0 {timeout= -1;}
    let data=alloc(16+count*32);
    if data<0 {return -12;}
    let metadata=data+count*16;
    let used=0;let ready=0;let i=0;
    while i<count {
        let row=rows+i*8;
        let fd=(load64(row)<<32)>>32;
        store8(row+6,0);store8(row+7,0);
        if fd>=0 {
            let slot=__ws_pin(fd,0);
            if !slot {store8(row+6,32);ready=ready+1;}
            else {
                let out=data+used*16;
                store64(out,load64(slot));store64(out+8,__ws_events(load8(row+4)));
                store64(metadata+used*16,slot);store64(metadata+used*16+8,row);
                used=used+1;
            }
        }
        i=i+1;
    }
    let status=0;
    if ready {timeout=0;}
    if used {
        status=__ws_status(ffi_call_i32(__ws_poll,data,used,timeout,0,0,0));
    }else if timeout {ffi_call(__win_api("Sleep"),timeout,0,0,0,0,0);}
    i=0;
    while i<used {
        let events=__ws_revents(load64(data+i*16+8)>>16);
        if events {
            store8(load64(metadata+i*16+8)+6,events);
            ready=ready+1;
        }
        __ws_drop(load64(metadata+i*16));
        i=i+1;
    }
    ffi_call(__win_release,data,0,0x8000,0,0,0);
    if status<0 {return status;}
    return ready;
}

fn __ws_recvfrom(s,p,size,flags,addr,length) {
    if !addr {return __ws_status(ffi_call_i32(__ws_recv,s,p,size,flags,0,0));}
    if !length {return -14;}
    let got=ffi_call_i32(__ws_api("recvfrom"),s,p,size,flags,addr,length);
    if got<0 {return __ws_failure();}
    __ws_received(addr,length);
    return got;
}
fn __ws_io(slot,n,p,size,flags,addr,length) {
    if size<0 {return -22;}
    if !size && (n==0 || n==1) {return 0;}
    if size>0x7ffff000 {size=0x7ffff000;}
    if n==0 || n==1 {flags=0;addr=0;}
    // Linux MSG_NOSIGNAL can be dropped. MSG_DONTWAIT is valid for sockets
    // already opened in nonblocking mode. Do not silently block otherwise.
    if flags & ~0x4067 {return -95;}
    if flags&64 && !(load64(slot+8)&2048) {return -95;}
    let s=load64(slot);
    // Linux MSG_TRUNC reports a UDP datagram's original size. Winsock
    // would discard the excess and return WSAEMSGSIZE, so read it whole.
    if flags&32 {
        if n!=45 || (load64(slot+8)&15)!=2 {return -95;}
        if size<65535 {
            if !p && size {return -14;}
            let tmp=alloc(65535);
            if tmp<0 {return -12;}
            let bytes=__ws_recvfrom(s,tmp,65535,flags&7,addr,length);
            let i=0;
            while i<size && i<bytes {store8(p+i,load8(tmp+i));i=i+1;}
            ffi_call(__win_release,tmp,0,0x8000,0,0,0);
            return bytes;
        }
    }
    flags=flags&7;
    if n==1 || n==44 {
        if addr {return __ws_address(44,s,addr,length,p,size,flags);}
        return __ws_status(ffi_call_i32(__ws_send,s,p,size,flags,0,0));
    }
    return __ws_recvfrom(s,p,size,flags,addr,length);
}
fn __ws_operation(slot,n,b,c,d,e,f) {
    let s=load64(slot);
    if n==0 || n==1 || n==44 || n==45 {return __ws_io(slot,n,b,c,d,e,f);}
    if n==16 || n==72 {return __ws_control(slot,n,b,c);}
    if n==42 || n==49 {return __ws_address(n,s,b,c,0,0,0);}
    if n==43 || n==288 {
        if n==43 {d=0;}
        if d& ~0x80800 {return -22;}
        if !b {c=0;}
        if b && !c {return -14;}
        let accepted=ffi_call(__ws_api("accept"),s,b,c,0,0,0);
        if accepted== -1 {return __ws_failure();}
        __ws_received(b,c);
        return __ws_publish(accepted,d|1);
    }
    if n==48 {return __ws_status(ffi_call_i32(__ws_api("shutdown"),s,b,0,0,0,0));}
    if n==50 {return __ws_status(ffi_call_i32(__ws_api("listen"),s,b,0,0,0,0));}
    if n==51 || n==52 {
        if !b || !c {return -14;}
        let name="getsockname";
        if n==52 {name="getpeername";}
        if ffi_call_i32(__ws_api(name),s,b,c,0,0,0) {return __ws_failure();}
        __ws_received(b,c);return 0;
    }
    if n==54 || n==55 {return __ws_option(n,s,b,c,d,e);}
    return -38;
}

fn __win_socket_call(n,a,b,c,d,e,f) {
    if !__ws_table {return -100;}
    if n==7 {return __ws_wait(a,b,c);}
    if n==41 {
        if a==10 {a=23;}
        if a!=2 && a!=23 {return -97;}
        let kind=b&15;
        if kind!=1 && kind!=2 {return -94;}
        if b & ~0x8080f {return -22;}
        // WSA_FLAG_OVERLAPPED | WSA_FLAG_NO_HANDLE_INHERIT
        let socket=ffi_call(__ws_api("WSASocketW"),a,kind,c,0,0,0x81);
        return __ws_publish(socket,b);
    }
    if n==46 || n==47 || n==53 {return -38;}
    let slot=__ws_pin(a,n==3);
    if !slot {return -9;}
    if n==3 {return __ws_drop(slot);}
    let result=__ws_operation(slot,n,b,c,d,e,f);
    __ws_drop(slot);
    return result;
}

// Each lookup owns its host string, hints and result rows. The caller and
// worker hold one reference each. Cancelling drops the caller's reference
// immediately, even when the OS resolver is still blocked inside Winsock.
// The SRW lock is only held to publish state and adjust reference counts.
// token: refs, status (0 pending, -1 error, 1..16 ready), port, result ptr,
//        ADDRINFOA hints at +32, 256-byte host at +80, 16 rows at +336.
fn __ws_dns_drop(token,status) {
    __ws_acquire();
    if status {
        __ws_dns_active=__ws_dns_active-1;
        store64(token+8,status);
    }
    let remaining=load64(token)-1;
    store64(token,remaining);
    __ws_release();
    if !remaining {ffi_call(__win_release,token,0,0x8000,0,0,0);}
    return 0;
}
fn __ws_dns_worker(token,b,c,d,e,f) {
    let count=0;
    let port=load64(token+16);
    if !ffi_call_i32(__ws_api("getaddrinfo"),token+80,0,token+32,token+24,0,0) {
        let head=load64(token+24);let item=head;
        while item && count<16 {
            let family=load64(item)>>32;
            let length=load64(item+16);let addr=load64(item+32);
            if addr && ((family==2 && length==16) || (family==23 && length==28)) {
                let row=token+336+count*32;
                let i=0;
                while i<length {store8(row+i,load8(addr+i));i=i+1;}
                if family==23 {store8(row,10);}
                store8(row+2,port>>8);store8(row+3,port);
                count=count+1;
            }
            item=load64(item+40);
        }
        if head {ffi_call(__ws_api("freeaddrinfo"),head,0,0,0,0,0);}
    }
    if !count {count= -1;}
    return __ws_dns_drop(token,count);
}
fn __win_dns_start(host,port) {
    if !__ws_table || !host || port<1 || port>65535 {return 0;}
    let n=0;
    while n<256 && load8(host+n) {n=n+1;}
    if !n || n==256 {return 0;}
    let token=alloc(848);
    if token<=0 {return 0;}
    store64(token,2);store64(token+16,port);
    store64(token+40,1|(6<<32)); // SOCK_STREAM, IPPROTO_TCP
    let i=0;
    while i<n {store8(token+80+i,load8(host+i));i=i+1;}
    __ws_acquire();
    if __ws_dns_active>=64 {
        __ws_release();
        ffi_call(__win_release,token,0,0x8000,0,0,0);
        return 0;
    }
    __ws_dns_active=__ws_dns_active+1;
    __ws_release();
    let worker=native_callback(__ws_dns_worker);
    let thread=ffi_call(__win_api("CreateThread"),0,1048576,worker,token,0x10000,0);
    if !thread {__ws_dns_drop(token,-1);__ws_dns_drop(token,0);return 0;}
    __win_close(thread);
    return token;
}
// The caller owns 512 writable bytes at rows. Completed data is immutable
// and remains available until the caller releases the token exactly once.
fn __win_dns_poll(token,rows) {
    if token<=0 || rows<=0 {return -1;}
    __ws_acquire();
    let status=load64(token+8);
    __ws_release();
    if status>0 {
        let i=0;
        while i<status*32 {store64(rows+i,load64(token+336+i));i=i+8;}
    }
    return status;
}
fn __win_dns_free(token) {
    if token<=0 {return 0;}
    return __ws_dns_drop(token,0);
}
