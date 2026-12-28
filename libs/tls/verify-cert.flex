// Each 1312-byte node borrows the DER for this call only. The shared
// X.509 pointer/length slots occupy bytes 72..223, including SKI and AKI.
// The first four words hold search distance, the two basicConstraints
// bounds and the predecessor. The complete SPKI range is at +32.
// The owned 1088-byte key starts at +224.
import "verify-key.flex";
import "verify-names.flex";

// Several widely deployed roots have zero serials. Treat the serial of
// an out-of-band anchor as a signed DER INTEGER, still in minimal form.
// Peer certificates always require a strictly positive serial number.
fn tv_serial(p,n,anchor) {
    if n<1 || n>20 {return 0;}
    if !anchor {return x509_uint(p,n,0);}
    if n==1 {return 1;}
    let b=load8(p);
    if !b {return load8(p+1)>=128;}
    if b==255 {return load8(p+1)<128;}
    return 1;
}

// Some installed roots encode even 1950..2049 in GeneralizedTime. Route
// just that interval through the existing UTCTime calendar checks.
fn tv_anchor_time(tag,p,n) {
    if tag==24 && n==15 {
        let century=x509_decimal_pair(p);
        let low=x509_decimal_pair(p+2);
        if (century==19 && low>=50) || (century==20 && low>=0 && low<50) {
            return x509_time(23,p+2,13);
        }
    }
    return x509_time(tag,p,n);
}

fn tv_validity(p,end,now,anchor) {
    if !anchor {return x509_validity(p,end,now);}
    if p>=end {return 0;}
    let q=x509_end(p,end,load8(p));
    if !q || q>=end || x509_end(q,end,load8(q))!=end {return 0;}
    let before=tv_anchor_time(load8(p),x509_body(p),q-x509_body(p));
    let after=tv_anchor_time(load8(q),x509_body(q),end-x509_body(q));
    return x509_in_window(before,after,now);
}

fn tv_tbs(tbs,alg,sig,cert,role,ref,expected,now,client) {
    let p=x509_body(tbs);
    // [0] EXPLICIT v3, then the serial and the inner AlgorithmIdentifier.
    if alg-p<5 || load8(p)!=160 || cr_load32be(p+1)!=0x03020102 {return 0;}
    p=p+5;
    let inner=x509_end(p,alg,2);
    if !inner || !tv_serial(x509_body(p),inner-x509_body(p),role==2) {return 0;}
    let issuer=x509_end(inner,alg,48);
    if !issuer || issuer-inner!=sig-alg || !crypto_equal(inner,alg,sig-alg) {return 0;}
    let validity=x509_end(issuer,alg,48);
    if !validity {return 0;}
    let subject=x509_end(validity,alg,48);
    if !subject {return 0;}
    let spki=x509_end(subject,alg,48);
    if !spki {return 0;}
    x509_range(cert+88,subject,spki);
    // Filter the trust store by exact Name before public-key work.
    if expected && !x509_same(expected,cert+88) {return 0;}
    if !x509_name(x509_body(issuer),validity,0) || !x509_name(x509_body(subject),spki,!role) ||
       !tv_validity(x509_body(validity),subject,now,role==2) {return 0;}
    let ext=x509_end(spki,alg,48);
    if !ext {return 0;}
    x509_range(cert+72,issuer,validity);
    x509_range(cert+176,x509_body(p),inner);
    x509_range(cert+32,spki,ext);
    crypto_wipe(cert+224,1088);
    if !tv_public_key(x509_body(spki),ext,cert+224) {return 0;}
    return tv_extensions(ext,alg,cert,role,ref,x509_body(subject)==spki,client);
}

// Role 2 is reserved for certificates obtained from the supplied CA store.
// Such a certificate's own signature does not establish a trust link.
fn tv_parse(p,n,cert,role,ref,expected,now,client) {
    let end=p+n;
    if x509_end(p,end,48)!=end {return 0;}
    let tbs=x509_body(p);
    let alg=x509_end(tbs,end,48);
    if !alg {return 0;}
    let sig=x509_end(alg,end,48);
    if !sig || x509_end(sig,end,3)!=end {return 0;}
    let b=x509_body(sig);
    if end-b<2 || load8(b) {return 0;}
    let scheme=0;
    if role==2 {
        if !tv_anchor_algorithm(x509_body(alg),sig) {return 0;}
    }else {
        scheme=tv_signature_algorithm(x509_body(alg),sig);
        if !scheme || end-b>1025 {return 0;}
    }
    crypto_wipe(cert,224);
    store64(cert+136,scheme);
    x509_range(cert+104,tbs,alg);
    x509_range(cert+120,b+1,end);
    return tv_tbs(tbs,alg,sig,cert,role,ref,expected,now,client);
}
