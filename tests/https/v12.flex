// Test adapter for v12.py. Each pipe frame has a four-byte network-order
// length. Drive the real ClientHello and nt12_ API with no socket layer.
import "../../libs/tls/v12.flex";

fn v12_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn v12_read(p) {
    if !v12_io(0,p,4) {return 0;}
    let n=cr_load32be(p);
    if !n || n>65536 || !v12_io(0,p,n) {return 0;}
    return n;
}
fn v12_send(p,data,n) {
    cr_store32be(p,n);
    return v12_io(1,p,4) && v12_io(1,data,n);
}
fn v12_zero(p,n) {
    let i=0;
    while i<n {
        if load8(p+i) {return 0;}
        i=i+1;
    }
    return 1;
}
fn v12_rejected(s,code) {
    if nt12_failed(s) && !nt12_data_size(s) && !nt12_output_size(s) && v12_zero(s+8,4088) {return code;}
    return 99;
}
fn v12_run(s,h,p) {
    if nt12_output(s) || nt12_ready(s) || !v12_zero(nt_hello_secret(h),32)
        || !v12_send(p,nt_hello_bytes(h),nt_hello_size(h)) {return 4;}
    // Give the engine a byte at a time for the signed server flight.
    let n=v12_read(p);
    if !n {return 5;}
    let i=0;
    while i<n {
        let got=nt12_feed(s,p+i,1);
        if got<0 {return v12_rejected(s,20);}
        if got!=1 || nt12_ready(s) || nt12_data_size(s) || nt12_suite(s) || nt12_alpn(s) {return 6;}
        i=i+1;
    }
    n=nt12_output_size(s);
    if n<1 || !v12_zero(nt12_work(s),2560) || nt12_write(s,"x",1)
        || !v12_send(p,nt12_output(s),n) || !nt12_drain(s,n) {return 7;}
    // Then give it the CCS, split Finished, application and close together.
    n=v12_read(p);
    if !n {return 8;}
    let out=p+65536;
    let at=0;
    let used=3;
    while at<n {
        let got=nt12_feed(s,p+at,n-at);
        if got<0 {return v12_rejected(s,21);}
        if !got {return 9;}
        at=at+got;
        if nt12_data_size(s) {
            let size=nt12_data_size(s);
            if !nt12_write(s,nt12_data(s),size) || !nt12_consume(s,size) {return 10;}
        }
        if nt12_peer_closed(s) && (!nt12_eof(s) || !nt12_close(s)) {return 11;}
        let size=nt12_output_size(s);
        if size {
            if size>65536-used {return 12;}
            cr_copy(out+used,nt12_output(s),size);
            used=used+size;
            if !nt12_drain(s,size) {return 13;}
        }
    }
    if !nt12_peer_closed(s) || !v12_zero(nt12_tx(s),128) {return 14;}
    nt12_put16(out,nt12_suite(s));store8(out+2,nt12_alpn(s));
    if !v12_send(p,out,used) {return 15;}
    return 0;
}
fn main() {
    let p=cr_alloc(131072);
    if !p {return 1;}
    let size=v12_read(p);
    if size<=8 {return 2;}
    let trust=tls_trust_der(p+8,size-8);
    let h=nt_hello_new("localhost",9,trust,cr_load64be(p),3,0x0303,0x0304,0,29);
    let s=nt12_new(h);
    let code=3;
    if s {code=v12_run(s,h,p);}
    nt12_free(s);
    nt_hello_free(h);
    tls_trust_free(trust);
    cr_free(p,131072);
    return code;
}
