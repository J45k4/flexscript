// SSH host key and signature blobs, without the outer SSH string header.
// Cryptographic verification alone does not establish host trust.
import "wire.flex";
import "../crypto/curve25519.flex";
import "../crypto/p256.flex";
import "hostkey-rsa.flex";
import "hostkey-cert.flex";

// Compare complete equal-length wire blobs. The fixed Ed25519 and
// P-256 cases include all names, embedded lengths and public key bytes.
// For P-256 the uncompressed X and Y coordinates occupy the final 64.
fn shk_equal_blob(a,b,n) {
    if n==51 {return crypto_equal(a,b,19) && crypto_equal(a+19,b+19,32);}
    if n==104 {
        return cr_span(a,104) && cr_span(b,104) && crypto_equal(a,b,32)
            && load64(a+32)==load64(b+32) && crypto_equal(a+40,b+40,64);
    }
    return n>0 && crypto_equal(a,b,n);
}

// Negotiated algorithm. Only the first four names may identify a
// signature, including signatures made by a certified host key.
fn shk_name(id) {
    if id==1 {return "ssh-ed25519";}
    if id==2 {return "ecdsa-sha2-nistp256";}
    if id==3 {return "rsa-sha2-512";}
    if id==4 {return "rsa-sha2-256";}
    if id==5 {return "ssh-ed25519-cert-v01@openssh.com";}
    if id==6 {return "ecdsa-sha2-nistp256-cert-v01@openssh.com";}
    if id==7 {return "rsa-sha2-512-cert-v01@openssh.com";}
    if id==8 {return "rsa-sha2-256-cert-v01@openssh.com";}
    return 0;
}
// Both RSA hash choices use the same public key format. Neither key
// format name is accepted as a signature algorithm.
fn shk_blob_name(id) {
    if id==3 || id==4 {return "ssh-rsa";}
    if id==7 || id==8 {return "ssh-rsa-cert-v01@openssh.com";}
    return shk_name(id);
}
fn shk_key_id(p,n) {
    let id=1;
    while id<=7 {
        if id!=4 && sw_eq(p,n,shk_blob_name(id)) {return id;}
        id=id+1;
    }
    return 0;
}
// For the 11 and 12 byte names, two overlapping words cover all bytes.
fn shk_short_eq(p,n,z) {
    return load64(p)==load64(z) && load64(p+n-8)==load64(z+n-8);
}
fn shk_sig_id(p,n) {
    if n==11 && shk_short_eq(p,11,shk_name(1)) {return 1;}
    if n==19 && crypto_equal(p,shk_name(2),19) {return 2;}
    if n==12 && shk_short_eq(p,12,shk_name(3)) {return 3;}
    if n==12 && shk_short_eq(p,12,shk_name(4)) {return 4;}
    return 0;
}
// For a CA signature only, negotiated=0 allows either SHA-2 hash for
// an ordinary RSA issuer. A host must use the exact negotiated hash.
fn shk_binding(key_id,signature,negotiated) {
    if signature<1 || signature>4 {return 0;}
    let want=signature;
    if key_id>4 {want=want+4;}
    return key_id==want-(signature==4) && (negotiated==want || (!negotiated && key_id<=3));
}

// Strictly positive RFC 4251 mpint. Return the unsigned magnitude length
// after removing exactly one necessary sign byte, or 0 on error.
fn shk_uint(p,n) {
    if n<1 || load8(p)>=128 {return 0;}
    if load8(p) {return n;}
    if n<2 || load8(p+1)<128 {return 0;}
    return n-1;
}
fn shk_mpint(c) {
    let p=sw_field(c);let n=sw_length(c);
    if !p {return 0;}
    let size=shk_uint(p,n);
    if !size {return sw_error(c);}
    store64(c+24,size); // sw_length now describes the returned magnitude
    return p+(n-size);
}
fn shk_exponent(c) {
    let p=shk_mpint(c);let n=sw_length(c);
    if !p || n>4 {return 0;}
    let e=0;let i=0;
    while i<n {e=(e<<8)|load8(p+i);i=i+1;}
    return e;
}

