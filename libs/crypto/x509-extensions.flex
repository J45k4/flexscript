// RFC 5280 server-authentication profile. All ranges borrow immutable DER.
// Each zero-initialized 224-byte certificate record has the following fields.
//   0: 72-byte TLS key (scheme, key, zero padding)
//  72: issuer Name       88: subject Name    104: TBSCertificate
// 120: signature        136: signature scheme (one word)
// 144: SKI              160: AKI key ID      176: serial
// 192: AKI issuer Name  208: AKI serial
// Except for the key and scheme these are pointer,length pairs. Names and
// TBSCertificate include their tag and length. Other ranges are contents.
import "x509-names.flex";

fn x509_range(slot,p,end) {
    store64(slot,p);
    store64(slot+8,end-p);
    return 1;
}

fn x509_same(a,b) {
    return load64(a+8)==load64(b+8) && crypto_equal(load64(a),load64(b),load64(a+8));
}

// A minimally encoded multi-octet nonnegative INTEGER is at least 128.
// Even when including the trust anchor, the path has at most 16 CAs.
fn x509_permitted_depth(p,n,below) {
    return x509_uint(p,n,1) && (n>1 || load8(p)>=below);
}

// BasicConstraints. DER omits the default cA FALSE. pathLenConstraint is
// meaningful only for a CA and counts the non-self-issued CAs below it.
fn x509_basic(p,end,ca,below) {
    if !ca {return end-p==2 && load8(p)==48 && load8(p+1)==0;}
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    if end-p<3 || load8(p)!=1 || load8(p+1)!=1 || load8(p+2)!=255 {return 0;}
    p=p+3;
    if p==end {return 1;}
    if x509_end(p,end,2)!=end {return 0;}
    p=x509_body(p);
    return x509_permitted_depth(p,end-p,below);
}

// Bit numbering follows the ASN.1 NamedBitList, with digitalSignature first.
fn x509_usage_allowed(bits,ca,scheme) {
    if (bits&0x0180) && !(bits&0x0800) {return 0;}
    if scheme==0x0807 && (bits&0x3980) {return 0;}
    if ca {return (bits&0x0400)!=0;}
    return (bits&0x8000)!=0 && !(bits&0x0400);
}

fn x509_usage(p,end,ca,scheme) {
    if x509_end(p,end,3)!=end {return 0;}
    p=x509_body(p);
    if end-p<2 || end-p>3 {return 0;}
    let unused=load8(p);
    // No set bits in padding and no trailing zero bits in a NamedBitList.
    if unused>7 || (load8(end-1)&((2<<unused)-1))!=(1<<unused) {return 0;}
    let bits=load8(p+1)<<8;
    if end-p==3 {
        if unused!=7 {return 0;}
        bits=bits|load8(p+2);
    }
    return x509_usage_allowed(bits,ca,scheme);
}

// Require explicit id-kp-serverAuth whenever EKU is present, including on CAs.
fn x509_eku(p,end) {
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    let server=0;
    while p<end {
        let q=x509_end(p,end,6);
        if !q {return 0;}
        let b=x509_body(p);
        if !x509_oid(b,q) {return 0;}
        if q-b==8 && cr_load64be(b)==0x2b06010505070301 {server=1;}
        p=q;
    }
    return server;
}

// AuthorityKeyIdentifier supports a key ID and/or an issuer+serial pair.
// For the latter require a single directoryName, compared to the signing
// certificate's issuer Name, not to the signing certificate's subject.
fn x509_authority(p,end,cert) {
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    if p>=end {return 0;}
    if load8(p)==128 {
        let q=x509_end(p,end,128);
        if !q || x509_body(p)==q {return 0;}
        x509_range(cert+160,x509_body(p),q);
        p=q;
    }
    if p==end {return 1;}
    let serial=x509_end(p,end,161);
    if !serial || x509_end(serial,end,130)!=end {return 0;}
    let name=x509_body(p);
    if x509_end(name,serial,164)!=serial {return 0;}
    name=x509_body(name);
    if x509_end(name,serial,48)!=serial || !x509_name(x509_body(name),serial,0) {return 0;}
    let b=x509_body(serial);
    if end-b>20 || !x509_uint(b,end-b,0) {return 0;}
    x509_range(cert+192,name,serial);
    return x509_range(cert+208,b,end);
}

// Compare all previous extension OIDs, even unknown/noncritical ones. The
// extension count and OID width caps keep this scan small without a hash table.
fn x509_unique(first,p,oid,n) {
    while first<p {
        let q=x509_end(first,p,48);
        if !q {return 0;}
        let other=x509_body(first);
        let stop=x509_end(other,q,6);
        if !stop {return 0;}
        let b=x509_body(other);
        if stop-b==n && crypto_equal(b,oid,n) {return 0;}
        first=q;
    }
    return 1;
}

// Classify 2.5.29.*. Unsupported constraints must fail even if sent as
// noncritical. Never silently accept a TLS Feature ("must staple") or proxy.
fn x509_extension_id(p,n) {
    if n==3 && load8(p)==85 && load8(p+1)==29 {
        let id=load8(p+2);
        if id==30 || id==33 || id==36 || id==54 {return -1;}
        return id;
    }
    if n==8 {
        let id=cr_load64be(p);
        if id==0x2b06010505070118 || id==0x2b0601050507010e {return -1;}
    }
    return 0;
}

// [3] EXPLICIT Extensions, including its tag. No unique-ID fields or extra
// fields may intervene after SPKI. A non-CA leaf may omit basicConstraints.
fn x509_extensions(p,end,cert,ca,below,host,hn,empty_subject) {
    if x509_end(p,end,163)!=end {return 0;}
    p=x509_body(p);
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    let first=p;
    let count=0;
    let basic=0;
    let san=0;
    while p<end {
        if count>=64 {return 0;}
        count=count+1;
        let q=x509_end(p,end,48);
        if !q {return 0;}
        let obj=x509_body(p);
        let v=x509_end(obj,q,6);
        if !v || v>=q {return 0;}
        let oid=x509_body(obj);
        if !x509_oid(oid,v) || !x509_unique(first,p,oid,v-oid) {return 0;}
        let id=x509_extension_id(oid,v-oid);
        if id<0 {return 0;}
        let critical=0;
        if load8(v)==1 {
            if q-v<3 || load8(v+1)!=1 || load8(v+2)!=255 {return 0;}
            critical=1;
            v=v+3;
        }
        if x509_end(v,q,4)!=q {return 0;}
        v=x509_body(v);
        if id==19 {
            if (ca && !critical) || !x509_basic(v,q,ca,below) {return 0;}
            basic=1;
        }else if id==15 {
            if !x509_usage(v,q,ca,load64(cert)) {return 0;}
        }else if id==37 {
            if !x509_eku(v,q) {return 0;}
        }else if id==17 {
            if (empty_subject && !critical) || !x509_san(v,q,host,hn,ca) {return 0;}
            san=1;
        }else if critical {return 0;}
        else if id==14 {
            if x509_end(v,q,4)!=q || x509_body(v)==q {return 0;}
            x509_range(cert+144,x509_body(v),q);
        }else if id==35 {
            if !x509_authority(v,q,cert) {return 0;}
        }
        p=q;
    }
    if ca {return basic;}
    return san;
}
