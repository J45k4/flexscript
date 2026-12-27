// Internal, read-only Name and GeneralNames checks. Names in the path are
// compared as complete DER encodings. Common names never establish identity.
import "x509-der.flex";

fn x509_lower(c) {
    if c>=65 && c<=90 {return c+32;}
    return c;
}

fn x509_letter(c) {return c>=65 && c<=90 || c>=97 && c<=122;}

// ASCII DNS reference identities and dNSName patterns, with no trailing dot.
// The final label must contain a letter, excluding numeric IP literals.
fn x509_dns(p,n,pattern) {
    if n<1 || n>253 {return 0;}
    let wildcard=load8(p)==42;
    if wildcard {
        if !pattern || n<5 || load8(p+1)!=46 {return 0;}
        p=p+2;
        n=n-2;
    }
    let label=0;
    let letters=0;
    let i=0;
    while i<n {
        let c=load8(p+i);
        if c==46 {
            if i==label || load8(p+i-1)==45 {return 0;}
            label=i+1;
            letters=0;
        }else {
            if i-label>=63 {return 0;}
            if x509_letter(c) {letters=1;}
            else if c==45 {if i==label {return 0;}}
            else if c<48 || c>57 {return 0;}
        }
        i=i+1;
    }
    // At least two literal labels must follow a wildcard.
    return letters && load8(p+n-1)!=45 && (!wildcard || label!=0);
}

// Both names have passed x509_dns. A wildcard consumes only the first label,
// so the separator and every remaining byte must match at the same offset.
fn x509_dns_match(p,n,host,hn) {
    if load8(p)==42 {
        let first=0;
        while first<hn && load8(host+first)!=46 {first=first+1;}
        if !first || first==hn {return 0;}
        host=host+first;
        hn=hn-first;
        p=p+1;
        n=n-1;
    }
    if n!=hn {return 0;}
    let i=0;
    while i<n {
        if x509_lower(load8(p+i))!=x509_lower(load8(host+i)) {return 0;}
        i=i+1;
    }
    return 1;
}

// Accept DNS and binary IP SANs. IP entries never satisfy a DNS request.
// Validate the full list even after a match. CAs require no hostname match.
fn x509_san(p,end,host,hn,ca) {
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    if p>=end {return 0;}
    let matched=ca;
    while p<end {
        let tag=load8(p);
        let q=x509_end(p,end,tag);
        if !q {return 0;}
        let b=x509_body(p);
        if tag==130 {
            if !x509_dns(b,q-b,1) {return 0;}
            if !matched && x509_dns_match(b,q-b,host,hn) {matched=1;}
        }else if tag!=135 || (q-b!=4 && q-b!=16) {return 0;}
        p=q;
    }
    return matched;
}

fn x509_printable(c) {
    return x509_letter(c) || (c>=48 && c<=57) || c==32 || c==39 || c==40 || c==41 ||
           c==43 || c==44 || c==45 || c==46 || c==47 || c==58 || c==61 || c==63;
}

// Return the length of one scalar in a minimally encoded UTF8String.
fn x509_utf8(p,end) {
    let a=load8(p);
    if a<128 {return 1;}
    if a<194 || a>244 || end-p<2 {return 0;}
    let b=load8(p+1);
    if (b&192)!=128 {return 0;}
    if a<224 {return 2;}
    if end-p<3 || (load8(p+2)&192)!=128 {return 0;}
    if (a==224 && b<160) || (a==237 && b>=160) {return 0;}
    if a<240 {return 3;}
    if end-p<4 || (load8(p+3)&192)!=128 {return 0;}
    if (a==240 && b<144) || (a==244 && b>=144) {return 0;}
    return 4;
}

// Restricted directory attribute profile: UTF8String, PrintableString, IA5String.
fn x509_attribute(tag,p,end) {
    if p>=end || (tag!=12 && tag!=19 && tag!=22) {return 0;}
    while p<end {
        let c=load8(p);
        if c<32 || c==127 {return 0;}
        if tag==12 {
            let width=x509_utf8(p,end);
            if !width {return 0;}
            p=p+width;
        }else {
            if c>=128 || (tag==19 && !x509_printable(c)) {return 0;}
            p=p+1;
        }
    }
    return 1;
}

// Lexicographic SET OF order on adjacent complete AttributeTypeAndValue TLVs.
fn x509_sorted(prev,p,end) {
    let i=0;
    while i<p-prev && i<end-p {
        let a=load8(prev+i);
        let b=load8(p+i);
        if a!=b {return a<b;}
        i=i+1;
    }
    return p-prev<=end-p;
}

fn x509_name(p,end,empty_allowed) {
    if p==end {return empty_allowed;}
    while p<end {
        let set_end=x509_end(p,end,49);
        if !set_end {return 0;}
        p=x509_body(p);
        if p==set_end {return 0;}
        let prev=0;
        while p<set_end {
            let q=x509_end(p,set_end,48);
            if !q || (prev && !x509_sorted(prev,p,q)) {return 0;}
            prev=p;
            let oid=x509_body(p);
            let value=x509_end(oid,q,6);
            if !value || value>=q || !x509_oid(x509_body(oid),value) {return 0;}
            let tag=load8(value);
            if x509_end(value,q,tag)!=q || !x509_attribute(tag,x509_body(value),q) {return 0;}
            p=q;
        }
    }
    return 1;
}