// Key view (48 bytes): key ID, key pointer, size, exponent, subject
// fields pointer, fields length. All pointers borrow from the input.
// A plain key must end here. A certificate continues with its serial.
fn shk_read_key(c,key,allowed) {
    let name=sw_field(c);
    if !name {return 0;}
    let id=shk_key_id(name,sw_length(c));
    if !id {return 0;}
    let kind=id;
    if id>4 {
        if !(allowed&6) || !sw_field(c) {return 0;} // nonce
        kind=id-4;
    }else if !(allowed&1) {return 0;}
    let body=sw_size(c);
    let pub=0;let e=0;
    if kind==1 {
        pub=sw_field(c);
        if !pub || sw_length(c)!=32 {return 0;}
    }else if kind==2 {
        if !sw_match(c,"nistp256") {return 0;}
        let point=sw_field(c);
        if !point || sw_length(c)!=65 || load8(point)!=4 {return 0;}
        pub=point+1;
    }else {
        e=shk_exponent(c);
        pub=shk_mpint(c);
        if !pub || !shk_rsa_profile(pub,sw_length(c),e) {return 0;}
    }
    if id<=3 && sw_left(c)!=0 {return 0;}
    store64(key,id);store64(key+8,pub);
    store64(key+16,sw_length(c)-(kind==2));store64(key+24,e);
    store64(key+32,load64(c)+body);store64(key+40,sw_size(c)-body);
    return id;
}
// The Ed25519 and P-256 verifiers already validate the point. Check it
// explicitly on paths which do not verify a signature by the subject.
fn shk_point(key) {
    let id=load64(key);
    if id==1 || id==5 {return crypto_ed25519_validate(load64(key+8));}
    if id==2 || id==6 {return crypto_p256_validate(load64(key+8));}
    return id==3 || id==7;
}

fn shk_scalar(c,out) {
    let p=shk_mpint(c);let n=sw_length(c);
    if !p || n>32 {return 0;}
    cr_fill(out,0,32-n);
    cr_copy(out+32-n,p,n);
    return 1;
}
fn shk_ecdsa(c,pub,sig,sn,msg,n) {
    let w=cr_alloc(96);if !w {return 0;}
    sw_begin(c,sig,sn);
    let ok=shk_scalar(c,w) && shk_scalar(c,w+32) && sw_left(c)==0
        && crypto_sha256(msg,n,w+64) && crypto_p256_verify(pub,w+64,w);
    cr_free(w,96);
    return ok;
}
// Both a certificate and the signature envelope itself end in a single
// nonempty SSH string. No unauthenticated suffix may follow it.
fn shk_final_signature(c) {
    let n=sw_get32(c);
    if n<1 || n>2048 || sw_left(c)!=n {return sw_error(c);}
    store64(c+24,n);
    return sw_take(c,n);
}
fn shk_signature(c,key,negotiated,sig,sn,msg,n) {
    if sn<1 || sn>2048 {return 0;}
    sw_begin(c,sig,sn);
    let name=sw_field(c);
    if !name {return 0;}
    let id=shk_sig_id(name,sw_length(c));
    if !shk_binding(load64(key),id,negotiated) {return 0;}
    let raw=shk_final_signature(c);let size=sw_length(c);
    if !raw {return 0;}
    let pub=load64(key+8);
    if id==1 {return size==64 && crypto_ed25519_verify(pub,msg,n,raw);}
    if id==2 {return shk_ecdsa(c,pub,raw,size,msg,n);}
    return shk_rsa_verify(pub,load64(key+16),load64(key+24),id,raw,size,msg,n);
}

