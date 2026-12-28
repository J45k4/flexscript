// CTAPHID over Linux x86-64 hidraw. The caller serializes access to a
// device. Only the optional cancellation fd remains owned by the caller.
import "../crypto/common.flex";

// Header words: owned fd, timeout ms, channel, borrowed cancellation fd,
// I/O kind (0 hidraw, 1 stream, 2 packet socket), request in flight.
// Scratch: INIT nonce at 64, timespec or two pollfd at 80, report at 96,
// staged reply at 192. A complete message fits in 57 + 128*59 bytes.
fn fh_size() {return 8192;}
fn fh_max() {return 7609;}
fn fh_report(d) {return d+96;}
fn fh_reply(d) {return d+192;}
fn fh_fd(fd) {return fd>=0 && fd<=2147483647;}
fn fh_timeout(ms) {return ms>0 && ms<=2147483647;}
fn fh_channel(cid) {return cid>0 && cid<0xffffffff;}
fn fh_live(d) {return d>0 && fh_fd(load64(d)) && fh_channel(load64(d+16));}

fn fh_detach(d) {
    let fd=load64(d);
    store64(d,-1);store64(d+16,0);
    return fd;
}
fn fh_retire(d) {
    let fd=fh_detach(d);
    if fh_fd(fd) {syscall(3,fd,0,0,0,0,0);}
    return 0;
}
fn fido_close(d) {
    if d<=0 {return 0;}
    fh_retire(d);
    return cr_free(d,fh_size());
}
fn fido_hid_cancel_fd(d,fd) {
    if !fh_live(d) || fd==load64(d) {return 0;}
    if fd!=-1 && (!fh_fd(fd) || syscall(72,fd,1,0,0,0,0)<0) {return 0;}
    store64(d+24,fd);
    return 1;
}

// One absolute CLOCK_MONOTONIC deadline in nanoseconds per operation.
// Round up only for poll, then recheck the clock after waking.
fn fh_now(d) {
    let p=d+80;
    if syscall(228,1,p,0,0,0,0)!=0 {return -1;}
    let sec=load64(p);let ns=load64(p+8);
    if sec<0 || sec>9223372035 || ns<0 || ns>=1000000000 {return -1;}
    return sec*1000000000+ns;
}
fn fh_deadline(now,ms) {
    if now<0 || !fh_timeout(ms) || now>0x7fffffffffffffff-ms*1000000 {return 0;}
    return now+ms*1000000;
}
fn fh_left(end,now) {
    if now<0 || end<=now || end-now>2147483647000000 {return 0;}
    return end-now;
}
fn fh_events(want,ready,cancel) {
    // A readable, closed or invalid cancellation fd wins even when both
    // descriptors are ready. The owner decides when to drain the signal.
    if cancel {return -3;}
    if (ready&32) || !(ready&want) {return -1;}
    return 1;
}
fn fh_wait(d,events,end) {
    let p=d+80;
    while 1 {
        let left=fh_left(end,fh_now(d));
        if !left {return -2;}
        store64(p,load64(d)|(events<<32));
        // Linux ignores a pollfd with a negative fd (-1 disables cancellation).
        store64(p+8,(load64(d+24)&0xffffffff)|(1<<32));
        let ready=syscall(7,p,2,(left+999999)/1000000,0,0,0);
        if ready>0 {
            let result=fh_events(events,(load64(p)>>48)&65535,(load64(p+8)>>48)&65535);
            if result<0 {return result;}
            if !fh_left(end,fh_now(d)) {return -2;}
            return 1;
        }
        if ready==0 {return -2;}
        if ready!=-4 {return -1;}
    }
    return -1;
}

