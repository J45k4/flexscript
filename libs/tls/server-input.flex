// The first complete ClientHello is the only plaintext handshake input to
// the dispatcher. Preserve every handshake byte exactly once for Finished
// and (when offered) the resumption binder, regardless of record boundaries.
import "server-cache.flex";

fn tls_server_resumption(c,capacity,lifetime) {
    if !nts_mutable(c) || load64(c+64) || load64(c+80) {return nts_invalid(c);}
    let cache=nts_cache_new(capacity,lifetime);
    if !cache {return nts_invalid(c);}
    store64(c+80,cache);
    return 1;
}
fn tls_server_config_free(c) {
    if c<=0 {return 0;}
    let refs=load64(c)-1;
    if refs>0 {store64(c,refs);return 0;}
    nts_cache_free(load64(c+80));
    if load64(c+72) {tls_trust_free(load64(c+64));}
    let i=0;
    while i<load64(c+88) {
        let r=nts_route(c,i);
        if load64(r+8) {tls_identity_free(load64(r));}
        i=i+1;
    }
    if load64(c+24) {tls_identity_free(load64(c+16));}
    return cr_free(c,nts_config_size());
}
fn nts_hello_limit() {return 65536;}
fn nts_hello_storage() {return 128+nts_hello_limit()+8192;}
fn nts_seen(h) {return nts_hello(h)+nts_hello_limit();}
fn nts_hello_new(c,now) {
    if now<0 || !nts_retain(c) {return 0;}
    let h=cr_alloc(nts_hello_storage());
    if !h {return tls_server_config_free(c);}
    store64(h,c);store64(h+8,now);
    return h;
}
fn nts_hello_free(h) {
    if h<=0 {return 0;}
    tls_server_config_free(nts_config(h));
    return cr_free(h,nts_hello_storage());
}
fn nts_first_record(type,version,n,have) {
    return type==22 && version>=0x0301 && version<=0x0303 && n>0 && n<=16384
        && have>=0 && have<=nts_hello_limit()-n;
}
fn nts_need(type,body) {
    if type!=1 || body<43 || body>nts_hello_limit()-4 {return -1;}
    return 4+body;
}
fn nts_target(h) {
    if nts_hello_size(h)<4 {return 0;}
    let p=nts_hello(h);
    return nts_need(load8(p),ct13_u24(p+1));
}
fn nts_complete(h) {return nts_hello_size(h)>=4 && nts_target(h)==nts_hello_size(h);}
fn nts_fragment_size(left,n) {
    if left<1 || left>16384 || n<1 {return 0;}
    if n<left {return n;}
    return left;
}
// +112 holds the negative number of header bytes already copied, zero at
// a record boundary, or the positive payload size still to receive. A
// complete ClientHello must also end its record (RFC 8446 section 5.1).
fn nts_collect(h,p,n) {
    let at=0;
    while at<n && !nts_complete(h) {
        let left=load64(h+112);
        let have=nts_hello_size(h);
        if left<=0 {
            let hdr=h+120;
            store8(hdr-left,load8(p+at));at=at+1;
            left=left-1;
            if left== -5 {
                left=ct13_u16(hdr+3);
                if !nts_first_record(load8(hdr),ct13_u16(hdr+1),left,have) {return -1;}
            }
        }else {
            let k=nts_fragment_size(left,n-at);
            if !k {return -1;}
            cr_copy(nts_hello(h)+have,p+at,k);
            store64(h+104,have+k);at=at+k;left=left-k;
            if have+k>=4 && have+k+left>nts_target(h) {return -1;}
        }
        store64(h+112,left);
    }
    return at;
}
