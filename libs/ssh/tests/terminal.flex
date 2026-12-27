// Offline Linux tests. All tty and pipe I/O uses descriptors created here.
import "../terminal.flex";

fn sht_test_capture(p) {
    let out=p+1;let err=p+67;let counts=p+134;let src=p+162;
    if !sht_layout(0,0,0,0,counts) || !sht_layout(out,66,err,67,counts) {return 1;}
    if sht_layout(out,67,err,1,counts) || sht_layout(out,1,err,68,counts)
        || sht_layout(counts+15,1,0,0,counts) || sht_layout(out,-1,err,1,counts)
        || sht_layout(0,1,err,8,counts) || sht_layout(out,1,err,8,0)
        || sht_layout(0x7ffffffffffffff8,8,err,8,counts) {return 2;}
    if ssh_exec_capture(0,"",0,0,0,0,counts)!= -1 || load64(counts) || load64(counts+8)
        || ssh_exec(0,"")!= -1 || ssh_shell(0,0)!= -1 {return 3;}
    let i=0;
    while i<130 {store8(src+i,i*17);i=i+1;}
    let cap=0;
    while cap<=65 {
        cr_fill(p,0xa5,162);
        cr_clear16(counts);
        let first=cap/2;
        if !sht_append(out,cap,counts,src,first)
            || !sht_append(err,cap,counts+8,src+65,cap)
            || !sht_append(out,cap,counts,src+first,cap-first)
            || sht_append(err,cap,counts+8,src,1) {return 4;}
        if load64(counts)!=cap || load64(counts+8)!=cap
            || !crypto_equal(out,src,cap) || !crypto_equal(err,src+65,cap) {return 5;}
        store64(counts,0);
        if sht_append(out,cap,counts,src+1,cap+1) || load64(counts)!=cap
            || !crypto_equal(out,src+1,cap) || load64(counts+8)!=cap {return 6;}
        if load8(p)!=0xa5 || load8(out+cap)!=0xa5 || load8(err+cap)!=0xa5
            || load8(counts-1)!=0xa5 || load8(counts+16)!=0xa5 {return 7;}
        cap=cap+1;
    }
    if sht_keep(0x7ffffffffffffffd,0x7fffffffffffffff,32768)!=2
        || sht_keep(1,0,32768)!= -1 || sht_keep(0,8,-1)!= -1 {return 8;}
    return 0;
}

fn sht_test_slot(q) {
    if sht_interest(0,0,0,0)!=3 || sht_interest(0,0,1,0)!=1
        || sht_interest(0,0,1,1)!=5 || sht_interest(1,0,0,1)!=1
        || sht_interest(1,1,1,1) || sht_interest(0,1,0,0) {return 34;}
    cr_clear16(q);store64(q+16,1);
    if sht_fill(q,0) || sht_fill(q,32769) || !sht_fill(q,32768)
        || sht_fill(q,3) || sht_advance(q,0) || sht_advance(q,32769)
        || sht_advance(q,-11) || sht_advance(q,-4) {return 9;}
    let n=0;
    while n<32768 {
        let take=sht_limit(load64(q+8),n%151+1);
        if !sht_advance(q,take) {return 10;}
        n=n+take;
        if load64(q+8)!=32768-n || load64(q)!=n%32768 || load64(q+16)!=1 {return 11;}
    }
    if !sht_fill(q,8) || !sht_advance(q,8) || sht_advance(q,1) {return 12;}
    return 0;
}

// Shrink a blocking pipe to one page and force a short write, EAGAIN
// and EOF. Check that the open file descriptions retain their old flags.
fn sht_test_pipe(p) {
    if syscall(293,p,0x80000,0,0,0,0)!=0 {return 13;}
    let r=cr_load32le(p);let w=cr_load32le(p+4);
    let rf=syscall(72,r,3,0,0,0,0);let wf=syscall(72,w,3,0,0,0,0);
    if syscall(72,w,1031,4096,0,0,0)!=4096 || sht_enter(r,p+8)!=0 {return 14;}
    let up=p+128;let down=up+sht_slot();
    cr_clear16(up);cr_clear16(down);
    let i=0;
    while i<32768 {store8(up+24+i,i/4096+i);i=i+1;}
    if !sht_fill(up,32768) || sht_read(r,down,1)!=0 || load64(down+8) {return 15;}
    i=0;
    while i<32768 {
        sht_poll(p,r,1,1);sht_poll(p+8,w,4,1);
        if syscall(7,p,2,0,0,0,0)!=1 || sht_ready(p) || sht_ready(p+8)!=4
            || !sht_flush(up,p+8) || load64(up+8)!=32768-i-4096 {return 16;}
        if syscall(7,p,2,0,0,0,0)!=1 || sht_ready(p)!=1 || sht_ready(p+8)
            || !sht_flush(up,p+8) || load64(up+8)!=32768-i-4096
            || sht_io(w,1,p+128,1)!= -11 {return 17;}
        if i==16384 {
            rf=rf|2048;
            if !sht_set_flags(r,rf) {return 37;}
        }
        if i==28672 {
            syscall(3,w,0,0,0,0,0);
            if syscall(7,p,1,0,0,0,0)!=1 || sht_ready(p)!=17 {return 38;}
        }
        else if syscall(72,w,3,0,0,0,0)!=wf {return 35;}
        if sht_read(r,down,sht_ready(p)) || load64(down+8)!=4096
            || !crypto_equal(up+24+i,down+24,4096) || !sht_advance(down,4096)
            || syscall(72,r,3,0,0,0,0)!=rf {return 36;}
        i=i+4096;
    }
    sht_poll(p,r,1,0);
    if syscall(7,p,1,0,0,0,0)!=0 || sht_ready(p) || sht_read(r,down,16)!=1 {return 18;}
    return syscall(3,r,0,0,0,0,0);
}

