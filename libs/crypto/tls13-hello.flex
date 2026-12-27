// A full TLS 1.3 handshake with X25519, no early data, PSKs or renegotiation.
// Unsupported negotiation paths fail rather than retrying at an older version.
import "tls13-record.flex";
import "x509.flex";

fn ct13_header(p,type,n) {
    store8(p,type);
    return ct13_put24(p+1,n-4);
}
fn ct13_ext(p,type,len) {
    ct13_put16(p,type);
    return ct13_put16(p+2,len);
}
fn ct13_send_client_hello(s) {
    let m=ct13_msg(s);
    let p=ct13_put16(m+4,0x0303);
    if !crypto_random(p,32) || !crypto_random(ct13_private(s),32) || !crypto_random(ct13_sid(s),32) {return 0;}
    store8(p+32,32);
    cr_copy(p+33,ct13_sid(s),32);
    store64(s+144,32);
    p=p+65;
    let suite=load64(s+136);
    if !suite {
        p=ct13_put16(p,4);
        p=ct13_put16(p,0x1303);
        p=ct13_put16(p,0x1301);
    }else {
        p=ct13_put16(p,2);
        p=ct13_put16(p,suite);
    }
    store8(p,1);store8(p+1,0);
    let ext=p+2;
    let hn=load64(s+112);
    p=ct13_ext(ext+2,0,hn+5);
    ct13_put16(p,hn+3);
    store8(p+2,0);
    ct13_put16(p+3,hn);
    cr_copy(p+5,ct13_host(s),hn);
    p=ct13_ext(p+5+hn,43,3);
    store8(p,2);
    ct13_put16(p+1,0x0304);
    p=ct13_ext(p+3,10,4);
    ct13_put16(p,2);
    ct13_put16(p+2,29);
    p=ct13_ext(p+4,13,6);
    ct13_put16(p,4);
    ct13_put16(p+2,0x0403);
    ct13_put16(p+4,0x0807);
    p=ct13_ext(p+6,51,38);
    ct13_put16(p,36);
    ct13_put16(p+2,29);
    ct13_put16(p+4,32);
    if !crypto_x25519_public(ct13_private(s),p+6) {return 0;}
    p=p+38;
    ct13_put16(ext,p-ext-2);
    ct13_header(m,1,p-m);
    return ct13_send_handshake(s,m,p-m,0);
}

// Detect duplicate extension numbers in linear time with a 65536-bit set.
// Call only with a complete input span. An unknown code is never an index
// into the protocol state or an instruction to extend a parser's bounds.
fn ct13_extensions(s,p,n) {
    let seen=ct13_stage(s);
    cr_fill(seen,0,8192);
    let i=0;
    while i<n {
        if n-i<4 {return 0;}
        let kind=ct13_u16(p+i);
        let len=ct13_u16(p+i+2);
        let b=seen+(kind>>3);
        let mask=1<<(kind&7);
        if (load8(b)&mask) || len>n-i-4 {return 0;}
        store8(b,load8(b)|mask);
        i=i+len+4;
    }
    return i==n;
}
// A ServerHello can select only an offered cipher, TLS 1.3 and X25519.
fn ct13_server_hello(s,m,n) {
    if n<44 || ct13_u16(m+4)!=0x0303 {return 0;}
    // RFC 8446 section 4.1.3 reserves this random for HelloRetryRequest.
    if cr_load64be(m+6)==0xcf21ad74e59a6111 && cr_load64be(m+14)==0xbe1d8c021e65b891
        && cr_load64be(m+22)==0xc2a211167abb8c5e && cr_load64be(m+30)==0x079e09e2c8a8339c {return 0;}
    let sid=load8(m+38);
    if sid!=load64(s+144) || n<44+sid || !crypto_equal(m+39,ct13_sid(s),sid) {return 0;}
    let p=m+39+sid;
    let suite=ct13_u16(p);
    if !ct13_suite_ok(suite) || (load64(s+136) && suite!=load64(s+136)) || load8(p+2) {return 0;}
    let len=ct13_u16(p+3);
    p=p+5;
    if len!=m+n-p || !ct13_extensions(s,p,len) {return 0;}
    let version=0;
    let key=0;
    while p<m+n {
        let kind=ct13_u16(p);
        let k=ct13_u16(p+2);
        p=p+4;
        if kind==43 {
            if k!=2 || ct13_u16(p)!=0x0304 {return 0;}
            version=1;
        }else if kind==51 {
            if k!=36 || ct13_u16(p)!=29 || ct13_u16(p+2)!=32 {return 0;}
            key=p+4;
        }else {return 0;}
        p=p+k;
    }
    if !key || !version {return 0;}
    let shared=ct13_work(s)+320;
    store64(s+16,suite);
    if !crypto_x25519(ct13_private(s),key,shared) || !ct13_append(s,m,n) || !ct13_handshake_keys(s,shared) {return 0;}
    store64(s,2);
    return 1;
}
fn ct13_encrypted_extensions(s,m,n) {
    if n<6 || ct13_u16(m+4)!=n-6 || !ct13_extensions(s,m+6,n-6) {return 0;}
    let at=6;
    while at<n {
        let kind=ct13_u16(m+at);
        let len=ct13_u16(m+at+2);
        if kind==0 {
            if len!=0 {return 0;}
        }else if kind==10 {
            if len<4 || (len&1) || ct13_u16(m+at+4)!=len-2 {return 0;}
        }else {return 0;}
        at=at+4+len;
    }
    store64(s,3);
    return ct13_append(s,m,n);
}

