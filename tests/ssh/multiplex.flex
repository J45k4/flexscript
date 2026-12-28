// Three independent remote processes, two large streams blocked on stdin,
// and an unrelated request that must finish before either stdin is closed.
import "ssh";
import "../../libs/ssh/examples/io.flex";

fn mt_collect(s,h,expect,n,err,status,w) {
    if !ssh_channel_select(s,h) {return 0;}
    let stdout=0;let stderr=0;
    while !ssh_channel_eof(s) {
        let got=ssh_channel_read(s,w+8,32768,w);
        if got<0 {return 0;}
        if got {
            if load64(w) {
                if got>sw_len(err)-stderr || !crypto_equal(w+8,err+stderr,got) {return 0;}
                stderr=stderr+got;
            }else {
                if got>n-stdout || !crypto_equal(w+8,expect+stdout,got) {return 0;}
                stdout=stdout+got;
            }
        }
    }
    return stdout==n && stderr==sw_len(err) && ssh_channel_finish(s)
        && ssh_exit_status(s)==status && !ssh_channel_select(s,h);
}
fn mt_three(s,w) {
    let a=w+32776;let b=a+200000;let i=0;
    while i<200000 {store8(a+i,i);store8(b+i,255-i);i=i+1;}
    if !ssh_channel_exec(s,"cat; printf one >&2; exit 31") {return 11;}
    let first=ssh_channel_current(s);
    if !first || !ssh_channel_select(s,0)
        || !ssh_channel_exec(s,"printf two >&2; cat; exit 32") {return 12;}
    let second=ssh_channel_current(s);
    if second==first || !ssh_rekey(s) || !ssh_set_rekey_limit(s,65536) {return 13;}
    i=0;
    while i<200000 {
        if !ssh_channel_select(s,first) || !ssh_channel_write(s,a+i,10000)
            || !ssh_channel_select(s,second) || !ssh_channel_write(s,b+i,10000) {return 14;}
        i=i+10000;
    }
    if !ssh_channel_select(s,0)
        || ssh_exec_capture(s,"printf third; exit 33",w+16,5,0,0,w)!=33
        || load64(w)!=5 || !crypto_equal(w+16,"third",5) {return 15;}
    if !ssh_channel_select(s,first) || !ssh_channel_send_eof(s)
        || !ssh_channel_select(s,second) || !ssh_channel_send_eof(s) {return 16;}
    if !mt_collect(s,second,b,200000,"two",32,w)
        || !mt_collect(s,first,a,200000,"one",31,w) || ssh_epoch(s)<3 {return 17;}
    return 0;
}
fn mt_probe(s,w) {
    if !ssh_set_keepalive(s,100,3) {return 18;}
    let sent=0;let replies=0;let clock=sg_clock(s);
    let deadline=sn_now()+5000;
    while replies<3 {
        if !sn_left(sn_now(),deadline) || !ssh_keepalive_tick(s) {return 19;}
        let count=load64(clock+24);
        if count>sent {sent=count;}
        let ms=ssh_keepalive_wait(s,1000);if ssh_channel_queued(s) {ms=0;}
        store64(w,ssh_fd(s)|(1<<32));
        let r=syscall(7,w,1,ms,0,0,0);
        if r<0 && r!= -4 {return 20;}
        if ssh_channel_queued(s) || r>0 {
            if !ssh_channel_pump(s) {return 21;}
            if load64(clock+24)<count {replies=replies+1;}
        }
    }
    if !sent || !ssh_set_keepalive(s,0,1) || ssh_keepalive_wait(s,-1)!= -1 {return 22;}
    // An unsolicited listener must not appear when the peer disallows -R.
    if ssh_remote_listen(s,0) || ssh_exec_capture(s,"exit 0",0,0,0,0,w)!=0 {return 23;}
    return 0;
}
fn main(argc,argv) {
    if argc!=5 {return 1;}
    let s=ssh_connect_known("127.0.0.1",demo_port(load64(argv+8)),load64(argv+16),10000);
    if !s || !ssh_auth_key(s,load64(argv+24),load64(argv+32),0,0) {return 2;}
    let w=cr_alloc(432776);if !w {return 3;}
    let rc=mt_three(s,w);
    if !rc {rc=mt_probe(s,w);}
    if rc {demo_error(s,"Multiplexing failure");}
    ssh_close(s);cr_free(w,432776);return rc;
}
