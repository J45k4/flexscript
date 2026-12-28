// Loopback peer driver. Certificate and host name are mandatory.
import "tls";

fn echo_number(p) {
    let v=0;let i=0;
    while load8(p+i) {
        let d=load8(p+i)-48;
        if d<0 || d>9 || i>7 {return -1;}
        v=10*v+d;i=i+1;
    }
    if !i {return -1;}
    return v;
}
fn echo_roundtrip(c,p,version,suite,alpn,rotate) {
    if tls_stream_version(c)!=version || (suite && tls_stream_suite(c)!=suite)
        || tls_stream_alpn(c)!=alpn {return 10;}
    let n=49177;
    let i=0;
    while i<n {store8(p+i,i&255);i=i+1;}
    if rotate && !tls_stream_key_update(c,1) {return 11;}
    if !tls_stream_write(c,p,n) {return 12;}
    let at=0;
    while at<n {
        let k=tls_stream_read(c,p+n,767);
        if k<=0 || k>n-at || !crypto_equal(p+at,p+n,k) {return 13;}
        at=at+k;
    }
    if tls_stream_read(c,p+n,1)!=0 {return 14;}
    if tls_stream_write(c,p,1) || !tls_stream_shutdown(c) || !tls_stream_shutdown(c) {return 15;}
    return 0;
}
fn main(argc,argv) {
    if argc!=14 {return 2;}
    let t=tls_trust_file(load64(argv+8));
    if !t {return 3;}
    let port=echo_number(load64(argv+24));
    let timeout=echo_number(load64(argv+32));
    let mask=echo_number(load64(argv+40));
    let low=echo_number(load64(argv+48));
    let high=echo_number(load64(argv+56));
    let pin=echo_number(load64(argv+64));
    let group=echo_number(load64(argv+72));
    let version=echo_number(load64(argv+80));
    let suite=echo_number(load64(argv+88));
    let alpn=echo_number(load64(argv+96));
    let rotate=echo_number(load64(argv+104));
    let c=tls_open_config(load64(argv+16),port,t,timeout,mask,low,high,pin,group);
    let result=4;
    if c {
        let p=cr_alloc(50000);
        if p {result=echo_roundtrip(c,p,version,suite,alpn,rotate);}
        cr_free(p,50000);
        tls_stream_close(c);
    }
    tls_trust_free(t);
    return result;
}