// 176 bytes: subject view, main cursor, CA view, nested cursor, CA span.
// A certificate signs the original bytes from its first string length
// through the complete issuer key field. An issuer cannot itself be a
// certificate. Never serialize or normalize the bytes before verifying.
fn shk_decode(w,blob,bn,allowed,host,hn,now) {
    if bn<1 || bn>32768 || !cr_span(blob,bn) {return 0;}
    let c=sw_begin(w+48,blob,bn);let issuer=w+80;let aux=w+128;
    let id=shk_read_key(c,w,allowed);
    if id<=3 {return id;}
    if !shk_metadata(c,aux,allowed,host,hn,now) {return 0;}
    let ca=sw_field(c);let cn=sw_length(c);
    let signed_n=sw_size(c);
    let sig=shk_final_signature(c);let sn=sw_length(c);
    if !ca || !sig || !shk_read_key(sw_begin(aux,ca,cn),issuer,1)
        || !shk_signature(aux,issuer,0,sig,sn,blob,signed_n) {return 0;}
    store64(w+160,ca);store64(w+168,cn);
    return id;
}
fn shk_classify(blob,bn,allowed) {
    let w=cr_alloc(176);if !w {return 0;}
    let id=shk_decode(w,blob,bn,allowed,0,0,0);
    if id && !shk_point(w) {id=0;}
    cr_free(w,176);
    return id;
}
fn shk_plain_id(blob,bn) {return shk_classify(blob,bn,1);}
fn shk_user_cert_id(blob,bn) {return shk_classify(blob,bn,2);}
fn shk_valid(blob,bn) {return shk_classify(blob,bn,5)!=0;}

fn shk_verify_limits(id,bn,sn,n) {
    return id>=1 && id<=8 && bn>=1 && bn<=32768 && sn>=1 && sn<=2048 && n>=0;
}
// Verify the host's signature over msg and, for certificates, the
// issuer's signature. Check hostname, time and issuer trust separately.
fn shk_verify(id,blob,bn,sig,sn,msg,n) {
    if !shk_verify_limits(id,bn,sn,n) || !cr_span(sig,sn) || !cr_span(msg,n) {return 0;}
    let w=cr_alloc(176);if !w {return 0;}
    let allowed=1;if id>4 {allowed=4;}
    let ok=shk_decode(w,blob,bn,allowed,0,0,0) && shk_signature(w+48,w,id,sig,sn,msg,n);
    cr_free(w,176);
    return ok;
}

// Return the borrowed plain issuer blob only for a currently valid host
// certificate naming host. The caller must match that issuer to a trusted
// CA for the target. len_out is one disjoint writable word.
fn shk_cert_authority(blob,bn,host,now,len_out) {
    if !cr_span(len_out,8) || (cr_span(blob,bn) && cr_overlap(blob,bn,len_out,8)) {return 0;}
    let hn=shk_host_length(host);
    if hn && cr_overlap(host,hn+1,len_out,8) {return 0;}
    store64(len_out,0);
    if !hn || now<0 {return 0;}
    let w=cr_alloc(176);if !w {return 0;}
    let ca=0;
    if shk_decode(w,blob,bn,4,host,hn,now) && shk_point(w) {
        ca=load64(w+160);
        store64(len_out,load64(w+168));
    }
    cr_free(w,176);
    return ca;
}

// Copy the ordinary key, including its SSH algorithm string, from any
// supported key or signed host/user certificate. For key comparisons
// and revocation only. Do not infer identity or trust from this result.
fn shk_subject(blob,bn,out,cap) {
    if !cr_span(blob,bn) || !cr_span(out,cap) || cr_overlap(blob,bn,out,cap) {return 0;}
    let w=cr_alloc(176);if !w {return 0;}
    let id=shk_decode(w,blob,bn,7,0,0,0);
    let size=0;
    if id && shk_point(w) {
        if id>4 {id=id-4;}
        let name=shk_blob_name(id);let fields=load64(w+40);
        if cap>=4+sw_len(name)+fields {
            let c=sw_begin(w+48,out,cap);
            if sw_text(c,name) && sw_bytes(c,load64(w+32),fields) {size=sw_size(c);}
        }
    }
    cr_free(w,176);
    return size;
}
