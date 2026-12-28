// Local credentials are not a trust store. Parse the certificate envelopes
// and the leaf SPKI without a hostname, clock, issuer or trust decision.
// The peer verifies the supplied path and authenticates its intended use.
import "trust.flex";
import "verify-key.flex";
import "identity-rsa.flex";

fn tid_dates(p,end) {
    if p>=end {return 0;}
    let q=x509_end(p,end,load8(p));
    if !q || q>=end || x509_end(q,end,load8(q))!=end {return 0;}
    let before=x509_time(load8(p),x509_body(p),q-x509_body(p));
    let after=x509_time(load8(q),x509_body(q),end-x509_body(q));
    return x509_in_window(before,after,before);
}

// Only the framing of extensions is relevant to local key selection.
// Keep their bytes, including unknown critical extensions, unmodified.
fn tid_extensions(p,end) {
    if x509_end(p,end,163)!=end {return 0;}
    p=x509_body(p);
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    if p==end {return 0;}
    while p<end {
        let q=x509_end(p,end,48);
        if !q {return 0;}
        let oid=x509_body(p);
        let v=x509_end(oid,q,6);
        if !v || v>=q || !x509_oid(x509_body(oid),v) {return 0;}
        if load8(v)==1 {
            if q-v<3 || load8(v+1)!=1 || load8(v+2)!=255 {return 0;}
            v=v+3;
        }
        if x509_end(v,q,4)!=q {return 0;}
        p=q;
    }
    return 1;
}

// tt_frame already established a single Certificate containing TBS,
// signatureAlgorithm and a byte-aligned nonempty signature BIT STRING.
// Check the TBSCertificate fields and both copies of the algorithm.
fn tid_certificate(der,n,pub) {
    let tbs=x509_body(der);
    let end=x509_end(tbs,der+n,48);
    let sig=x509_end(end,der+n,48);
    if !sig || !tv_anchor_algorithm(x509_body(end),sig) {return 0;}
    let p=x509_body(tbs);let v3=0;
    if end-p>=5 && load8(p)==160 && cr_load32be(p+1)==0x03020102 {v3=1;p=p+5;}
    let inner=x509_end(p,end,2);
    if !inner || !x509_uint(x509_body(p),inner-x509_body(p),!pub) {return 0;}
    let issuer=x509_end(inner,end,48);
    if !issuer || issuer-inner!=sig-end || !crypto_equal(inner,end,sig-end) {return 0;}
    let dates=x509_end(issuer,end,48);
    if !dates || !x509_name(x509_body(issuer),dates,0) {return 0;}
    let subject=x509_end(dates,end,48);
    if !subject || !tid_dates(x509_body(dates),subject) {return 0;}
    let spki=x509_end(subject,end,48);
    if !spki || !x509_name(x509_body(subject),spki,1) {return 0;}
    let ext=x509_end(spki,end,48);
    if !ext || (ext!=end && (!v3 || !tid_extensions(ext,end))) {return 0;}
    p=x509_body(spki);
    if pub {return tv_public_key(p,ext,pub);}
    let bits=x509_end(p,ext,48);
    return bits && tv_anchor_algorithm(x509_body(p),bits) && x509_end(bits,ext,3)==ext
        && ext-x509_body(bits)>1 && !load8(x509_body(bits));
}

// A single immutable allocation. Two words (count, allocation size),
// sixteen (pointer,length) slots, the verifier's leaf key, the private
// key, then a compact copy of the exact DER bytes in input order.
fn tid_public(id) {return id+272;}
fn tid_secret(id) {return tid_public(id)+1088;}
fn tid_der(id) {return tid_secret(id)+sir_size();}
fn tls_identity_free(id) {
    if id {cr_free(id,load64(id+8));}
    return 0;
}
fn tls_identity_count(id) {
    if !id {return 0;}
    return load64(id);
}
fn tls_identity_chain(id) {
    if !id {return 0;}
    return id+16;
}
fn tls_identity_kind(id) {
    if !id {return 0;}
    return tls_verify_key_type(tid_public(id));
}

// TLS 1.3 Certificate with an empty context, 24-bit list length,
// 24-bit DER lengths and one empty extensions vector per entry.
fn tid_wire_size(count,bytes) {
    if count<1 || count>16 || bytes<count || bytes>262144 {return 0;}
    let wire=8+5*count+bytes;
    if wire>262144 {return 0;}
    return wire;
}
// The trust loader has at least 16 slots of two words each. Bound
// the count before following any length field in the borrowed table.
requires readable_bytes(chain,256);
reads bytes(chain,256);
modifies nothing;
ensures !result || (count>=1 && count<=16);
ensures !result || (result>=8560+count && result-8560+8+5*count<=262144);
fn tid_chain_size(chain,count) {
    if count<1 || count>16 {return 0;}
    let i=0;let total=0;
    invariant i>=0 && i<=count && i<=16;
    invariant total>=0 && total<=262144;
    decreases count-i;
    while i<count {
        let n=load64(chain+16*i+8);
        if n<1 || n>262144 {return 0;}
        total=total+n;
        if total>262144 {return 0;}
        i=i+1;
    }
    if !tid_wire_size(count,total) {return 0;}
    return tid_der(0)+total;
}
fn tid_collect(t) {
    let count=tls_trust_count(t);
    let size=tid_chain_size(t+16,count);
    let id=cr_alloc(size);if !id {return 0;}
    store64(id,count);store64(id+8,size);
    let i=0;let dest=tid_der(id);let pub=tid_public(id);
    while i<count {
        let der=tls_trust_data(t,i);let n=tls_trust_size(t,i);
        if !tid_certificate(der,n,pub) {return tls_identity_free(id);}
        let slot=tls_identity_chain(id)+16*i;
        store64(slot,dest);store64(slot+8,n);
        cr_copy(dest,der,n);
        dest=dest+n;pub=0;i=i+1;
    }
    return id;
}
fn tid_chain(cert,cn) {
    let t=0;
    if load8(cert)==48 {t=tls_trust_der(cert,cn);}
    else {t=tls_trust_pem(cert,cn);}
    if !t {return 0;}
    let id=tid_collect(t);
    tls_trust_free(t);
    return id;
}
