// Borrow the strict ASCII DNS and literal IP codecs. Neither performs I/O.
import "../crypto/x509-extensions.flex";
import "../ssh/dns.flex";

// A 24-byte reference holds 1 followed by an ASCII pointer/length pair,
// or the exact byte count (4 or 16) followed by the binary address.
fn tv_reference(host,hn,ref) {
    if hn<1 || hn>253 || !cr_span(host,hn) {return 0;}
    if x509_dns(host,hn,0) {
        store64(ref,1);store64(ref+8,host);store64(ref+16,hn);
        return 1;
    }
    if snd_ipv4(host,hn,ref+8) {store64(ref,4);return 2;}
    if snd_ipv6(host,hn,ref+8) {store64(ref,16);return 2;}
    return 0;
}

// 1 denotes DNS (send SNI), 2 a bare numeric address, 0 an invalid input.
fn tls_verify_identity(host,hn) {
    let ref=cr_alloc(24);
    if !ref {return 0;}
    let kind=tv_reference(host,hn,ref);
    cr_free(ref,24);
    return kind;
}

fn tv_ip_size(n) {return n==4 || n==16;}

fn tv_ip_match(ref,p,n) {
    if !tv_ip_size(n) || load64(ref)!=n {return 0;}
    if n==4 {return cr_load32be(ref+8)==cr_load32be(p);}
    return crypto_equal(ref+8,p,16);
}

// Negative IDs denote unsupported constraints or mandatory TLS features.
// Only extensions we fully process may carry the critical flag.
fn tv_extension_allowed(id,critical) {
    return id>=0 && (!critical || id==15 || id==17 || id==19 || id==37);
}

// Validate the full SAN list, including entries after a match. DNS and IP
// identities cannot cross-match. CAs and clients have no DNS/IP reference.
fn tv_san(p,end,ref,critical) {
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    if p>=end {return 0;}
    let matched=!ref;
    while p<end {
        let tag=load8(p);
        let q=x509_end(p,end,tag);
        if !q {return 0;}
        let b=x509_body(p);
        let n=q-b;
        if tag==130 {
            if !x509_dns(b,n,1) {return 0;}
            if !matched && load64(ref)==1 && x509_dns_match(b,n,load64(ref+8),load64(ref+16)) {matched=1;}
        }else if tag==135 {
            if !tv_ip_size(n) {return 0;}
            if !matched && tv_ip_match(ref,b,n) {matched=1;}
        }else if critical {return 0;}
        else if tag==129 || tag==134 {
            // rfc822Name or URI. Check IA5 syntax but never match it.
            if !x509_attribute(22,b,q) {return 0;}
        }else if tag==164 {
            if x509_end(b,q,48)!=q || !x509_name(x509_body(b),q,0) {return 0;}
        }else if tag!=136 || !x509_oid(b,q) {return 0;}
        p=q;
    }
    return matched;
}

// EKU, if present, must explicitly permit the selected purpose at every
// depth. Validate the whole sequence, including OIDs after id-kp-clientAuth.
fn tv_client_oid(p,n) {
    return n==8 && cr_load64be(p)==0x2b06010505070302;
}
fn tv_eku(p,end,client) {
    if !client {return x509_eku(p,end);}
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    let found=0;
    while p<end {
        let q=x509_end(p,end,6);
        if !q {return 0;}
        let b=x509_body(p);
        if !x509_oid(b,q) {return 0;}
        if tv_client_oid(b,q-b) {found=1;}
        p=q;
    }
    return found;
}

fn tv_leaf_names(client,empty_subject,san) {
    return san || (client && !empty_subject);
}

// Roles are 0 for the end entity, 1 for peer CAs and 2 only for anchors
// read from the trust store. Keep basicConstraints for the pathLen check
// once the number of non-self-issued CAs below this node is known.
fn tv_extensions(p,end,cert,role,ref,empty_subject,client) {
    if x509_end(p,end,163)!=end {return 0;}
    p=x509_body(p);
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    if p==end {return 0;}
    let first=p;
    let count=0;
    let ca=role!=0;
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
        let critical=0;
        if load8(v)==1 {
            if q-v<3 || load8(v+1)!=1 || load8(v+2)!=255 {return 0;}
            critical=1;v=v+3;
        }
        if !tv_extension_allowed(id,critical) || x509_end(v,q,4)!=q {return 0;}
        v=x509_body(v);
        if id==19 {
            if (role==1 && !critical) || !x509_basic(v,q,ca,0) {return 0;}
            store64(cert+8,v);store64(cert+16,q);
        }else if id==15 {
            if !x509_usage(v,q,ca,load64(cert+224)) {return 0;}
        }else if id==37 {
            if !tv_eku(v,q,client) {return 0;}
        }else if id==17 {
            if (empty_subject && !critical) || !tv_san(v,q,ref,critical) {return 0;}
            san=1;
        }else if id==14 {
            if x509_end(v,q,4)!=q || x509_body(v)==q {return 0;}
            x509_range(cert+144,x509_body(v),q);
        }else if id==35 {
            if !x509_authority(v,q,cert) {return 0;}
        }
        p=q;
    }
    if ca {return load64(cert+8)!=0;}
    return tv_leaf_names(client,empty_subject,san);
}
