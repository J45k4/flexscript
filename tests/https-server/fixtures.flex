// Public test credentials from the crypto fixtures. Never install this CA.
import "crypto/tests/fixtures/tls13.flex";
import "tls/identity.flex";

fn tsh_identity(p) {
    let n=trace_ed(p);
    if crypto_unhex("302e020100300506032b657004220420",32,p+1024,16)!=16 {return 0;}
    trace_private(p+1040);
    return tls_identity_memory(p,n,p+1024,48);
}
