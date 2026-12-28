// Standalone guard-page, framing and ownership tests. With one argument,
// serve as the native peer for tests/fido/hid.py over inherited socketpairs.
import "../device.flex";

fn fht_descriptor(w) {
    let end=w+4096;
    let hex="06d0f10901a1010920150026ff007508954081020921150026ff00750895409102c0";
    if crypto_unhex(hex,68,w,34)!=34 {return 1;}
    let i=0;
    while i<=34 {
        cr_copy(end-i,w,i);
        if fh_descriptor(end-i,i)!=(i==34) {return 2;}
        i=i+1;
    }
    // Flip a bit in every item of the standard descriptor. This includes
    // the usage page, application, both local usages, flags and both sizes.
    i=0;
    while i<34 {
        store8(w+i,load8(w+i)^1);
        if fh_descriptor(w,34) {return 3;}
        store8(w+i,load8(w+i)^1);
        i=i+1;
    }
    if fh_descriptor(w,35) || fh_descriptor(0,34) || fh_descriptor(w,4097) {return 4;}
    // Equivalent short form with inherited count and size, then extended
    // usages containing their own FIDO page. No assumptions on fixed offsets.
    if crypto_unhex("06d0f10901a101750895400920810209219102c0",40,w,64)!=20
        || !fh_descriptor(w,20) {return 5;}
    cr_copy(w+64,w,11);cr_copy(w+77,w+11,9);
    store8(w+75,0x85);store8(w+76,1);
    if fh_descriptor(w+64,22) {return 6;} // nonzero Report ID
    store8(w+76,0);if fh_descriptor(w+64,22) {return 7;}
    cr_copy(w+64,w,15);cr_copy(w+79,w+11,9);
    if fh_descriptor(w+64,24) {return 8;} // duplicate input
    store8(w+11,0xfe);if fh_descriptor(w,20) {return 9;}
    if crypto_unhex("0b0100d0f1a101750895400b2000d0f181020b2100d0f19102c0",52,w,64)!=26
        || !fh_descriptor(w,26) {return 10;}
    i=0;
    while i<26 {
        cr_copy(end-i,w,i);
        if fh_descriptor(end-i,i) {return 11;}
        i=i+1;
    }
    // Fill the largest legal descriptor with repeated Logical Minimum
    // items, followed by the extended-usage collection at the guard page.
    cr_copy(end-26,w,26);
    i=0;
    while i<4096-26 {store8(w+i,0x15);store8(w+i+1,0);i=i+2;}
    if !fh_descriptor(w,4096) {return 45;}
    return 0;
}
fn fht_limits(w) {
    if fh_path(w,-1) || fh_path(w,64) || !crypto_equal(fh_path(w,0),"/dev/hidraw0",13)
        || !crypto_equal(fh_path(w,9),"/dev/hidraw9",13)
        || !crypto_equal(fh_path(w,10),"/dev/hidraw10",14)
        || !crypto_equal(fh_path(w,63),"/dev/hidraw63",14) {return 12;}
    // Only out-of-range indices. These calls never open a device node.
    if fido_find(-1)!=-1 || fido_find(64)!=-1 || fido_open_index(-1,5)
        || fido_open_index(64,5) || fido_open(0,5) || fido_open("",5)
        || fido_hid_fd(-1,5) || fido_hid_cancel_fd(0,-1)
        || fido_hid_cbor(0,w,1,w,1)!=-1 || fido_close(0) {return 13;}
    if fh_deadline(-1,1) || fh_deadline(1,0) || fh_deadline(0,2147483648)
        || fh_deadline(0x7fffffffffffffff,1) || fh_deadline(7,2147483647)!=2147483647000007
        || fh_left(0,0) || fh_left(5,-1) || fh_left(5,5) || fh_left(5,4)!=1
        || fh_left(2147483647000001,0) {return 14;}
    if fh_events(1,1,1)!=-3 || fh_events(1,1,32)!=-3 || fh_events(1,17,0)!=1
        || fh_events(4,1,0)!=-1 || fh_events(1,33,0)!=-1 {return 15;}
    if fh_take(1,0,-2) || fh_take(0,0,-1) || fh_take(7610,0,-1)
        || fh_take(7609,57,1) || fh_take(7609,7609,128) || fh_take(57,57,0) {return 16;}
    let n=1;
    while n<=7609 {
        let at=0;let seq=-1;
        while at<n {
            let k=fh_take(n,at,seq);
            if !k || seq>127 || k>59 || (seq==-1 && k>57) || at+k>n {return 17;}
            at=at+k;seq=seq+1;
        }
        if seq!=(n+1)/59 {return 18;}
        n=n+1;
    }
    return 0;
}
fn fht_closed(fd) {return syscall(72,fd,1,0,0,0,0)==-9;}
fn fht_regular(w) {
    // A private memory file is accessible RDWR but fails HIDIOCGRAWINFO.
    // The failed path constructor must leave it empty and release the fd.
    let fd=syscall(319,"fido-hid-test",1,0,0,0,0);
    if fd<0 {return 46;}
    let p=w+32;store8(p,0);
    let v=fd;
    while v>=10 {p=p-1;store8(p,48+v%10);v=v/10;}
    p=p-1;store8(p,48+v);p=p-14;cr_copy(p,"/proc/self/fd/",14);
    let slot=syscall(2,p,0x80902,0,0,0,0);
    if slot<0 {return 47;}
    syscall(3,slot,0,0,0,0,0);
    if fido_open(p,100) || !fht_closed(slot) || syscall(8,fd,0,2,0,0,0)!=0 {return 48;}
    syscall(3,fd,0,0,0,0,0);
    return 0;
}
fn fht_ownership(w) {
    if syscall(53,1,1,0,w,0,0) {return 19;}
    let a=cr_load32le(w);let b=cr_load32le(w+4);
    if fh_probe(a,w+16) || fido_hid_fd(a+0x100000000,1) || fht_closed(a) {return 20;}
    if fido_hid_fd(a,0) || !fht_closed(a) || fido_hid_fd(b,2147483648)
        || !fht_closed(b) {return 21;}
    if syscall(53,1,1,0,w,0,0) {return 22;}
    a=cr_load32le(w);b=cr_load32le(w+4);
    let d=w+64;store64(d,a);store64(d+24,-1);
    let end=fh_deadline(fh_now(d),500);
    if !end || fh_wait(d,4,end)!=1 {return 44;}
    // No answer to INIT. A failed constructor must release its socket.
    if fido_hid_fd(a,5) || !fht_closed(a) || fht_closed(b) {return 23;}
    syscall(3,b,0,0,0,0,0);
    if syscall(53,1,1,0,w,0,0) {return 24;}
    a=cr_load32le(w);b=cr_load32le(w+4);
    syscall(3,b,0,0,0,0,0);
    // Writing to the disconnected peer must not raise SIGPIPE.
    if fido_hid_fd(a,1000) || !fht_closed(a) {return 25;}
    return 0;
}
fn fht_native(w) {
    if syscall(10,w+4096,4096,0,0,0,0)!=0 {return 26;}
    let rc=fht_descriptor(w);
    if !rc {rc=fht_limits(w);}
    if syscall(10,w+4096,4096,3,0,0,0)!=0 {return 27;}
    if !rc {rc=fht_ownership(w);}
    if !rc {rc=fht_regular(w);}
    return rc;
}

