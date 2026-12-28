// One target per lookup. Ordinary keys compare the complete SSH key blob.
// Revocation can name the certificate, its signing authority or its
// ordinary subject key. Only the authority can grant certificate trust.
import "hostkey.flex";

// 0/8 presented blob and length, 16/24 verified authority and length,
// 32 subject length, 40..2087 encoded subject or legacy Ed25519 blob.
pure;
fn shost_target_size() {return 40+2048;}
fn shost_bind(t,blob,n,ca,cn,sn) {
    store64(t,blob);store64(t+8,n);
    store64(t+16,ca);store64(t+24,cn);store64(t+32,sn);
    return 1;
}
fn shost_plain(t,blob,n) {return shost_bind(t,blob,n,0,0,0);}
fn shost_ed_name(p,n) {
    let alg="ssh-ed25519";
    return n==11 && load64(p)==load64(alg) && load64(p+3)==load64(alg+3);
}
fn shost_ed_blob(p,n) {
    return n==51 && cr_load32be(p)==11 && shost_ed_name(p+4,11) && cr_load32be(p+15)==32;
}
fn shost_encode_ed(pub,p) {
    let alg="ssh-ed25519";
    let first=load64(alg);let last=load64(alg+3);
    cr_store32be(p,11);
    store64(p+4,first);store64(p+7,last);
    cr_store32be(p+15,32);cr_copy(p+19,pub,32);
    return p;
}
fn shost_legacy(t,pub) {return shost_plain(t,shost_encode_ed(pub,t+40),51);}

// Sample Unix wall time for certificate validity. The authority is
// borrowed from the signed certificate. Keep the reconstructed plain
// key separate so a revocation can name it across certificate renewals.
fn shost_certificate(t,host,blob,n) {
    let subject=t+40;
    if syscall(228,0,subject,0,0,0,0) || load64(subject)<0
        || load64(subject+8)<0 || load64(subject+8)>=1000000000 {return 0;}
    let ca=shk_cert_authority(blob,n,host,load64(subject),t+24);
    if !ca || load64(t+24)<=0 {return 0;}
    let size=shk_subject(blob,n,subject,2048);
    if !size {return 0;}
    return shost_bind(t,blob,n,ca,load64(t+24),size);
}
fn shost_target(t,host,blob,n) {
    if shk_plain_id(blob,n) {return shost_plain(t,blob,n);}
    return shost_certificate(t,host,blob,n);
}

fn shost_same(record,n,key,k) {
    if n<=0 || n!=k {return 0;}
    return shk_equal_blob(record,key,n);
}

// Only called for a leading '@' field. The two words overlap by one
// byte and cover the full authority marker without reading the delimiter.
fn shost_marker(p,n) {
    if n==8 && load64(p)==load64("@revoked") {return 1;}
    let ca="@cert-authority";
    if n==15 && load64(p)==load64(ca) && load64(p+7)==load64(ca+7) {return 2;}
    return -1;
}

// Return 1 for trust, 0 for unknown, -1 for a conflicting key or policy,
// -2 for revocation, -3 for invalid input. Markers are 0 ordinary,
// 1 @revoked, 2 @cert-authority. The scan continues after a positive match.
fn shost_decide(prior,marker,matched,cert,exact,issuer,subject) {
    if prior< -2 || prior>1 || marker<0 || marker>2 || matched<0 || matched>1
        || cert<0 || cert>1 || exact<0 || exact>1 || issuer<0 || issuer>1
        || subject<0 || subject>1 {return -3;}
    if !matched || prior== -2 {return prior;}
    if marker==1 && (exact || (cert && (issuer || subject))) {return -2;}
    if prior==1 || (!cert && !marker && exact) || (cert && marker==2 && issuer) {return 1;}
    return -1;
}

fn shost_compare(t,record,n,prior,marker,matched) {
    if n<=0 {return -3;}
    let cert=load64(t+16)!=0;
    let exact=matched==1 && shost_same(record,n,load64(t),load64(t+8));
    let issuer=matched==1 && cert && shost_same(record,n,load64(t+16),load64(t+24));
    let subject=matched==1 && cert && shost_same(record,n,t+40,load64(t+32));
    return shost_decide(prior,marker,matched,cert,exact,issuer,subject);
}
