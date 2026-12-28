import "control-wire.flex";
import "sftp.flex";

// No stdin or terminal changes until the matching master accepts. One
// deadline covers both handshake directions and EINTR. A successful ADD
// returns the assigned port, all other acknowledgements return 1.
fn sctl_ack(p,fd,sig,kind,frame,size) {
    let deadline=sn_deadline(sn_clock(p),15000);
    let sent=0;let cap=8;if kind==14 {cap=12;}
    while 1 {
        let ms=sn_left(sn_clock(p),deadline);if !ms {return 0;}
        let event=4;if sent {event=1;}
        sht_poll(p,fd,event,1);sht_poll(p+8,sig,1,sig>=0);
        let r=syscall(7,p,2,ms,0,0,0);
        if r!= -4 {
            if r<=0 || (sht_ready(p+8) && !sht_signals(p+64,sig)) {return 0;}
            if sht_ready(p)&event {
                if sent {
                    let n=sctl_recv(fd,frame,cap);
                    if n {
                        if n!=cap || sctl_frame(frame,n)!=128+kind {return 0;}
                        if kind!=14 {return 1;}
                        let port=cr_load32be(frame+8);
                        if !sg_port_ok(port) {return 0;}
                        return port;
                    }
                }else {
                    sent=sctl_send(fd,frame,size);
                    if sent<0 {return 0;}
                }
            }else if sht_ready(p)&56 {return 0;}
        }
    }
    return 0;
}

// Reserve the stream word of a terminal slot for the wire header, then
// replace it with a local stream index only after validating the frame.
// -2 means no terminal status yet, -1 rejects a malformed reply or EOF.
fn sctl_deliver(q,n) {
    let kind=sctl_frame(q+16,n);
    if kind==8 {return cr_load32be(q+24);}
    if (kind!=6 && kind!=7) || !sht_fill(q,n-8) {return -1;}
    store64(q+16,kind-6);return -2;
}
fn sctl_output(fd,q) {
    let n=sctl_recv(fd,q+16,32776);
    // Linux signals ECONNRESET *before* queued sequenced packets if the
    // master closed with stdin still unread. Drain that queue once. Only
    // a well-formed status record can make command completion successful.
    if n== -104 {n=sctl_recv(fd,q+16,32776);}
    if !n {return -2;}
    return sctl_deliver(q,n);
}
fn sctl_input(fd,q,eof) {
    let kind=4;if eof {kind=5;}
    let size=sctl_header(q+16,kind,load64(q+8));
    if !size {return -1;}
    let sent=sctl_send(fd,q+16,size);
    if sent>0 {store64(q+8,0);}
    return sent;
}
fn sctl_resize(fd,p,size) {
    cr_store32be(p+8,size>>16);cr_store32be(p+12,size&65535);
    return sctl_send(fd,p,sctl_header(p,12,8));
}
// One bounded stdin slot plus two output slots. A partial write to a pipe
// must not block stdin or let two records for the same stream overtake.
fn sctl_stdio(p,fd,sig,size) {
    let input=p+256;let first=input+sht_slot();let second=first+sht_slot();
    cr_clear32(input);cr_clear32(first);cr_clear32(second);
    let eof=0;let stopped=0;let status= -2;let current=size;
    while 1 {
        if !load64(first+8) && load64(second+8) {
            let tmp=first;first=second;second=tmp;
        }
        // A signal exit or missing status is a failure, but previously
        // validated stdout and stderr must still reach the local pipes.
        if status!= -2 && !load64(first+8) {return status;}
        let read=status== -2 && !load64(second+8);
        let write=status== -2 && !stopped && (current!=size || eof==1 || load64(input+8));
        sht_poll(p,sig,1,1);
        sht_poll(p+8,fd,read|(write<<2),read || write);
        sht_poll(p+16,0,1,status== -2 && !stopped && !eof && !load64(input+8));
        sht_poll(p+24,1+load64(first+16),4,load64(first+8));
        sht_poll(p+32,1+load64(second+16),4,load64(second+8) && load64(first+16)!=load64(second+16));
        let wait= -1;if size && !stopped && status== -2 {wait=500;}
        let ready=syscall(7,p,5,wait,0,0,0);
        if ready!= -4 {
            if ready<0 || (sht_ready(p) && !sht_signals(p+64,sig))
                || !sht_flush(first,p+24) || !sht_flush(second,p+32) {return -1;}
            let events=sht_ready(p+8);
            if events&32 {return -1;}
            if read && (events&25) {
                let dst=first;if load64(first+8) {dst=second;}
                status=sctl_output(fd,dst);
            }
            // A short-lived command can close while stdin is still flowing.
            // Drain the already queued data and status even after EPIPE.
            if events&24 {stopped=1;}
            if status== -2 && !stopped {
                if write && (events&4) {
                    let r=0;
                    if current!=size {
                        r=sctl_resize(fd,p+48,current);
                        if r>0 {size=current;}
                    }else {
                        r=sctl_input(fd,input,eof);
                        if r>0 && eof {eof=2;}
                    }
                    if r== -1 {return -1;}
                    if r== -2 {stopped=1;}
                }
                if !stopped && sht_ready(p+16) {
                    eof=sht_read(0,input,sht_ready(p+16));
                    if eof<0 {return -1;}
                }
                // A redirected stdin can reach EOF while a PTY still
                // needs resize notifications. Coalesce obsolete sizes.
                if size {current=sht_size(p+40);}
            }
        }
    }
    return -1;
}
fn sctl_bridge(p,fd,sig) {return sctl_stdio(p,fd,sig,0);}

