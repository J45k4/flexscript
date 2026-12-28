// Configuration is frozen on first use. A listener and all its connections
// share one owner, one set of credentials and one optional resumption cache.
import "identity.flex";
import "mtls.flex";
import "hello.flex";

// Configuration words: references, sealed, default identity, owned flag,
// min/max versions, ALPN mask, require explicit SNI route, client CA store,
// owned CA flag, cache, route count, invalid flag. Routes own their names.
fn nts_routes() {return 32;}
fn nts_config_size() {return 128+280*nts_routes();}
fn nts_route(c,i) {return c+128+280*i;}
fn nts_mutable(c) {return c>0 && !load64(c+8) && !load64(c+96);}
fn nts_invalid(c) {
    // An ignored setup failure (in particular a missing client CA) must
    // never silently start a listener with a weaker policy.
    if nts_mutable(c) {store64(c+96,1);}
    return 0;
}
fn nts_version_range(low,high) {
    return low>=0x0303 && high<=0x0304 && low<=high;
}
fn tls_server_config(identity) {
    if identity<=0 || !tls_identity_kind(identity) {return 0;}
    let c=cr_alloc(nts_config_size());
    if c {
        store64(c,1);store64(c+16,identity);
        store64(c+32,0x0303);store64(c+40,0x0304);store64(c+48,3);
    }
    return c;
}
fn tls_server_config_load(cert_path,key_path) {
    let identity=tls_identity_load(cert_path,key_path);
    if !identity {return 0;}
    let c=tls_server_config(identity);
    if !c {tls_identity_free(identity);return 0;}
    store64(c+24,1);
    return c;
}
fn tls_server_versions(c,low,high) {
    if !nts_mutable(c) || !nts_version_range(low,high) {return nts_invalid(c);}
    store64(c+32,low);store64(c+40,high);
    return 1;
}
// 0 no ALPN, 1 HTTP/1.1, 2 require h2, 3 prefer h2 and permit HTTP/1.1.
fn tls_server_protocols(c,mask) {
    if !nts_mutable(c) || mask<0 || mask>3 {return nts_invalid(c);}
    store64(c+48,mask);
    return 1;
}
fn tls_server_require_sni(c,required) {
    if !nts_mutable(c) || (required!=0 && required!=1) {return nts_invalid(c);}
    store64(c+56,required);
    return 1;
}
fn nts_name_length(name) {
    if name<=0 {return 0;}
    let i=0;
    while i<254 && load8(name+i) {i=i+1;}
    return i;
}
fn nts_same_name(a,an,b,bn) {
    if an!=bn {return 0;}
    let i=0;
    while i<an {
        if x509_lower(load8(a+i))!=x509_lower(load8(b+i)) {return 0;}
        i=i+1;
    }
    return 1;
}
fn nts_add_name(c,name,identity,owned) {
    if !nts_mutable(c) || identity<=0 || !tls_identity_kind(identity) {return nts_invalid(c);}
    let n=nts_name_length(name);
    let count=load64(c+88);
    if !x509_dns(name,n,1) || count>=nts_routes() {return nts_invalid(c);}
    let i=0;
    while i<count {
        let r=nts_route(c,i);
        if nts_same_name(r+24,load64(r+16),name,n) {return nts_invalid(c);}
        i=i+1;
    }
    let r=nts_route(c,count);
    store64(r,identity);store64(r+8,owned);store64(r+16,n);
    cr_copy(r+24,name,n);store8(r+24+n,0);
    store64(c+88,count+1);
    return 1;
}
fn tls_server_add_name(c,name,identity) {return nts_add_name(c,name,identity,0);}
fn tls_server_add_files(c,name,cert_path,key_path) {
    if !nts_mutable(c) {return 0;}
    let id=tls_identity_load(cert_path,key_path);
    if !id {return nts_invalid(c);}
    if !nts_add_name(c,name,id,1) {tls_identity_free(id);return 0;}
    return 1;
}
// Exact matches take precedence over a single-label wildcard, independent
// of registration order. Strict SNI disables the default identity entirely.
fn nts_lookup(c,name,n) {
    let id=0;
    if !load64(c+56) {id=load64(c+16);}
    let i=0;
    while n && i<load64(c+88) {
        let r=nts_route(c,i);
        if x509_dns_match(r+24,load64(r+16),name,n) {
            if load8(r+24)!=42 {return load64(r);}
            id=load64(r);
        }
        i=i+1;
    }
    return id;
}
fn tls_server_client_auth(c,trust) {
    if !nts_mutable(c) || load64(c+64) || load64(c+80) || trust<=0
        || tls_trust_count(trust)<1 {return nts_invalid(c);}
    store64(c+64,trust);
    return 1;
}
fn tls_server_client_ca(c,path) {
    if !nts_mutable(c) {return 0;}
    let trust=tls_trust_file(path);
    if !tls_server_client_auth(c,trust) {tls_trust_free(trust);return 0;}
    store64(c+72,1);
    return 1;
}
fn nts_retain(c) {
    if c<=0 || load64(c+96) || (load64(c+56) && !load64(c+88))
        || load64(c)<1 || load64(c)>=2147483647 {return 0;}
    store64(c+8,1);store64(c,load64(c)+1);
    return c;
}

// Negotiated parameters followed by the immutable ClientHello handshake.
// Name and extension views refer into that handshake, including for a
// fragmented wire input. They remain valid until the version engine frees.
fn nts_config(h) {return load64(h);}
fn nts_now(h) {return load64(h+8);}
fn nts_identity(h) {return load64(h+16);}
fn nts_version(h) {return load64(h+24);}
fn nts_suite(h) {return load64(h+32);}
fn nts_scheme(h) {return load64(h+40);}
fn nts_alpn(h) {return load64(h+48);}
fn nts_group(h) {return load64(h+56);}
fn nts_share(h) {return load64(h+64);}
fn nts_sni(h) {return load64(h+72);}
fn nts_sni_size(h) {return load64(h+80);}
fn nts_reneg(h) {return load64(h+88);}
fn nts_extensions(h) {return load64(h+96);}
fn nts_hello_size(h) {return load64(h+104);}
fn nts_hello(h) {return h+128;}
fn nts_random(h) {return nts_hello(h)+6;}
fn nts_sid(h) {return nts_hello(h)+39;}
fn nts_sid_size(h) {return load8(nts_hello(h)+38);}
fn nts_max_version(h) {return load64(nts_config(h)+40);}
fn nts_trust(h) {return load64(nts_config(h)+64);}
fn nts_cache(h) {return load64(nts_config(h)+80);}
// Returns the extension header. The complete extension block has passed
// the duplicate and length checks before any version engine is invoked.
fn nts_extension(h,type) {
    let p=nts_extensions(h);
    let end=nts_hello(h)+nts_hello_size(h);
    if p<nts_hello(h) {return 0;}
    while end-p>=4 {
        let n=ct13_u16(p+2);
        if n>end-p-4 {return 0;}
        if ct13_u16(p)==type {return p;}
        p=p+4+n;
    }
    return 0;
}
