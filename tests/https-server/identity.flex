// Offline adapter for identity.py. Read five little-endian uint32s
// (certificate size, key size, scheme, message size, output capacity)
// and the three byte strings. Two path arguments select file loading.
// Return kind, count, signature size, length-prefixed DERs and signature.
import "../../libs/tls/identity.flex";

fn idref_io(fd,p,n) {
    while n {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 && k<=n {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn idref_emit(id,scheme,msg,n,capacity,w) {
    let sig=w+17;
    cr_fill(sig-1,165,1026);
    let sn=tls_identity_sign(id,scheme,msg,n,sig,capacity);
    if sn<0 || sn>capacity || load8(sig-1)!=165 {return 4;}
    let i=sn;
    while i<1025 {
        if load8(sig+i)!=165 {return 5;}
        i=i+1;
    }
    let count=tls_identity_count(id);let kind=tls_identity_kind(id);
    let chain=tls_identity_chain(id);
    if id && (!chain || !kind || count<1 || count>16) {return 6;}
    if !id && (chain || count || kind || sn) {return 7;}
    cr_store32le(w,kind);cr_store32le(w+4,count);cr_store32le(w+8,sn);
    if !idref_io(1,w,12) {return 8;}
    i=0;
    while i<count {
        let p=load64(chain+i*16);let size=load64(chain+i*16+8);
        cr_store32le(w,size);
        if size<1 || size>262144 || !idref_io(1,w,4) || !idref_io(1,p,size) {return 9;}
        i=i+1;
    }
    if !idref_io(1,sig,sn) {return 10;}
    return 0;
}
fn idref_run(argc,argv,w) {
    if !idref_io(0,w,20) {return 1;}
    let cn=cr_load32le(w);let kn=cr_load32le(w+4);
    let scheme=cr_load32le(w+8);let n=cr_load32le(w+12);let cap=cr_load32le(w+16);
    if cn>524289 || kn>65537 || n>262144 || cap>1024 {return 2;}
    let cert=w+1048;let key=cert+cn;let msg=key+kn;
    if !idref_io(0,cert,cn+kn+n) {return 3;}
    let id=0;
    if argc==3 {
        id=tls_identity_load(load64(argv+8),load64(argv+16));
    }else if argc==1 {
        let saved=cr_copy(msg+n,cert,cn+kn);
        id=tls_identity_memory(cert,cn,key,kn);
        if !crypto_equal(saved,cert,cn+kn) {return 11;}
        // Both views must survive destruction of the entire input.
        crypto_wipe(cert,cn+kn);crypto_wipe(saved,cn+kn);
    }else {return 12;}
    let code=idref_emit(id,scheme,msg,n,cap,w);
    if tls_identity_free(id) {return 13;}
    return code;
}
// Exercise successful and failed construction in the same process under
// a file descriptor and address-space limit. The only spare descriptor
// must be closed before opening the next input.
fn idref_repeat(cert,good,bad) {
    let i=0;
    while i<96 {
        let id=tls_identity_load(cert,bad);
        if id {tls_identity_free(id);return 15;}
        id=tls_identity_load(cert,good);
        if !id {return 16;}
        tls_identity_free(id);
        i=i+1;
    }
    return 0;
}
fn main(argc,argv) {
    if argc==4 {return idref_repeat(load64(argv+8),load64(argv+16),load64(argv+24));}
    let size=1048+2*(524289+65537)+262144;
    let w=cr_alloc(size);if !w {return 14;}
    let code=idref_run(argc,argv,w);
    cr_free(w,size);
    return code;
}
