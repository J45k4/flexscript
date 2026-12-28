import "control-wire.flex";

// No reads from stdin until an authenticated, matching master accepts the
// command. One deadline covers both handshake directions and EINTR.
fn sctl_ack(p,fd,sig,kind,frame,size) {
    let deadline=sn_deadline(sn_clock(p),15000);
    let sent=0;
    while 1 {
        let ms=sn_left(sn_clock(p),deadline);if !ms {return 0;}
        let event=4;if sent {event=1;}
        sht_poll(p,fd,event,1);sht_poll(p+8,sig,1,sig>=0);
        let r=syscall(7,p,2,ms,0,0,0);
        if r!= -4 {
            if r<=0 || sht_ready(p+8) || !(sht_ready(p)&event) {return 0;}
            if sent {
                let n=sctl_recv(fd,frame,8);
                if n {return n==8 && sctl_frame(frame,n)==128+kind;}
            }else {
                sent=sctl_send(fd,frame,size);
                if sent<0 {return 0;}
            }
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
// One bounded stdin slot plus two output slots. A partial write to a pipe
// must not block stdin or let two records for the same stream overtake.
fn sctl_bridge(p,fd,sig) {
    let input=p+256;let first=input+sht_slot();let second=first+sht_slot();
    cr_clear32(input);cr_clear32(first);cr_clear32(second);
    let eof=0;let sent=0;let status= -2;
    while 1 {
        if !load64(first+8) && load64(second+8) {
            let tmp=first;first=second;second=tmp;
        }
        // A signal exit or missing status is a failure, but previously
        // validated stdout and stderr must still reach the local pipes.
        if status!= -2 && !load64(first+8) {return status;}
        let read=status== -2 && !load64(second+8);
        let write=status== -2 && !sent && (eof || load64(input+8));
        sht_poll(p,sig,1,1);
        sht_poll(p+8,fd,read|(write<<2),read || write);
        sht_poll(p+16,0,1,status== -2 && !sent && !write);
        sht_poll(p+24,1+load64(first+16),4,load64(first+8));
        sht_poll(p+32,1+load64(second+16),4,load64(second+8) && load64(first+16)!=load64(second+16));
        let ready=syscall(7,p,5,-1,0,0,0);
        if ready!= -4 {
            if ready<=0 || sht_ready(p) || !sht_flush(first,p+24) || !sht_flush(second,p+32) {return -1;}
            let events=sht_ready(p+8);
            if events&32 {return -1;}
            if read && (events&25) {
                let dst=first;if load64(first+8) {dst=second;}
                status=sctl_output(fd,dst);
            }
            // A short-lived command can close while stdin is still flowing.
            // Drain the already queued data and status even after EPIPE.
            if status== -2 && !sent {
                if events&24 {sent=1;}
                else if write && (events&4) {
                    let r=sctl_input(fd,input,eof);
                    if r== -1 {return -1;}
                    if r== -2 || (r>0 && eof) {sent=1;}
                }else if sht_ready(p+16) {
                    eof=sht_read(0,input,sht_ready(p+16));
                    if eof<0 {return -1;}
                }
            }
        }
    }
    return -1;
}
fn sctl_call(path,kind,host,port,user,command) {
    let bytes=768+32+sctl_max();
    if kind==1 {bytes=768+3*sht_slot();}
    let w=cr_alloc(bytes);if !w {return -1;}
    let p=w+512;let q=w+768;
    let size=sctl_request(q,kind,host,port,user,command);
    let status= -1;let sig= -1;
    if size && kind==1 {sig=sht_guard(p+64,0);}
    if size && (kind!=1 || sig>=3) {
        let fd=sctl_connect(w,path);
        if fd>=0 {
            if sctl_ack(p,fd,sig,kind,q+32,size) {
                status=0;
                if kind==1 {status=sctl_bridge(p,fd,sig);}
            }
            sn_close(fd);
        }
    }
    if sig>=0 && !sht_unguard(p+64,sig) {status= -1;}
    cr_free(w,bytes);return status;
}
fn ssh_control_exec(path,host,port,user,command) {return sctl_call(path,1,host,port,user,command);}
fn ssh_control_check(path,host,port,user) {return sctl_call(path,2,host,port,user,"")==0;}
fn ssh_control_stop(path,host,port,user) {return sctl_call(path,3,host,port,user,"")==0;}