// hidraw and packet sockets preserve report boundaries. A short packet
// cannot be completed by bytes from a different report. Stream sockets
// provide the same framing explicitly for local peers and tests.
fn fh_kind(fd,w) {
    store64(w+8,4);
    let r=syscall(55,fd,1,3,w,w+8,0); // getsockopt(SOL_SOCKET, SO_TYPE)
    if r==-88 {return 0;} // ENOTSOCK
    if r!=0 || load64(w+8)!=4 {return -1;}
    let kind=cr_load32le(w);
    if kind==1 {return 1;}
    if kind==2 || kind==5 {return 2;}
    return -1;
}
fn fh_io(d,p,n,writing) {
    let fd=load64(d);let kind=load64(d+32);
    if writing {
        if !kind {return syscall(1,fd,p,n,0,0,0);}
        return syscall(44,fd,p,n,0x4040,0,0); // MSG_NOSIGNAL | MSG_DONTWAIT
    }
    // Reserve one extra byte for hidraw so an unexpected report ID
    // cannot turn into a silently truncated, apparently valid response.
    if !kind {return syscall(0,fd,p,n+1,0,0,0);}
    if kind==2 {return syscall(45,fd,p,n,0x60,0,0);} // MSG_TRUNC | MSG_DONTWAIT
    return syscall(45,fd,p,n,64,0,0);
}
fn fh_progress(kind,left,got) {
    if got==-4 || got==-11 {return 0;}
    if got<=0 || got>left || (kind!=1 && got!=left) {return -1;}
    return got;
}
fn fh_packet(d,writing,end) {
    let p=fh_report(d);let left=65;let events=4;
    if !writing {p=p+1;left=64;events=1;}
    while left>0 {
        let ready=fh_wait(d,events,end);
        if ready<0 {return ready;}
        let k=fh_progress(load64(d+32),left,fh_io(d,p,left,writing));
        if k<0 {return -1;}
        p=p+k;left=left-k;
    }
    return 1;
}

// seq == -1 designates the initial packet. Reject an inconsistent
// cursor instead of wrapping a continuation sequence into a command.
fn fh_take(n,at,seq) {
    if n<1 || n>fh_max() || at<0 || at>=n {return 0;}
    let space=59;
    if seq==-1 {
        if at!=0 {return 0;}
        space=57;
    }else if seq<0 || seq>127 || at!=57+59*seq {return 0;}
    if n-at<space {return n-at;}
    return space;
}
fn fh_header(report,cid,cmd,n,seq) {
    store8(report,0); // Linux hidraw report number for an unnumbered interface
    crypto_wipe(report+1,64);
    cr_store32be(report+1,cid);
    if seq==-1 {
        store8(report+5,cmd);store8(report+6,n>>8);store8(report+7,n);
        return report+8;
    }
    store8(report+5,seq);
    return report+6;
}
fn fh_send(d,cmd,p,n,end) {
    let at=0;let seq=-1;
    while at<n {
        let k=fh_take(n,at,seq);
        if !k {return -1;}
        let dst=fh_header(fh_report(d),load64(d+16),cmd,n,seq);
        cr_copy(dst,p+at,k);
        let sent=fh_packet(d,1,end);
        if sent<0 {return sent;}
        store64(d+40,1);
        at=at+k;seq=seq+1;
    }
    return 1;
}

