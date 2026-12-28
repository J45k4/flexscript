// Initial-handshake client authentication for TLS 1.2 and 1.3.
// The protocol owns the transcript and must still verify Finished.
import "verify.flex";
import "../crypto/tls13-keys.flex";

// Same leaf-first DER array, trust handle and owned key as tls_verify_chain.
// Client purpose applies to the leaf, every intermediate and the anchor.
fn tls_verify_client_chain(chain,count,trust,now,keyout) {
    return tv_verify_chain(chain,count,trust,0,0,now,keyout,1);
}

// A TLS 1.3 CertificateVerify uses only the first seven schemes. PKCS #1
// v1.5 remains available for certificate signatures and for TLS 1.2.
fn ntsm_schemes(p,pkcs1) {
    ct13_put16(p,14+6*pkcs1);
    ct13_put16(p+2,0x0403);
    ct13_put16(p+4,0x0503);
    ct13_put16(p+6,0x0603);
    ct13_put16(p+8,0x0807);
    ct13_put16(p+10,0x0804);
    ct13_put16(p+12,0x0805);
    ct13_put16(p+14,0x0806);
    if pkcs1 {
        ct13_put16(p+16,0x0401);
        ct13_put16(p+18,0x0501);
        ct13_put16(p+20,0x0601);
    }
    return 1;
}

// Complete CertificateRequest, with empty CA hints and (in 1.3) context.
fn nts_mtls_request(version,out,capacity) {
    if !cr_span(out,capacity) {return 0;}
    if version==0x0303 && capacity>=31 {
        cr_store32be(out,0x0d00001b);
        store8(out+4,2);
        store8(out+5,1);             // rsa_sign
        store8(out+6,64);            // ecdsa_sign, also used for Ed25519
        ntsm_schemes(out+7,1);
        ct13_put16(out+29,0);
        return 31;
    }
    if version!=0x0304 || capacity<53 {return 0;}
    cr_store32be(out,0x0d000031);
    store8(out+4,0);
    ct13_put16(out+5,46);
    ct13_put16(out+7,13);            // signature_algorithms
    ct13_put16(out+9,16);
    ntsm_schemes(out+11,0);
    ct13_put16(out+27,50);           // signature_algorithms_cert
    ct13_put16(out+29,22);
    ntsm_schemes(out+31,1);
    return 53;
}

// Check the complete handshake header and the enclosing certificate_list.
// Only an empty TLS 1.3 certificate_request_context matches our request.
fn ntsm_prefix(version,p,n) {
    if n<11 || n>1048576 || load8(p)!=11 || ct13_u24(p+1)!=n-4 {return 0;}
    if version==0x0303 && ct13_u24(p+4)==n-7 {return 7;}
    if version==0x0304 && n>=14 && !load8(p+4) && ct13_u24(p+5)==n-8 {return 8;}
    return 0;
}

// Check the opaque certificate_data inside the received vector first.
requires n>=0 && n<=1048576 && at>=0 && at<=n && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>0 && result<=1048573 && at+3+result<=n);
ensures !result || result==((load8(p+at)<<16)|(load8(p+at+1)<<8)|load8(p+at+2));
fn ntsm_entry(p,n,at) {
    if at+3>n {return 0;}
    let size=ct13_u24(p+at);
    if at+3+size>n {return 0;}
    return size;
}

// Return the next offset after the DER. We requested no per-certificate
// extensions, so TLS 1.3 requires a zero uint16 immediately after it.
requires n>=0 && n<=1048576 && at>=0 && at<=n && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>=at && result<=n && result<=1048576);
ensures version!=0x0303 || result==at;
ensures (result==at+2)==(version==0x0304 && at+2<=n && !load8(p+at) && !load8(p+at+1));
ensures !result || version==0x0303 || result==at+2;
fn ntsm_entry_end(version,p,n,at) {
    if version==0x0303 {return at;}
    if version!=0x0304 || at+2>n || ct13_u16(p+at) {return 0;}
    return at+2;
}

requires n>=0 && n<=1048576 && readable_bytes(p,n);
requires writable_bytes(chain,256) && disjoint_bytes(chain,256,p,n);
reads bytes(p,n);
modifies bytes(chain,256);
ensures result>=0 && result<=16;
ensures !result || (version==0x0303 && n>=11) || (version==0x0304 && n>=14);
fn ntsm_chain(version,p,n,chain) {
    let at=ntsm_prefix(version,p,n);
    if !at {return 0;}
    let count=0;
    invariant count>=0 && count<=16;
    invariant at>=0 && at<=n;
    decreases 16-count;
    while at<n {
        if count>=16 {return 0;}
        let size=ntsm_entry(p,n,at);
        if !size {return 0;}
        let next=ntsm_entry_end(version,p,n,at+3+size);
        if !next {return 0;}
        store64(chain+16*count,p+at+3);
        store64(chain+16*count+8,size);
        count=count+1;
        at=next;
    }
    return count;
}

fn ntsm_buffers(p,n,keyout,fingerprint) {
    return n>=11 && n<=1048576 && cr_span(p,n) && cr_span(keyout,1088) && cr_span(fingerprint,32)
        && !cr_overlap(p,n,keyout,1088) && !cr_overlap(p,n,fingerprint,32)
        && !cr_overlap(keyout,1088,fingerprint,32);
}

// Hash into scratch first. No fallible work remains once the verifier
// publishes the owned key, so neither output changes on any failure.
fn nts_mtls_certificate(version,p,n,trust,now,keyout,fingerprint) {
    if (version!=0x0303 && version!=0x0304) || !ntsm_buffers(p,n,keyout,fingerprint) {return 0;}
    let size=tv_store_size(trust);
    if !size || cr_overlap(trust,size,fingerprint,32) || cr_overlap(trust,size,keyout,1088) {return 0;}
    let chain=cr_alloc(288);
    if !chain {return 0;}
    let count=ntsm_chain(version,p,n,chain);
    let digest=chain+256;
    let ok=count && crypto_sha256(load64(chain),load64(chain+8),digest)
        && tls_verify_client_chain(chain,count,trust,now,keyout);
    if ok {cr_copy(fingerprint,digest,32);}
    cr_free(chain,288);
    return ok;
}

fn ntsm_allowed(version,kind,scheme) {
    if version==0x0303 {return tv_scheme_allowed(kind,scheme,1);}
    if version!=0x0304 || (kind==1 && scheme<0x0804) {return 0;}
    return tv_scheme_allowed(kind,scheme,0);
}

fn ntsm_signature(version,kind,p,n) {
    if n<9 || n>1032 || load8(p)!=15 || ct13_u24(p+1)!=n-4 || ct13_u16(p+6)!=n-8 {return 0;}
    let scheme=ct13_u16(p+4);
    if !ntsm_allowed(version,kind,scheme) {return 0;}
    return scheme;
}

// msg is the caller's exact un-hashed signature input. In TLS 1.3 this
// includes the 64 spaces, client context, zero byte and transcript hash.
fn nts_mtls_verify(version,keyout,p,n,msg,mn) {
    if !cr_span(p,n) || mn<1 || !cr_span(msg,mn) {return 0;}
    let scheme=ntsm_signature(version,tls_verify_key_type(keyout),p,n);
    if !scheme {return 0;}
    if version==0x0303 {return tls_verify_signature12(keyout,scheme,msg,mn,p+8,n-8);}
    return tls_verify_signature(keyout,scheme,msg,mn,p+8,n-8);
}