// The socket workspace can hold saved termios once connect has released
// both pinned descriptors. A tunnel group hands over its existing socket.
fn sctl_terminal(path,host,port,user,command,term,t) {
    if command<0 || term<0 || (command && !load8(command)) {return -1;}
    let kind=1;
    if !command {kind=9;command="";}
    if term {kind=10;}
    let bytes=768+3*sht_slot();
    let w=cr_alloc(bytes);if !w {return -1;}
    let p=w+512;let q=w+768;let status= -1;
    let sig=sht_guard(p+64,term!=0);
    if sig>=3 {
        let size=0;if term {size=sht_size(p+40);}
        let n=sctl_build(q,kind,host,port,user,command,term,size);
        if n {
            let fd= -1;
            if t {fd=load64(t);store64(t,-1);}
            else {fd=sctl_connect(w,path);}
            if fd>=0 {
                if sctl_ack(p,fd,sig,kind,q+32,n) && sht_signals(p+64,sig) {
                    let raw=0;if term {raw=sht_enter(0,w);}
                    if raw>=0 {status=sctl_stdio(p,fd,sig,size);}
                    if raw>0 && sht_ioctl(0,0x5402,w)!=0 {status= -1;}
                }
                sn_close(fd);
            }
        }
    }
    if sig>=0 && !sht_unguard(p+64,sig) {status= -1;}
    cr_free(w,bytes);return status;
}
fn ssh_control_terminal(path,host,port,user,command,term) {
    return sctl_terminal(path,host,port,user,command,term,0);
}
fn ssh_control_exec(path,host,port,user,command) {
    if !command {return -1;}
    return ssh_control_terminal(path,host,port,user,command,0);
}

// A request with no command or terminal fits in 534 bytes.
fn sctl_open(path,kind,host,port,user) {
    let w=cr_alloc(1120);if !w {return -1;}
    let q=w+528;
    let n=sctl_request(q,kind,host,port,user,"");
    let fd= -1;
    if n {
        fd=sctl_connect(w,path);
        if fd>=0 && !sctl_ack(w+512,fd,-1,kind,q+32,n) {sn_close(fd);fd= -1;}
    }
    cr_free(w,1120);return fd;
}
fn sctl_once(path,kind,host,port,user) {
    let fd=sctl_open(path,kind,host,port,user);
    if fd<0 {return 0;}
    sn_close(fd);return 1;
}
fn ssh_control_check(path,host,port,user) {return sctl_once(path,2,host,port,user);}
fn ssh_control_stop(path,host,port,user) {return sctl_once(path,3,host,port,user);}

fn ssh_control_sftp_open(path,host,port,user) {
    let fd=sctl_open(path,11,host,port,user);
    if fd<0 {return 0;}
    let v=sctl_stream_new(fd);if !v {return 0;}
    let f=cr_alloc(sf_context_size());
    if f {
        store64(f+152,v);
        if sf_negotiate(f) {return f;}
        cr_free(f,sf_context_size());
    }
    sctl_stream_close(v,0);return 0;
}
