// Public Ed25519 fixtures from the offline PKI generator. The client
// has a nonempty directory Name, clientAuth, digitalSignature and no SAN.
import "../mtls.flex";

fn ntsm_test_root(p) {
    return crypto_unbase64("MIIBWDCCAQqgAwIBAgIBZDAFBgMrZXAwFzEVMBMGA1UEAwwMbVRMUyBUZXN0IENBMB4XDTI1MDEwMTAwMDAwMFoXDTMwMDEwMTAwMDAwMFowFzEVMBMGA1UEAwwMbVRMUyBUZXN0IENBMCowBQYDK2VwAyEAhy6AuqVszfN4l/L8N2E9pOxCj2XHTjaQOsas+GqOEuKjezB5MBIGA1UdEwEB/wQIMAYBAf8CAQAwDgYDVR0PAQH/BAQDAgEGMB0GA1UdDgQWBBR+dBwor2Z/JL6R/nb71dI024BIyTAfBgNVHSMEGDAWgBR+dBwor2Z/JL6R/nb71dI024BIyTATBgNVHSUEDDAKBggrBgEFBQcDAjAFBgMrZXADQQB8c6jK6bIwe46FrjquWwcGtXE8wyDeg/N6FHp4lUMF627HUxq/L3Ri9jT2JZcqznzMiXw04lN1mxfWKjPd+30L",464,p,512);
}
fn ntsm_test_leaf(p) {
    return crypto_unbase64("MIIBUTCCAQOgAwIBAgIBZTAFBgMrZXAwFzEVMBMGA1UEAwwMbVRMUyBUZXN0IENBMB4XDTI1MDEwMTAwMDAwMFoXDTMwMDEwMTAwMDAwMFowFjEUMBIGA1UEAwwLVGVzdCBjbGllbnQwKjAFBgMrZXADIQC8OjHgVu/Aoapo69Nx+rqc4oGQkzUojXZlJEkjfqPQmaN1MHMwDAYDVR0TAQH/BAIwADAOBgNVHQ8BAf8EBAMCB4AwHQYDVR0OBBYEFEYJSsr4J7uM7VB0W2SJhky4gckzMB8GA1UdIwQYMBaAFH50HCivZn8kvpH+dvvV0jTbgEjJMBMGA1UdJQQMMAoGCCsGAQUFBwMCMAUGAytlcANBAJYtUsm7KsctofqytIl4lpgJ3AtYaCTwSOjNOgFy6oRrTz1U8ExmHhFovxByrvIdC9nTzHSta+Uj58G7hrauEQc=",456,p,512);
}

fn ntsm_test_request(p) {
    let ref=p+128;
    cr_fill(p,165,64);cr_fill(ref,165,64);
    if nts_mtls_request(0x0302,p,64) || nts_mtls_request(0x0303,p,30) ||
       nts_mtls_request(0x0304,p,52) || nts_mtls_request(0x0304,0,53) ||
       nts_mtls_request(0x0303,p,-1) || nts_mtls_request(0x0303,0x7ffffffffffffff0,31) ||
       !crypto_equal(p,ref,64) {return 1;}
    if crypto_unhex("0d00001b020140001404030503060308070804080508060401050106010000",62,ref+1,31)!=31 ||
       nts_mtls_request(0x0303,p+1,31)!=31 || !crypto_equal(p,ref,64) {return 2;}
    if crypto_unhex("0d00003100002e000d0010000e04030503060308070804080508060032001600140403050306030807080408050806040105010601",106,ref+1,53)!=53 ||
       nts_mtls_request(0x0304,p+1,53)!=53 || !crypto_equal(p,ref,64) {return 3;}
    return 0;
}

fn ntsm_test_wire(version,p,leaf,n) {
    let at=7;let size=n+10;
    if version==0x0304 {
        at=8;size=n+13;
        store8(p+4,0);
        ct13_put16(p+size-2,0);
    }
    cr_store32be(p,0x0b000000+size-4);
    ct13_put24(p+at-3,size-at);
    ct13_put24(p+at,n);
    cr_copy(p+at+3,leaf,n);
    return size;
}

fn ntsm_test_chain(chain,t,key,blank) {
    let now=1800000000;
    cr_fill(key,165,1088);
    if tls_verify_client_chain(chain,0,t,now,key) || tls_verify_client_chain(chain,17,t,now,key) ||
       tls_verify_client_chain(0,1,t,now,key) || tls_verify_client_chain(chain,1,0,now,key) ||
       tls_verify_client_chain(chain,1,t,now,0) || tls_verify_client_chain(chain,1,t,now,chain) ||
       tls_verify_client_chain(chain,1,t,now,tls_trust_data(t,0)) ||
       tls_verify_client_chain(chain,1,t,now,load64(chain)) ||
       tls_verify_chain(chain,1,t,"client.test",11,now,key) || !crypto_equal(key,blank,1088) {return 4;}
    if !tls_verify_client_chain(chain,1,t,now,key) || tls_verify_key_type(key)!=4 {return 5;}
    return 0;
}