fn ct13_offers(p,n,value) {
    if n<2 || (n&1) {return 0;}
    let i=0;
    while i<n {
        if ct13_u16(p+i)==value {return 1;}
        i=i+2;
    }
    return 0;
}
fn ct13_client_share(p,n) {
    if n<2 || ct13_u16(p)!=n-2 {return 0;}
    let i=2;
    let share=0;
    while i<n {
        if n-i<4 {return 0;}
        let k=ct13_u16(p+i+2);
        if !k || k>n-i-4 {return 0;}
        if ct13_u16(p+i)==29 {
            if share || k!=32 {return 0;}
            share=p+i+4;
        }
        i=i+4+k;
    }
    return share;
}
fn ct13_client_extensions(s,p,n) {
    if !ct13_extensions(s,p,n) {return 0;}
    let group=0;
    let version=0;
    let signature=0;
    let key=0;
    let i=0;
    while i<n {
        let kind=ct13_u16(p+i);
        let len=ct13_u16(p+i+2);
        let q=p+i+4;
        if kind==0 {
            if len<6 || ct13_u16(q)!=len-2 || load8(q+2)!=0 || ct13_u16(q+3)!=len-5 || !x509_dns(q+5,len-5,0) {return 0;}
            store64(s+152,1);
        }else if kind==43 {
            if len<3 || load8(q)!=len-1 {return 0;}
            version=ct13_offers(q+1,len-1,0x0304);
        }else if kind==10 {
            if len<4 || ct13_u16(q)!=len-2 {return 0;}
            group=ct13_offers(q+2,len-2,29);
        }else if kind==13 {
            if len<4 || ct13_u16(q)!=len-2 {return 0;}
            signature=ct13_offers(q+2,len-2,load64(s+96));
        }else if kind==51 {
            key=ct13_client_share(q,len);
        }else if kind==42 || kind==44 || (kind==41 && i+4+len!=n) {
            return 0;
        }
        i=i+4+len;
    }
    if !group || !version || !signature {return 0;}
    return key;
}
fn ct13_client_hello(s,m,n) {
    if n<45 || ct13_u16(m+4)!=0x0303 {return 0;}
    let sid=load8(m+38);
    if sid>32 || n<45+sid {return 0;}
    let p=m+39+sid;
    let len=ct13_u16(p);
    if len<2 || (len&1) || len>m+n-p-6 {return 0;}
    p=p+2;
    let suite=0;
    let i=0;
    while i<len && !suite {
        let v=ct13_u16(p+i);
        if ct13_suite_ok(v) {suite=v;}
        i=i+2;
    }
    p=p+len;
    if !suite || load8(p)!=1 || load8(p+1)!=0 || ct13_u16(p+2)!=m+n-p-4 {return 0;}
    let key=ct13_client_extensions(s,p+4,m+n-p-4);
    if !key || !ct13_append(s,m,n) {return 0;}
    store64(s+16,suite);
    store64(s+144,sid);
    cr_copy(ct13_sid(s),m+39,sid);
    let shared=ct13_work(s)+320;
    return crypto_random(ct13_private(s),32) && crypto_x25519(ct13_private(s),key,shared);
}
fn ct13_send_server_hello(s) {
    let m=ct13_msg(s);
    let p=ct13_put16(m+4,0x0303);
    if !crypto_random(p,32) {return 0;}
    let sid=load64(s+144);
    store8(p+32,sid);
    cr_copy(p+33,ct13_sid(s),sid);
    p=ct13_put16(p+33+sid,load64(s+16));
    store8(p,0);
    p=ct13_put16(p+1,46);
    p=ct13_ext(p,43,2);
    p=ct13_put16(p,0x0304);
    p=ct13_ext(p,51,36);
    ct13_put16(p,29);
    ct13_put16(p+2,32);
    if !crypto_x25519_public(ct13_private(s),p+4) {return 0;}
    let n=p+36-m;
    ct13_header(m,2,n);
    if !ct13_send_handshake(s,m,n,0) || !ct13_handshake_keys(s,ct13_work(s)+320) {return 0;}
    let size=6;
    if load64(s+152) {ct13_ext(m+6,0,0);size=10;}
    ct13_put16(m+4,size-6);
    ct13_header(m,8,size);
    return ct13_send_handshake(s,m,size,1);
}