fn fht_io(write,p,n) {
    while n>0 {
        let got=syscall(write,write,p,n,0,0,0);
        if got>0 {p=p+got;n=n-got;}
        else if got!=-4 {return 0;}
    }
    return 1;
}
fn fht_arguments(d,w,fd,cancel) {
    if syscall(72,fd,1,0,0,0,0)!=1 || !(syscall(72,fd,3,0,0,0,0)&2048) {return 0;}
    if !fido_hid_cancel_fd(d,cancel) || fido_hid_cancel_fd(d,fd)
        || fido_hid_cancel_fd(d,-2) || fido_hid_cancel_fd(d,0x100000000)
        || !fido_hid_cancel_fd(d,-1) || !fido_hid_cancel_fd(d,cancel) {return 0;}
    if fido_hid_cbor(d,0,1,w,1)!=-1 || fido_hid_cbor(d,w,0,w,1)!=-1
        || fido_hid_cbor(d,w,7610,w,1)!=-1 || fido_hid_cbor(d,w,1,w,0)!=-1
        || fido_hid_cbor(d,w,1,0,1)!=-1 || fido_hid_cbor(d,d,1,w,1)!=-1
        || fido_hid_cbor(d,w,1,d+192,1)!=-1
        || fido_hid_cbor(d,w,1,0x7fffffffffffffff,1)!=-1 {return 0;}
    return fh_live(d);
}
// Big-endian fd, cancellation fd, timeout and request count. Return one
// byte indicating constructor success, then a signed size and reply per
// request. Check output canaries, scratch erasure and descriptor ownership.
fn fht_peer(w) {
    if !fht_io(0,w,16) {return 30;}
    let fd=cr_load32be(w);let cancel=cr_load32be(w+4);
    let ms=cr_load32be(w+8);let left=cr_load32be(w+12);
    let d=fido_hid_fd(fd,ms);
    store8(w,!!d);
    if !fht_io(1,w,1) {return 31;}
    if !d {
        if !fht_closed(fd) || fht_closed(cancel) {return 32;}
        return 0;
    }
    if !fht_arguments(d,w,fd,cancel) {return 33;}
    let request=w+16;let out=w+8192;
    while left>0 {
        if !fht_io(0,w,8) {return 34;}
        let n=cr_load32be(w);let cap=cr_load32be(w+4);
        if n>7609 || cap>7609 || !fht_io(0,request,n) {return 35;}
        cr_fill(out-1,165,7611);
        let result=fido_hid_cbor(d,request,n,out,cap);
        if !result || result>cap || load8(out-1)!=165 {return 36;}
        let size=0;if result>0 {size=result;}
        let i=size;
        while i<=7609 {if load8(out+i)!=165 {return 37;}i=i+1;}
        i=40;
        while i<fh_size() {if load8(d+i) {return 38;}i=i+1;}
        cr_store32be(w,result);
        if !fht_io(1,w,4) || !fht_io(1,out,size) {return 39;}
        left=left-1;
    }
    // If an exchange retired the descriptor, simulate fd reuse before
    // closing the handle. A second close of the old fd would be harmful.
    let retired=!fh_live(d);
    if retired && (!fht_closed(fd) || syscall(33,cancel,fd,0,0,0,0)!=fd) {return 40;}
    if fido_close(d) || fht_closed(fd)==retired || fht_closed(cancel) {return 41;}
    if retired {syscall(3,fd,0,0,0,0,0);}
    return 0;
}
fn main(argc,argv) {
    let w=cr_alloc(16384);
    if !w {return 42;}
    let rc=43;
    if argc==1 {rc=fht_native(w);}
    if argc==2 {rc=fht_peer(w);}
    cr_free(w,16384);
    return rc;
}