fn ntsm_test_certificate(version,p,n,t,key,blank,ref) {
    let fp=key+1088;
    let now=1800000000;
    cr_fill(key-1,165,1122);
    if nts_mtls_certificate(0x0302,p,n,t,now,key,fp) ||
       nts_mtls_certificate(version,0,n,t,now,key,fp) ||
       nts_mtls_certificate(version,p,1048577,t,now,key,fp) ||
       nts_mtls_certificate(version,p,n,0,now,key,fp) ||
       nts_mtls_certificate(version,p,n,t,now,0,fp) ||
       nts_mtls_certificate(version,p,n,t,now,key,0) ||
       nts_mtls_certificate(version,p,n,t,now,key,key+1087) ||
       nts_mtls_certificate(version,p,n,t,now,key,p+n-1) ||
       nts_mtls_certificate(version,p,n,t,now,p,fp) ||
       nts_mtls_certificate(version,p,n,t,now,key,tls_trust_data(t,0)) ||
       nts_mtls_certificate(version,p,n,t,now,t,fp) ||
       nts_mtls_certificate(version,p,n,t,1735689599,key,fp) ||
       nts_mtls_certificate(version,p,n,t,1893456001,key,fp) {return 6;}
    let i=0;
    while i<n {
        if nts_mtls_certificate(version,p,i,t,now,key,fp) {return 7;}
        i=i+1;
    }
    i=0;
    while i<11 {
        store8(p+i,load8(p+i)^1);
        if nts_mtls_certificate(version,p,n,t,now,key,fp) {return 8;}
        store8(p+i,load8(p+i)^1);
        i=i+1;
    }
    store8(p+n-1,load8(p+n-1)^1);
    if nts_mtls_certificate(version,p,n,t,now,key,fp) || !crypto_equal(key-1,blank,1122) {return 9;}
    store8(p+n-1,load8(p+n-1)^1);
    if !nts_mtls_certificate(version,p,n,t,now,key,fp) || !crypto_equal(key,ref,1120) ||
       load8(key-1)!=165 || load8(fp+32)!=165 {return 10;}
    return 0;
}

fn ntsm_test_verify(version,key,p,msg,mn) {
    if !nts_mtls_verify(version,key,p,72,msg,mn) ||
       nts_mtls_verify(0x0302,key,p,72,msg,mn) || nts_mtls_verify(version,0,p,72,msg,mn) ||
       nts_mtls_verify(version,key,0,72,msg,mn) || nts_mtls_verify(version,key,p,72,0,mn) ||
       nts_mtls_verify(version,key,p,72,msg,mn-1) || nts_mtls_verify(version,key,p,1033,msg,mn) {return 11;}
    let i=0;
    while i<72 {
        if nts_mtls_verify(version,key,p,i,msg,mn) {return 12;}
        i=i+1;
    }
    i=0;
    while i<9 {
        store8(p+i,load8(p+i)^1);
        if nts_mtls_verify(version,key,p,72,msg,mn) {return 13;}
        store8(p+i,load8(p+i)^1);
        i=i+1;
    }
    return 0;
}

fn ntsm_test_run(p) {
    let leaf=p+512;let wire=p+1024;let chain=p+1536;let ref=p+1792;
    let key=p+3073;let blank=p+4200;let sig=p+5400;let msg=p+5600;
    let rn=ntsm_test_root(p);
    let n=ntsm_test_leaf(leaf);
    if rn!=348 || n!=341 || crypto_unbase64("puojYG17a6yLvRwWgC8EUel3n6r0iFrJQxoQZPq28Cw=",44,ref+1088,32)!=32 {return 14;}
    let t=tls_trust_der(p,rn);
    if !t {return 15;}
    cr_fill(blank,165,1122);
    store64(chain,leaf);store64(chain+8,n);
    let code=ntsm_test_chain(chain,t,ref,blank);
    let version=0x0303;
    while !code && version<=0x0304 {
        let size=ntsm_test_wire(version,wire,leaf,n);
        code=ntsm_test_certificate(version,wire,size,t,key,blank,ref);
        version=version+1;
    }
    tls_trust_free(t);
    crypto_wipe(p,3072);
    if code {return code;}
    // Both signatures must verify after releasing all certificate storage.
    if crypto_unbase64("AQAAAgMDAgAAAgMD",16,msg,12)!=12 ||
       crypto_unbase64("DwAARAgHAED9/vuZqSWKcMIX2wuZac6jVYcQ4kM8EYkuhG9kgltqpMAe7uSip5cbQjlPYJrRqCNBIY+uNfli9fQivBwmv0IB",96,sig,72)!=72 {return 16;}
    code=ntsm_test_verify(0x0303,key,sig,msg,12);
    if code {return code;}
    if !crypto_sha256(msg,12,msg+98) ||
       crypto_unbase64("DwAARAgHAEDLv2rOk/QpECgbmeRZQp2MjcMmzJJ905rUm27iaWnGxIx2fvZjZNprUDme51XsECaWq3d/yIagxDfMYtWXYhMH",96,sig,72)!=72 {return 17;}
    cr_fill(msg,32,64);
    cr_copy(msg+64,"TLS 1.3, client CertificateVerify",33);
    store8(msg+97,0);
    return ntsm_test_verify(0x0304,key,sig,msg,130);
}

fn main() {
    let p=cr_alloc(6144);
    if !p {return 18;}
    let code=ntsm_test_request(p);
    if !code {code=ntsm_test_run(p);}
    cr_free(p,6144);
    return code;
}
