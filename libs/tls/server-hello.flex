// Initial TLS 1.2/1.3 negotiation. Parse and validate the entire offer
// before selecting an identity, signing a transcript or looking up a ticket.
import "server-input.flex";

requires writable_bytes(seen,8192) && id>=0 && id<=65535;
reads bytes(seen+(id>>3),1);
modifies bytes(seen+(id>>3),1);
ensures result==((old(load8(seen+(id>>3)))&(1<<(id&7)))==0);
ensures load8(seen+(id>>3))==(old(load8(seen+(id>>3)))|(1<<(id&7)));
fn nts_mark(seen,id) {
    let p=seen+(id>>3);
    let bit=1<<(id&7);
    if load8(p)&bit {return 0;}
    store8(p,load8(p)|bit);
    return 1;
}
fn nts_ext_ok(kind,n,left) {
    if n<0 || n>65535 || left<4 || left>65535 || n>left-4 {return 0;}
    if kind==41 {return n==left-4;}
    if kind==42 || kind==44 {return 0;} // no early data or retry cookies
    if kind==23 {return n==0;}
    if kind==0xff01 {return n==1;}
    return 1;
}
fn nts_index(h,p,end) {
    let seen=nts_seen(h);
    cr_fill(seen,0,8192);
    store64(h+96,p);
    while p<end {
        if end-p<4 {return 0;}
        let id=ct13_u16(p);let n=ct13_u16(p+2);
        if !nts_ext_ok(id,n,end-p) || !nts_mark(seen,id) {return 0;}
        if id==0xff01 && load8(p+4) {return 0;}
        if id==21 {
            let i=0;
            while i<n {
                if load8(p+4+i) {return 0;}
                i=i+1;
            }
        }
        p=p+4+n;
    }
    return 1;
}
// All vector helpers take the four-byte extension header or zero.
fn nts_vector(ext) {
    if !ext {return 0;}
    let n=ct13_u16(ext+2);
    if n<4 || (n&1) || ct13_u16(ext+4)!=n-2 {return 0;}
    return n-2;
}
requires n>=0 && n<=65535 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==0 || result==1;
ensures !result || (n>=2 && value>=0 && value<=65535);
fn nts_offered(p,n,value) {
    let i=0;
    invariant i>=0 && i<=n;
    decreases n-i;
    while i+2<=n {
        if ct13_u16(p+i)==value {return 1;}
        i=i+2;
    }
    return 0;
}
fn nts_choose_version(low,high,v12,v13,fallback) {
    if !nts_version_range(low,high) {return 0;}
    if high==0x0304 && v13 {return 0x0304;}
    if low==0x0303 && v12 && !(fallback && high==0x0304) {return 0x0303;}
    return 0;
}
fn nts_versions(h,fallback) {
    let v12=1;let v13=0;
    let ext=nts_extension(h,43);
    if ext {
        let n=ct13_u16(ext+2);
        if n<3 || !(n&1) || load8(ext+4)!=n-1 {return 0;}
        v12=nts_offered(ext+5,n-1,0x0303);
        v13=nts_offered(ext+5,n-1,0x0304);
    }
    return nts_choose_version(load64(nts_config(h)+32),nts_max_version(h),v12,v13,fallback);
}
fn nts_select_protocol(mask,offered,present) {
    if !present || !mask {
        if mask==2 {return -1;}
        return 0;
    }
    if mask&offered&2 {return 2;}
    if mask&offered&1 {return 1;}
    return -1;
}
fn nts_protocol(mask,ext) {
    if !ext {return nts_select_protocol(mask,0,0);}
    let n=ct13_u16(ext+2);
    if n<4 || ct13_u16(ext+4)!=n-2 {return -1;}
    let p=ext+6;let end=ext+4+n;let offered=0;
    while p<end {
        let len=load8(p);p=p+1;
        if !len || len>end-p {return -1;}
        if len==2 && ct13_u16(p)==0x6832 {offered=offered|2;}
        if len==8 && cr_load64be(p)==0x687474702f312e31 {offered=offered|1;}
        p=p+len;
    }
    return nts_select_protocol(mask,offered,1);
}
fn nts_select_identity(h) {
    let ext=nts_extension(h,0);
    if ext {
        let n=ct13_u16(ext+2);
        if n<6 || n>258 || ct13_u16(ext+4)!=n-2 || load8(ext+6) || ct13_u16(ext+7)!=n-5
            || !x509_dns(ext+9,n-5,0) {return 0;}
        store64(h+72,ext+9);store64(h+80,n-5);
    }
    return nts_lookup(nts_config(h),nts_sni(h),nts_sni_size(h));
}
fn nts_suite_matches(version,kind,suite) {
    if kind!=1 && kind!=2 && kind!=4 {return 0;}
    if version==0x0304 {return suite==0x1301 || suite==0x1302 || suite==0x1303;}
    if version!=0x0303 {return 0;}
    if kind==1 {return suite==0xc02f || suite==0xc030 || suite==0xcca8;}
    return (kind==2 || kind==4) && (suite==0xc02b || suite==0xc02c || suite==0xcca9);
}
fn nts_cipher(version,kind,p,n) {
    let i=0;
    while i<n {
        let suite=ct13_u16(p+i);
        if nts_suite_matches(version,kind,suite) {return suite;}
        i=i+2;
    }
    return 0;
}
fn nts_sign_allowed(version,kind,scheme) {
    if version!=0x0303 && version!=0x0304 {return 0;}
    if kind==4 {return scheme==0x0807;}
    if kind==2 {return scheme==0x0403;}
    if kind!=1 {return 0;}
    if scheme==0x0804 || scheme==0x0805 || scheme==0x0806 {return 1;}
    return version==0x0303 && (scheme==0x0401 || scheme==0x0501 || scheme==0x0601);
}
// Prefer RSA-PSS even if a TLS 1.2 client lists PKCS#1 v1.5 first.
fn nts_signature(version,kind,ext) {
    let n=nts_vector(ext);let i=0;let legacy=0;
    while i<n {
        let scheme=ct13_u16(ext+6+i);
        if nts_sign_allowed(version,kind,scheme) {
            if kind!=1 || scheme>=0x0804 {return scheme;}
            if !legacy {legacy=scheme;}
        }
        i=i+2;
    }
    return legacy;
}
fn nts_formats(ext) {
    if !ext {return 1;}
    let n=ct13_u16(ext+2);
    if n<2 || load8(ext+4)!=n-1 {return 0;}
    let i=1;
    while i<n {
        if !load8(ext+4+i) {return 1;}
        i=i+1;
    }
    return 0;
}
fn nts_share_length(group,n) {
    if group==29 {return n==32;}
    if group==23 {return n==65;}
    return n>=1 && n<=65535;
}
// A client's shares must be an ordered subset of supported_groups. The
// search through that list only moves forward, including for unknown groups.
fn nts_shares(h,groups,n,ext) {
    if !ext {return 0;}
    let size=ct13_u16(ext+2);
    if size<7 || ct13_u16(ext+4)!=size-2 {return 0;}
    let p=ext+6;let end=ext+4+size;
    let x=0;let ec=0;let i=0;
    let seen=nts_seen(h);
    cr_fill(seen,0,8192);
    while p<end {
        if end-p<4 {return 0;}
        let id=ct13_u16(p);let k=ct13_u16(p+2);p=p+4;
        if k>end-p || !nts_share_length(id,k) || !nts_mark(seen,id) {return 0;}
        while i<n && ct13_u16(groups+i)!=id {i=i+2;}
        if i>=n {return 0;}
        i=i+2;
        if id==29 {x=p;}
        if id==23 {
            if load8(p)!=4 {return 0;}
            ec=p;
        }
        p=p+k;
    }
    if x {store64(h+64,x);return 29;}
    if ec {store64(h+64,ec);return 23;}
    return 0;
}
fn nts_group_choice(h) {
    let ext=nts_extension(h,10);
    let n=nts_vector(ext);
    if !n {return 0;}
    if nts_version(h)==0x0304 {return nts_shares(h,ext+6,n,nts_extension(h,51));}
    if !nts_extension(h,23) || !nts_reneg(h) || !nts_formats(nts_extension(h,11)) {return 0;}
    if nts_offered(ext+6,n,29) {return 29;}
    if nts_offered(ext+6,n,23) {return 23;}
    return 0;
}
fn nts_suite_bytes(sid,n,size) {
    return sid>=0 && sid<=32 && n>=2 && !(n&1) && n<=65534
        && size>=47 && size<=nts_hello_limit() && 41+sid+n+4<=size;
}
fn nts_negotiate(h) {
    let m=nts_hello(h);let n=nts_hello_size(h);
    if !nts_complete(h) || n>nts_hello_limit() || ct13_u16(m+4)!=0x0303 {return 0;}
    let sid=nts_sid_size(h);
    if sid>32 || n<47+sid {return 0;}
    let suites=m+41+sid;let sn=ct13_u16(suites-2);
    if !nts_suite_bytes(sid,sn,n) {return 0;}
    let q=suites+sn;
    if load8(q)!=1 || load8(q+1) || ct13_u16(q+2)!=m+n-q-4 || !nts_index(h,q+4,m+n) {return 0;}
    let version=nts_versions(h,nts_offered(suites,sn,0x5600));
    if !version {return 0;}
    store64(h+24,version);
    store64(h+88,nts_offered(suites,sn,255) || nts_extension(h,0xff01)!=0);
    let cert_sigs=nts_extension(h,50);
    if (cert_sigs && !nts_vector(cert_sigs)) || !nts_psk_valid(h) {return 0;}
    let id=nts_select_identity(h);
    if !id {return 0;}
    let kind=tls_identity_kind(id);
    let scheme=nts_signature(version,kind,nts_extension(h,13));
    let suite=nts_cipher(version,kind,suites,sn);
    let protocol=nts_protocol(load64(nts_config(h)+48),nts_extension(h,16));
    let group=nts_group_choice(h);
    if !scheme || !suite || protocol<0 || !group {return 0;}
    store64(h+16,id);store64(h+32,suite);store64(h+40,scheme);
    store64(h+48,protocol);store64(h+56,group);
    return 1;
}
fn nts_parse(h,m,n) {
    if h<=0 || nts_hello_size(h) || n<47 || n>nts_hello_limit() || !cr_span(m,n)
        || cr_overlap(h,nts_hello_storage(),m,n) {return 0;}
    cr_copy(nts_hello(h),m,n);store64(h+104,n);
    return nts_negotiate(h);
}
