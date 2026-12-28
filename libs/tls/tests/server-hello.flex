// Feed the real native client's offers into the server selector. All
// signatures and certificates here use deliberately public test material.
import "../server-hello.flex";
import "../../../tests/https-server/fixtures.flex";

fn tsh_reject(c,m,n) {
    let h=nts_hello_new(c,1800000000);
    if !h {return 0;}
    let ok=!nts_parse(h,m,n);
    nts_hello_free(h);
    return ok;
}
fn tsh_policy(c,trust,version,group,mask) {
    let cl=nt_hello_new("SeRvEr.TeSt",11,trust,1800000000,mask,version,version,0,group);
    let h=nts_hello_new(c,1800000000);
    if !cl || !h {return 1;}
    let m=nt_hello_bytes(cl);let n=nt_hello_size(cl);
    if !nts_parse(h,m,n) || nts_version(h)!=version || nts_scheme(h)!=0x0807
        || nts_sni_size(h)!=11 || !crypto_equal(nts_sni(h),"SeRvEr.TeSt",11)
        || nts_sid_size(h)!=32 || !crypto_equal(nts_random(h),nt_hello_random(cl),32)
        || !crypto_equal(nts_sid(h),nt_hello_sid(cl),32) {return 2;}
    if nts_alpn(h)!=(mask-(mask==3)) {return 3;}
    if version==0x0304 {
        if nts_group(h)!=group || !nts_share(h) || nts_suite(h)!=0x1303 {return 4;}
    }else if !nts_reneg(h) || nts_group(h)!=29 || nts_share(h) || nts_suite(h)!=0xcca9 {return 5;}
    let groups=nts_extension(h,10)-nts_hello(h);
    let ext=nts_extensions(h)-nts_hello(h);
    // Duplicate an existing extension id, then truncate the declared vector.
    ct13_put16(m+groups,13);
    if !tsh_reject(c,m,n) {return 6;}
    ct13_put16(m+groups,10);
    store8(m+groups+5,3);
    if !tsh_reject(c,m,n) {return 7;}
    store8(m+groups+5,4);
    if version==0x0303 {
        let ems=nts_extension(h,23)-nts_hello(h);
        ct13_put16(m+ems,0xeeef);
        if !tsh_reject(c,m,n) {return 8;}
        ct13_put16(m+ems,23);
    }else {
        let share=nts_extension(h,51)-nts_hello(h);
        ct13_put16(m+share+6,25);
        if !tsh_reject(c,m,n) {return 9;}
        ct13_put16(m+share+6,group);
    }
    if tsh_reject(c,m,n) || !tsh_reject(c,m,n-1) {return 10;}
    ct13_put16(m+ext-2,n-ext+1);
    if !tsh_reject(c,m,n) {return 11;}
    nt_hello_free(cl);nts_hello_free(h);
    return 0;
}
fn tsh_fragments(c,t,p) {
    let cl=nt_hello_new("server.test",11,t,1800000000,3,771,772,0,29);
    let h=nts_hello_new(c,1800000000);
    if !cl || !h {return 20;}
    let m=nt_hello_bytes(cl);let n=nt_hello_size(cl);
    let i=0;
    while i<n {
        store8(p,22);ct13_put16(p+1,0x0301);ct13_put16(p+3,1);store8(p+5,load8(m+i));
        let j=0;
        while j<6 {
            let count=1;
            if i==n-1 && j==5 {count=9;} // next record stays with the caller
            if nts_complete(h) || nts_collect(h,p+j,count)!=1 {return 21;}
            j=j+1;
        }
        i=i+1;
    }
    if !nts_complete(h) || !crypto_equal(nts_hello(h),m,n) || !nts_negotiate(h)
        || nts_version(h)!=772 || nts_collect(h,p,9)!=0 {return 22;}
    nts_hello_free(h);
    h=nts_hello_new(c,1800000000);
    if !h {return 23;}
    ct13_put16(p+3,n+1);cr_copy(p+5,m,n);
    if nts_collect(h,p,n+6)!= -1 {return 24;}
    nts_hello_free(h);
    h=nts_hello_new(c,1800000000);
    store8(p,23);
    if !h || nts_collect(h,p,5)!= -1 {return 25;}
    nts_hello_free(h);nt_hello_free(cl);
    return 0;
}
fn tsh_config(id,t,p) {
    let c=tls_server_config(id);
    let other=tsh_identity(p);
    if !c || !other || !tls_server_add_name(c,"*.unit.test",id)
        || !tls_server_add_name(c,"ALPHA.unit.test",other) || !tls_server_require_sni(c,1) {return 30;}
    if nts_lookup(c,"alpha.UNIT.test",15)!=other || nts_lookup(c,"beta.unit.test",14)!=id
        || nts_lookup(c,0,0) || nts_lookup(c,"x.y.unit.test",13) || nts_lookup(c,"unit.test",9) {return 31;}
    if tls_server_add_name(c,"alpha.unit.test",id) || nts_hello_new(c,1) {return 32;}
    tls_server_config_free(c);tls_identity_free(other);
    c=tls_server_config(id);
    if !tls_server_client_auth(c,t) || tls_server_resumption(c,8,90) || nts_hello_new(c,1) {return 33;}
    tls_server_config_free(c);
    c=tls_server_config(id);
    if !tls_server_resumption(c,8,90) || tls_server_client_auth(c,t) || nts_hello_new(c,1) {return 34;}
    tls_server_config_free(c);
    c=tls_server_config(id);
    if tls_server_client_auth(c,0) || nts_hello_new(c,1) {return 35;}
    tls_server_config_free(c);
    c=tls_server_config(id);
    if !tls_server_protocols(c,2) || !tls_server_versions(c,772,772) {return 36;}
    let cl=nt_hello_new("server.test",11,t,1800000000,1,771,772,0,29);
    if !cl || !tsh_reject(c,nt_hello_bytes(cl),nt_hello_size(cl)) || tls_server_protocols(c,1) {return 37;}
    nt_hello_free(cl);tls_server_config_free(c);
    return 0;
}
fn main() {
    let p=cr_alloc(8192);if !p {return 40;}
    let id=tsh_identity(p);
    let t=tls_trust_der(p,trace_root(p));
    let c=tls_server_config(id);
    if !id || !t || !c {return 41;}
    let rc=tsh_config(id,t,p);
    let mask=0;
    while !rc && mask<4 {
        rc=tsh_policy(c,t,771,29,mask);
        if !rc {rc=tsh_policy(c,t,772,29,mask);}
        if !rc {rc=tsh_policy(c,t,772,23,mask);}
        mask=mask+1;
    }
    if !rc {rc=tsh_fragments(c,t,p);}
    tls_server_config_free(c);tls_trust_free(t);tls_identity_free(id);cr_free(p,8192);
    return rc;
}