// Allocate a private, non-controlling PTY. Verify binary control keys and
// newlines in both directions, a window change, and the complete restore.
fn sht_test_pty(p) {
    let m=syscall(2,"/dev/ptmx",0x80102,0,0,0,0);
    store64(p,0);
    if m<0 || sht_ioctl(m,0x40045431,p)!=0 {return 19;}
    let fd=sht_ioctl(m,0x5441,0x80102);
    if fd<0 || sht_ioctl(fd,0x5401,p+8)!=0 || sht_enter(fd,p+48)!=1 {return 20;}
    if sht_ioctl(fd,0x5401,p+128)!=0 || (load64(p+128)&0x100001fff)
        || (load64(p+136)&0x804b00000130)!=48 || load8(p+150)!=0 || load8(p+151)!=1 {return 21;}
    store64(p+176,0xff1a13110d0a0300);
    if sht_io(m,1,p+176,8)!=8 || sht_io(fd,0,p+184,8)!=8 || load64(p+184)!=load64(p+176)
        || sht_io(fd,1,p+176,8)!=8 || sht_io(m,0,p+184,8)!=8 || load64(p+184)!=load64(p+176) {return 22;}
    store64(p,43|(157<<16)|(512<<32));
    if sht_ioctl(m,0x5414,p)!=0 || sht_ioctl(fd,0x5413,p+192)!=0
        || sht_dimensions(load64(p+192))!=(43|(157<<16)) || sht_dimensions(0)!=(24|(80<<16)) {return 23;}
    if sht_ioctl(fd,0x5402,p+48)!=0 || sht_ioctl(fd,0x5401,p+128)!=0
        || !crypto_equal(p+8,p+128,36) {return 24;}
    syscall(3,fd,0,0,0,0,0);syscall(3,m,0,0,0,0,0);
    return 0;
}

fn sht_test_signals(p) {
    // Keep an unrelated signal and SIGQUIT blocked across this test.
    store64(p,0x204);
    if syscall(14,2,p,p+8,8,0,0)!=0 {return 25;}
    let g=p+32;let fd=sht_guard(g,1);
    if fd<0 || (load64(g)&0x204) || load64(g+8)!=0x204 {return 26;}
    let pid=syscall(39,0,0,0,0,0,0);
    sht_poll(p+16,fd,1,1);
    if syscall(62,pid,28,0,0,0,0)!=0 || syscall(7,p+16,1,1000,0,0,0)!=1
        || !sht_signals(g,fd) || syscall(7,p+16,1,0,0,0,0)!=0 {return 27;}
    if syscall(62,pid,15,0,0,0,0)!=0 || sht_signals(g,fd) || !sht_unguard(g,fd) {return 28;}
    if syscall(14,0,0,p+24,8,0,0)!=0 || load64(p+24)!=0x204
        || syscall(72,fd,3,0,0,0,0)!= -9 {return 29;}
    fd=sht_guard(g,0);
    if fd<0 || (load64(g)&0x8000000) || syscall(293,p+16,0,0,0,0,0)!=0 {return 30;}
    syscall(3,cr_load32le(p+16),0,0,0,0,0);
    let w=cr_load32le(p+20);
    if sht_io(w,1,p,1)!= -32 {return 31;}
    syscall(3,w,0,0,0,0,0);
    sht_unguard(g,fd);
    if syscall(14,2,p+8,p+24,8,0,0)!=0 || load64(p+24)!=0x204 {return 32;}
    return 0;
}
fn main() {
    let size=128+2*sht_slot();
    let p=cr_alloc(size);
    if !p {return 33;}
    let r=sht_test_capture(p);
    if !r {r=sht_test_slot(p);}
    if !r {r=sht_test_pipe(p);}
    if !r {r=sht_test_pty(p);}
    if !r {r=sht_test_signals(p);}
    cr_free(p,size);
    return r;
}
