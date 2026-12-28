// The launcher supplies a DER root on fd 0 and a connected socket as fd 1.
// This entry point needs no permissions to open files or create sockets.
import "tls";

fn attach_root(p) {
    let n=0;
    while n<4096 {
        let got=syscall(0,0,p+n,4096-n,0,0,0);
        if got>0 {n=n+got;}
        else if !got {return tls_trust_der(p,n);}
        else if got!= -4 {return 0;}
    }
    return 0;
}
fn attach_run(t,p,mode) {
    let host="localhost";
    if mode==1 {host="other.localhost";}
    let trust=t;
    if mode==2 {trust=0;}
    let c=tls_stream_attach(1,host,trust,5000,1);
    if mode==1 || mode==2 || mode==4 {
        if c {tls_stream_close(c);return 1;}
    }else {
        if !c || tls_stream_alpn(c)!=1 || !tls_stream_version(c) || !tls_stream_suite(c) {return 2;}
        if tls_stream_timeout(c,0) || !tls_stream_timeout(c,5000) || tls_stream_read(c,p,0)!= -1
            || tls_stream_write(c,0,1) || !tls_stream_write(c,0,0) {return 3;}
        if !tls_stream_write(c,"hello",5) {return 4;}
        let i=0;
        while i<5 {
            if tls_stream_read(c,p+i,1)!=1 {return 5;}
            i=i+1;
        }
        if !crypto_equal(p,"world",5) {return 6;}
        let final=tls_stream_read(c,p,1);
        if mode==3 {
            if final!= -1 || tls_stream_version(c) || tls_stream_write(c,"x",1) {return 7;}
        }else if final || !tls_stream_shutdown(c) || !tls_stream_shutdown(c) {return 8;}
        tls_stream_close(c);
    }
    // Success and every failure path consume the supplied descriptor.
    if syscall(72,1,3,0,0,0,0)!= -9 {return 9;}
    return 0;
}
fn main(argc,argv) {
    if argc!=2 {return 10;}
    let p=cr_alloc(4096);if !p {return 11;}
    let t=attach_root(p);if !t {return 12;}
    let code=attach_run(t,p,load8(load64(argv+8))-48);
    tls_trust_free(t);cr_free(p,4096);
    return code;
}
