// Offline adapter for mtls.py. Read <5Iq followed by PEM anchors, complete
// Certificate, CertificateVerify and the caller's original signature input.
// Return the request length, 53-byte request area, key type, verify result
// and 32-byte fingerprint. Test the production API without an FFI.
import "../../libs/tls/mtls.flex";

fn mref_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}

fn mref_run(p) {
    if !mref_io(0,p,28) {return 1;}
    let version=cr_load32le(p);
    let tn=cr_load32le(p+4);let cn=cr_load32le(p+8);
    let vn=cr_load32le(p+12);let mn=cr_load32le(p+16);
    let now=load64(p+20);
    let pem=p+4096;let cert=pem+tn;let verify=cert+cn;let msg=verify+vn;
    let size=tn+cn+vn+mn;
    if size>2097152 || !mref_io(0,pem,size) {return 2;}
    let trust=tls_trust_pem(pem,tn);
    if !trust {return 3;}
    let out=p+32;let key=p+129;let fp=key+1090;let blank=p+1280;
    cr_fill(out,0,88);
    store8(out,nts_mtls_request(version,out+1,53));
    cr_fill(key-1,165,1124);cr_fill(blank,165,1124);
    let ok=nts_mtls_certificate(version,cert,cn,trust,now,key,fp);
    tls_trust_free(trust);
    // Both outputs must survive destruction of all borrowed input.
    crypto_wipe(pem,tn+cn);
    if load8(key-1)!=165 || load8(key+1088)!=165 || load8(fp-1)!=165 || load8(fp+32)!=165 {return 4;}
    if !ok {
        if !crypto_equal(key-1,blank,1124) {return 5;}
    }else {
        let kind=tls_verify_key_type(key);
        if ok!=1 || !kind {return 6;}
        store8(out+54,kind);
        store8(out+55,nts_mtls_verify(version,key,verify,vn,msg,mn));
        cr_copy(out+56,fp,32);
    }
    if !mref_io(1,out,88) {return 7;}
    return 0;
}

fn main() {
    let p=cr_alloc(4096+2097152);
    if !p {return 8;}
    let code=mref_run(p);
    cr_free(p,4096+2097152);
    return code;
}
