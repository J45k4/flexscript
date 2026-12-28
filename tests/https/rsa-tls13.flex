// Pipe adapter for the RSA CertificateVerify negotiation test. The peer
// accepts the first X25519 share and sends one complete server flight.
import "../../libs/tls/client.flex";

fn tr13_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!=-4 {return 0;}
    }
    return 1;
}
fn tr13_frame(p) {
    if !tr13_io(0,p,4) {return 0;}
    let n=cr_load32be(p);
    if n>65536 || !tr13_io(0,p,n) {return 0;}
    return n;
}
fn tr13_flush(s) {
    let n=tls_client_output_size(s);
    return n && tr13_io(1,tls_client_output(s),n) && tls_client_drain(s,n);
}
fn tr13_exchange(s,p) {
    if !s {return 3;}
    // Length-prefix ClientHello. The remaining output consists of raw
    // TLS records through the first application write.
    cr_store32be(p,tls_client_output_size(s));
    if !tr13_io(1,p,4) || !tr13_flush(s) {return 4;}
    let n=tr13_frame(p);
    if !n || tls_client_feed(s,p,n)!=n || !tr13_flush(s) {return 5;}
    if tls_client_version(s)!=0x0304 || !tls_client_write(s,"hello rsa",9) || !tr13_flush(s) {return 6;}
    return 0;
}
fn main() {
    let p=cr_alloc(65536);if !p {return 1;}
    let n=tr13_frame(p);
    if n<=8 {return 2;}
    let t=tls_trust_der(p+8,n-8);
    if !t {return 2;}
    let s=tls_client_config("localhost",9,t,cr_load64be(p),0,0x0304,0x0304,0,29);
    let code=tr13_exchange(s,p);
    tls_client_free(s);
    tls_trust_free(t);
    cr_free(p,65536);
    return code;
}