// Return 0 for traffic to ignore, -1 for a protocol error, the message
// length for a matching initial packet, or 1 for the next continuation.
// p starts at the channel, without the Linux output report number.
fn fh_accept(p,cid,cmd,nonce,cap,seq) {
    if cr_load32be(p)!=cid {return 0;}
    let tag=load8(p+4);
    if seq>=0 {
        if seq>127 || tag!=seq {return -1;}
        return 1;
    }
    // A broadcast INIT for another nonce may have extension packets.
    // Until our own INIT header arrives, none of them belong to us.
    if cmd==0x86 && tag<128 {return 0;}
    let n=load8(p+5)*256+load8(p+6);
    if cmd==0x90 && tag==0xbb && n==1 && (load8(p+7)==1 || load8(p+7)==2) {return 0;}
    if tag!=cmd {return -1;} // includes CTAPHID_ERROR
    if cmd==0x86 {
        // Multiple clients share the broadcast CID. Only our nonce binds
        // an INIT answer. Accept future extensions after the 17-byte prefix.
        if n>=8 && load64(p+7)!=nonce {return 0;}
        if n<17 || !fh_channel(cr_load32be(p+15)) || load8(p+19)!=2
            || !(load8(p+23)&4) {return -1;} // CTAPHID v2 with CAPABILITY_CBOR
    }
    if n<1 || n>fh_max() || n>cap {return -1;}
    return n;
}
fn fh_receive(d,cmd,cap,end) {
    let n=0;let at=0;let seq=-1;let p=fh_report(d)+1;
    while !n || at<n {
        let got=fh_packet(d,0,end);
        if got<0 {return got;}
        let accepted=fh_accept(p,load64(d+16),cmd,load64(d+64),cap,seq);
        if accepted<0 {return -1;}
        if accepted {
            let start=5;
            if seq==-1 {n=accepted;start=7;}
            let k=fh_take(n,at,seq);
            if !k {return -1;}
            cr_copy(fh_reply(d)+at,p+start,k);
            at=at+k;seq=seq+1;
        }
    }
    if !fh_left(end,fh_now(d)) {return -2;}
    return n;
}
fn fh_init(d) {
    let end=fh_deadline(fh_now(d),load64(d+8));
    if !end || !crypto_random(d+64,8) || fh_send(d,0x86,d+64,8,end)<0
        || fh_receive(d,0x86,fh_max(),end)<17 {return 0;}
    store64(d+16,cr_load32be(fh_reply(d)+8));
    crypto_wipe(d+40,fh_size()-40);
    return 1;
}

// Takes ownership even on failure. This constructor deliberately bypasses
// descriptor discovery. Use fido_open for a path supplied by an application.
fn fido_hid_fd(fd,timeout_ms) {
    if !fh_fd(fd) {return 0;}
    let flags=syscall(72,fd,3,0,0,0,0);
    if !fh_timeout(timeout_ms) || flags<0 || (flags&3)!=2
        || syscall(72,fd,2,1,0,0,0)<0 || syscall(72,fd,4,flags|2048,0,0,0)<0 {
        syscall(3,fd,0,0,0,0,0);return 0;
    }
    let d=cr_alloc(fh_size());
    if !d {syscall(3,fd,0,0,0,0,0);return 0;}
    store64(d,fd);store64(d+8,timeout_ms);store64(d+16,0xffffffff);
    store64(d+24,-1);store64(d+32,fh_kind(fd,d+80));
    if load64(d+32)<0 || !fh_init(d) {return fido_close(d);}
    return d;
}

fn fh_buffers(d,request,n,out,cap) {
    return n>0 && n<=fh_max() && cap>0 && cr_span(request,n) && cr_span(out,cap)
        && !cr_overlap(d,fh_size(),request,n) && !cr_overlap(d,fh_size(),out,cap);
}
// Return the complete response, including the CTAP status octet. Never
// publish a partial response. Every failed exchange retires the channel
// so that even a delayed answer to a cancelled request cannot be reused.
fn fido_hid_cbor(d,request,n,out,cap) {
    if !fh_live(d) || !fh_buffers(d,request,n,out,cap) {return -1;}
    let end=fh_deadline(fh_now(d),load64(d+8));
    let result=fh_send(d,0x90,request,n,end);
    if result>0 {result=fh_receive(d,0x90,cap,end);}
    if result>0 {
        cr_copy(out,fh_reply(d),result);
    }else {
        if load64(d+40) && (result==-2 || result==-3) {
            // Best effort, without another wait or a reply to CANCEL.
            fh_header(fh_report(d),load64(d+16),0x91,0,-1);
            fh_io(d,fh_report(d),65,1);
        }
        fh_retire(d);
    }
    crypto_wipe(d+40,fh_size()-40);
    return result;
}
