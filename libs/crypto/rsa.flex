// RFC 8017 public signature verification for X.509 and TLS. The caller
// supplies the unsigned modulus without a DER sign octet, the integer
// exponent, a TLS SignatureScheme, the original message and the signature.
// Share the public operation and its key profile with RFC 8332.
import "../ssh/hostkey-rsa.flex";

fn crypto_rsa_public_valid(m,mn,e) {
    return cr_span(m,mn) && shk_rsa_profile(m,mn,e);
}

fn cr_rsa_digest_size(scheme) {
    if scheme==0x0401 || scheme==0x0804 {return 32;}
    if scheme==0x0501 || scheme==0x0805 {return 48;}
    if scheme==0x0601 || scheme==0x0806 {return 64;}
    return 0;
}
fn cr_rsa_hash(h,msg,n,out) {
    if h==32 {return crypto_sha256(msg,n,out);}
    if h==48 {return crypto_sha384(msg,n,out);}
    return h==64 && crypto_sha512(msg,n,out);
}
fn cr_rsa_digest_equal(a,b,h) {
    if h==48 {return cr_diff16(cr_diff32(0,a,b),a+32,b+32)==0;}
    return crypto_equal(a,b,h);
}

fn cr_rsa_min(a,b) {
    if a<b {return a;}
    return b;
}

// Both padding runs are at least 125 bytes. The last 64-byte check
// may overlap its predecessor, so it ends exactly at the delimiter.
fn cr_rsa_pad64(p,value) {
    if value==255 {return frs256_pad64(p)==-1;}
    let v=load64(p)|load64(p+8)|load64(p+16)|load64(p+24);
    return value==0 && (v|load64(p+32)|load64(p+40)|load64(p+48)|load64(p+56))==0;
}
fn cr_rsa_pad(p,n,value) {
    if n<64 {return 0;}
    let i=0;
    while i<n {
        if !cr_rsa_pad64(p+cr_rsa_min(i,n-64),value) {return 0;}
        i=i+64;
    }
    return 1;
}

// Section 9.2. The SSH verifier already checks SHA-256 and SHA-512.
// For SHA-384 require the separator, exact DER DigestInfo (including
// NULL parameters), and all 48 digest bytes at the end of the encoding.
fn cr_rsa_tail384(p,digest) {
    return cr_load64be(p)==0x003041300d060960 && cr_load64be(p+8)==0x8648016503040202
        && cr_load32be(p+16)==0x05000430 && cr_rsa_digest_equal(p+20,digest,48);
}
fn cr_rsa_pkcs1(em,mn,digest,h) {
    if h==32 {return shk_rsa_encoded(em,mn,digest,4);}
    if h==64 {return shk_rsa_encoded(em,mn,digest,3);}
    return h==48 && mn>=256 && mn<=1024 && load8(em)==0 && load8(em+1)==1
        && cr_rsa_pad(em+2,mn-70,255) && cr_rsa_tail384(em+mn-68,digest);
}

// Section 9.1.2. emBits = modBits - 1. Spread the leading one of the
// modulus to its right, then drop one bit. When the leading octet is 01
// the encoding is one byte shorter and its first byte has all bits in use.
fn cr_rsa_pss_mask(first) {
    if first==1 {return 255;}
    let v=first|(first>>1);
    v=v|(v>>2);
    return (v|(v>>4))>>1;
}
fn cr_rsa_pss_header(em,mn,first) {
    if first==1 && load8(em)!=0 {return 0;}
    let mask=cr_rsa_pss_mask(first);
    if load8(em+(first==1))>mask || load8(em+mn-1)!=0xbc {return 0;}
    return mask;
}
fn cr_rsa_pss_db_size(mn,first,h) {return mn-(first==1)-h-1;}

// Appendix B.2.1, MGF1(H, dbLen). H follows maskedDB in the recovered
// encoding. XOR only the requested prefix of the last digest into DB.
fn cr_rsa_mgf1(db,dn,h,tmp) {
    let block=tmp+68;
    cr_copy(tmp,db+dn,h);
    let at=0;let counter=0;
    while at<dn {
        cr_store32be(tmp+h,counter);
        if !cr_rsa_hash(h,tmp,h+4,block) {return 0;}
        let take=cr_rsa_min(dn-at,h);
        let i=0;
        while i<take {
            store8(db+at+i,load8(db+at+i)^load8(block+i));
            i=i+1;
        }
        at=at+take;
        counter=counter+1;
    }
    return 1;
}

// The caller has placed mHash at w+8. Form M' = 0x00*8 || mHash || salt.
fn cr_rsa_pss_input(w,salt,h) {
    store64(w,0);
    cr_copy(w+8+h,salt,h);
    return 8+2*h;
}

// TLS fixes the MGF hash and salt length to match the signature hash.
// Compare Hash(M') to the original H following maskedDB.
fn cr_rsa_pss(w,em,mn,first,h) {
    let mask=cr_rsa_pss_header(em,mn,first);
    if !mask {return 0;}
    let db=em+(first==1);
    let dn=cr_rsa_pss_db_size(mn,first,h);
    let tmp=w+136;
    if !cr_rsa_mgf1(db,dn,h,tmp) {return 0;}
    store8(db,load8(db)&mask);
    let pad=dn-h-1;
    if !cr_rsa_pad(db,pad,0) || load8(db+pad)!=1 {return 0;}
    let n=cr_rsa_pss_input(w,db+pad+1,h);
    return cr_rsa_hash(h,w,n,tmp) && cr_rsa_digest_equal(tmp,db+dn,h);
}

// RFC 8017 requires exactly k octets even if the signature or the
// recovered encoding begins with zero.
fn cr_rsa_spans(mn,msg,n,sig,sn) {
    return sn==mn && cr_span(sig,sn) && cr_span(msg,n);
}
fn crypto_rsa_verify(m,mn,e,scheme,msg,n,sig,sn) {
    let h=cr_rsa_digest_size(scheme);
    if !h || !cr_rsa_spans(mn,msg,n,sig,sn) || !crypto_rsa_public_valid(m,mn,e) {return 0;}
    let size=5*shk_rsa_width(mn);
    let w=cr_alloc(size);if !w {return 0;}
    let em=shk_rsa_recover(w,m,mn,e,sig,sn);
    // Recovery leaves EM in the fourth array. Reuse the first array
    // (at least 512 bytes) for M' (136) and MGF1 or H' (132).
    let ok=0;
    if em && cr_rsa_hash(h,msg,n,w+8) {
        if scheme>=0x0804 {ok=cr_rsa_pss(w,em,mn,load8(m),h);}
        else {ok=cr_rsa_pkcs1(em,mn,w+8,h);}
    }
    cr_free(w,size);
    return ok;
}
