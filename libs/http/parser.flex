import "transport.flex";
import "wire.flex";
import "response.flex";

// Drive the shared decoder from the asynchronous HTTP client.
fn hc_receive_bytes(r,bytes,n) {
    let result=hc_decode_bytes(r,bytes,n);
    if load64(r)==8 {
        if load64(r+184)<=0 {return hc_fail(r,"Too many HTTP redirects");}
        if load64(r+424) || load64(r+432) || !(net_equal(load64(r+144),"GET") || load64(r+416)) {
            return hc_fail(r,"Automatic redirects require an uncredentialed GET or HEAD");
        }
        let location=load64(r+288);if !location {return hc_fail(r,"HTTP redirect has no Location");}
        let url=hc_redirect_url(r,location);if !url {return hc_fail(r,"Invalid HTTP redirect URL");}
        hc_drop_io(r);
        if !hc_url(r,url) {return hc_fail(r,"Invalid HTTP redirect or HTTPS downgrade");}
        store64(r+184,load64(r+184)-1);store64(r+176,0);
        hc_reset_response(r);if !hc_wire(r) {return hc_fail(r,"HTTP request metadata limit exceeded");}
        return hc_resolve(r);
    }
    if load64(r)==6 || load64(r)==7 {hc_drop_io(r);}
    return result;
}
fn hc_receive_step(r) {
    if !hc_ready(r,load64(r+8),load64(r+376)) {return 0;}
    let bytes=load64(r+232);let n=0;
    if load64(r+16) {n=hc_ssl(r,2,bytes,16384);if n==-2 {return 0;}}
    else {n=syscall(0,load64(r+8),bytes,16384,0,0,0);if n==-11 || n==-4 {store64(r+376,1);return 0;}}
    if n<0 {return hc_fail(r,"HTTP connection closed or TLS read failed");}
    if !n {if load64(r+256)==7 {return hc_done(r);}return hc_fail(r,"Truncated HTTP response");}
    store64(r+376,0);return hc_receive_bytes(r,bytes,n);
}
