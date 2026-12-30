// Read the local Windows trust snapshot without making a network request.
import "tls/trust.flex";

fn main() {
    let t=tls_trust_system();
    let count=tls_trust_count(t);
    if count<1 || count>tt_max_count() {return 1;}
    let i=0;
    while i<count {
        let p=tls_trust_data(t,i);let n=tls_trust_size(t,i);
        if !p || !tt_frame(p,n) {return 2;}
        i=i+1;
    }
    let copy=tls_trust_der(tls_trust_data(t,0),tls_trust_size(t,0));
    tls_trust_free(t);
    if tls_trust_count(copy)!=1 {return 3;}
    tls_trust_free(copy);
    let bytes=alloc(32);
    if bytes<=0 || syscall(318,bytes,32,0,0,0,0)!=32 {return 4;}
    return syscall(11,bytes,32,0,0,0,0);
}
