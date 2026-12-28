// Test-only adapter for verify.py. Input is a 32-byte little-endian header,
// host, PEM, message, signature, then length-prefixed DER certificates.
// Output is three bytes: key type, TLS SignatureScheme result, TLS 1.2 result.
import "../../libs/tls/verify.flex";

fn vref_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}

fn vref_run(p) {
    if !vref_io(0,p,32) {return 1;}
    let hn=cr_load32le(p);let tn=cr_load32le(p+4);
    let count=cr_load32le(p+8);let scheme=cr_load32le(p+12);
    let n=cr_load32le(p+16);let sn=cr_load32le(p+20);
    let now=load64(p+24);
    if count>16 || hn+tn+n+sn>1048576 {return 2;}
    let chain=p+32;let key=chain+257;let check=key+1089;
    let host=check+1088;let pem=host+hn;let msg=pem+tn;let sig=msg+n;
    if !vref_io(0,host,hn+tn+n+sn) {return 3;}
    let der=sig+sn;
    let i=0;
    while i<count {
        if !vref_io(0,p,4) {return 4;}
        let len=cr_load32le(p);
        if der+len>p+2097152 || !vref_io(0,der,len) {return 5;}
        store64(chain+i*16,der);store64(chain+i*16+8,len);
        der=der+len;i=i+1;
    }
    let trust=tls_trust_pem(pem,tn);
    if !trust {return 6;}
    cr_fill(key-1,165,1090);cr_fill(check,165,1088);
    let ok=tls_verify_chain(chain,count,trust,host,hn,now,key);
    tls_trust_free(trust);
    // No bytes in the returned key may borrow from the trust or peer.
    crypto_wipe(sig+sn,der-sig-sn);
    if load8(key-1)!=165 || load8(key+1088)!=165 {return 7;}
    if !ok && !crypto_equal(key,check,1088) {return 8;}
    cr_fill(p,0,3);
    if ok {
        let kind=tls_verify_key_type(key);
        if !kind {return 9;}
        store8(p,kind);
        if scheme {
            store8(p+1,tls_verify_signature(key,scheme,msg,n,sig,sn));
            store8(p+2,tls_verify_signature12(key,scheme,msg,n,sig,sn));
        }
    }
    if !vref_io(1,p,3) {return 10;}
    return 0;
}

fn main() {
    let p=cr_alloc(2097152);
    if !p {return 11;}
    let code=vref_run(p);
    cr_free(p,2097152);
    return code;
}
