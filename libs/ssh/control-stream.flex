// Adapt FS1 data records to SFTP's ordered byte stream. SFTP message
// boundaries can cross records, and one record can hold several replies.
// This module has no channel or local file dependencies.
import "control-record.flex";
import "net.flex";

// fd, received offset, remaining bytes, clock/poll, independent send and
// receive records. A pipelined WRITE must not overwrite an unread reply.
fn sctl_stream_bytes() {return 40+2*32776;}
fn sctl_stream_new(fd) {
    let v=cr_alloc(sctl_stream_bytes());
    if !v {sn_close(fd);return 0;}
    store64(v,fd);return v;
}
fn sctl_stream_send(v,p,n,end) {
    let fd=load64(v);let buf=v+40;
    let kind=4;if !n {kind=5;}
    let size=sctl_header(buf,kind,n);if !size {return 0;}
    if n {cr_copy(buf+8,p,n);}
    while sn_left(sn_clock(v+24),end) {
        let r=sctl_send(fd,buf,size);
        if r {return r==1;}
        if !sn_poll(fd,4,end,v+24) {return 0;}
    }
    return 0;
}
fn sctl_stream_write(v,p,n) {
    let end=sn_deadline(sn_clock(v+24),30000);
    while n>0 {
        let size=n;if size>32768 {size=32768;}
        if !sctl_stream_send(v,p,size,end) {return 0;}
        p=p+size;n=n-size;
    }
    return 1;
}
fn sctl_stream_recv(v,end) {
    let fd=load64(v);let buf=v+40+32776;
    while sn_left(sn_clock(v+24),end) {
        let n=sctl_recv(fd,buf,32776);
        if n {
            let kind=sctl_frame(buf,n);
            if kind==6 || kind==7 {
                store64(v+8,0);store64(v+16,n-8);
            }
            return kind;
        }
        if !sn_poll(fd,1,end,v+24) {return 0;}
    }
    return 0;
}
fn sctl_stream_part(at,left,n) {
    if at<0 || at>=32768 || left<=0 || left>32768-at || n<=0 {return 0;}
    if n>left {return left;}
    return n;
}
fn sctl_stream_take(v,p,n,stream) {
    let buf=v+40+32776;
    let at=load64(v+8);let left=load64(v+16);
    n=sctl_stream_part(at,left,n);if !n {return -1;}
    cr_copy(p,buf+8+at,n);store64(stream,load8(buf+3)-6);
    store64(v+8,at+n);store64(v+16,left-n);
    return n;
}
fn sctl_stream_read(v,p,n,stream) {
    if !load64(v+16) {
        let kind=sctl_stream_recv(v,sn_deadline(sn_clock(v+24),30000));
        if kind!=6 && kind!=7 {return -1;}
    }
    return sctl_stream_take(v,p,n,stream);
}
// SFTP has no outstanding replies on a clean close. Reject trailing
// stdout, unbounded diagnostics, missing status and nonzero exit.
fn sctl_stream_finish(v) {
    let end=sn_deadline(sn_clock(v+24),30000);
    if load64(v+16) || !sctl_stream_send(v,0,0,end) {return 0;}
    let budget=65536;
    while 1 {
        let kind=sctl_stream_recv(v,end);
        if kind==8 {return cr_load32be(v+40+32776+8)==0;}
        if kind!=7 || load64(v+16)>budget {return 0;}
        budget=budget-load64(v+16);store64(v+16,0);
    }
    return 0;
}
fn sctl_stream_close(v,ok) {
    let clean=ok && sctl_stream_finish(v);
    if sn_close(load64(v)) {clean=0;}
    cr_free(v,sctl_stream_bytes());
    return clean;
}
