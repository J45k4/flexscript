// One ClientHello and one version policy for both client engines.
// The wrapper owns this object, the caller retains the immutable CA store.
// No network state, solution cache, fallback reconnects or process globals.
import "trust-memory.flex";
import "verify-names.flex";
import "../crypto/tls13-keys.flex";
import "../crypto/p256.flex";
import "../crypto/curve25519-x.flex";

fn nt_hello_capacity() {return 5120;}
fn nt_hello_alloc_size() {return 512+nt_hello_capacity();}
fn nt_hello_free(h) {return cr_free(h,nt_hello_alloc_size());}
fn nt_hello_trust(h) {return load64(h);}
fn nt_hello_now(h) {return load64(h+8);}
fn nt_hello_host_size(h) {return load64(h+16);}
fn nt_hello_identity(h) {return load64(h+24);}
fn nt_hello_alpn(h) {return load64(h+32);}
fn nt_hello_min(h) {return load64(h+40);}
fn nt_hello_max(h) {return load64(h+48);}
fn nt_hello_suite(h) {return load64(h+56);}
fn nt_hello_group(h) {return load64(h+64);}
fn nt_hello_retried(h) {return load64(h+72);}
fn nt_hello_size(h) {return load64(h+80);}
fn nt_hello_random(h) {return h+96;}
fn nt_hello_sid(h) {return h+128;}
fn nt_hello_secret(h) {return h+160;}
fn nt_hello_host(h) {return h+192;}
fn nt_hello_bytes(h) {return h+512;}

// Only ECDHE and AEAD suites. A pinned suite narrows the version offer
// too, so no advertised version can have an empty set of ciphers.
fn nt_suite_version(suite) {
    if suite==0x1301 || suite==0x1302 || suite==0x1303 {return 0x0304;}
    if suite==0xc02b || suite==0xc02c || suite==0xc02f || suite==0xc030
        || suite==0xcca8 || suite==0xcca9 {return 0x0303;}
    return 0;
}
fn nt_policy_ok(alpn,low,high,suite,group) {
    if low<0x0303 || high>0x0304 || low>high || alpn<0 || alpn>3 {return 0;}
    if group!=29 && group!=23 {return 0;}
    let v=nt_suite_version(suite);
    return !suite || (v>=low && v<=high);
}
fn nt_suite_allowed(low,high,pin,suite) {
    let v=nt_suite_version(suite);
    return v && v>=low && v<=high && (!pin || suite==pin);
}
fn nt_hello_offers(h,suite) {
    return nt_suite_allowed(nt_hello_min(h),nt_hello_max(h),nt_hello_suite(h),suite);
}
fn nt_hello_signature(h,scheme) {
    return scheme==0x0403 || scheme==0x0503 || scheme==0x0603 || scheme==0x0807
        || scheme==0x0804 || scheme==0x0805 || scheme==0x0806
        || scheme==0x0401 || scheme==0x0501 || scheme==0x0601;
}
fn nt_write_suites(h,p) {
    let q=p+2;
    if nt_hello_suite(h) {
        q=ct13_put16(q,nt_hello_suite(h));
    }else {
        if nt_hello_max(h)==0x0304 {
            q=ct13_put16(q,0x1303);
            q=ct13_put16(q,0x1301);
            q=ct13_put16(q,0x1302);
        }
        if nt_hello_min(h)==0x0303 {
            q=ct13_put16(q,0xcca9);
            q=ct13_put16(q,0xcca8);
            q=ct13_put16(q,0xc02b);
            q=ct13_put16(q,0xc02f);
            q=ct13_put16(q,0xc02c);
            q=ct13_put16(q,0xc030);
        }
    }
    ct13_put16(p,q-p-2);
    return q;
}
fn nt_ext(p,type,n) {
    ct13_put16(p,type);
    return ct13_put16(p+2,n);
}
fn nt_write_signatures(h,p) {
    let q=p+6;
    q=ct13_put16(q,0x0403);
    q=ct13_put16(q,0x0503);
    q=ct13_put16(q,0x0807);
    q=ct13_put16(q,0x0804);
    q=ct13_put16(q,0x0805);
    q=ct13_put16(q,0x0806);
    q=ct13_put16(q,0x0401);
    q=ct13_put16(q,0x0501);
    q=ct13_put16(q,0x0601);
    q=ct13_put16(q,0x0603);
    nt_ext(p,13,q-p-4);
    ct13_put16(p+4,q-p-6);
    return q;
}

// RFC 7301. The server must return exactly one complete, offered name.
// In this profile the two valid extension lengths are disjoint.
fn nt_alpn_choice(mask,p,n) {
    if n==5 && (mask&2) && ct13_u16(p)==3 && load8(p+2)==2
        && ct13_u16(p+3)==0x6832 {return 2;}
    if n==11 && (mask&1) && ct13_u16(p)==9 && load8(p+2)==8
        && cr_load64be(p+3)==0x687474702f312e31 {return 1;}
    return -1;
}
fn nt_hello_select_alpn(h,p,n) {
    if !cr_span(p,n) {return -1;}
    return nt_alpn_choice(nt_hello_alpn(h),p,n);
}
fn nt_write_alpn(mask,p) {
    if !mask {return p;}
    let q=p+6;
    if mask&2 {
        store8(q,2);
        q=ct13_put16(q+1,0x6832);
    }
    if mask&1 {
        store8(q,8);
        cr_store64be(q+1,0x687474702f312e31);
        q=q+9;
    }
    nt_ext(p,16,q-p-4);
    ct13_put16(p+4,q-p-6);
    return q;
}

fn nt_write_key_share(h,p) {
    let group=nt_hello_group(h);
    let len=32;
    if group==23 {len=65;}
    nt_ext(p,51,len+6);
    ct13_put16(p+4,len+4);
    ct13_put16(p+6,group);
    ct13_put16(p+8,len);
    if group==23 {
        store8(p+10,4);
        if !crypto_p256_public(nt_hello_secret(h),p+11) {return 0;}
    }else if !crypto_x25519_public(nt_hello_secret(h),p+10) {return 0;}
    return p+10+len;
}
fn nt_write_sni(p,host,hn) {
    nt_ext(p,0,hn+5);
    ct13_put16(p+4,hn+3);
    store8(p+6,0);
    ct13_put16(p+7,hn);
    cr_copy(p+9,host,hn);
    return p+9+hn;
}
fn nt_write_versions(p,low) {
    let n=2;
    if low==0x0303 {n=4;}
    nt_ext(p,43,n+1);
    store8(p+4,n);
    ct13_put16(p+5,0x0304);
    if n==4 {ct13_put16(p+7,0x0303);}
    return p+5+n;
}
fn nt_write_legacy(p) {
    // Uncompressed points, extended_master_secret and initial renegotiation_info.
    nt_ext(p,11,2);store8(p+4,1);store8(p+5,0);
    nt_ext(p+6,23,0);
    nt_ext(p+10,0xff01,1);store8(p+14,0);
    return p+15;
}
// Upper bounds include vector lengths and extension type/length fields.
// The 95-byte prefix covers up to nine suites and the extensions length.
fn nt_hello_bound(hn,cn) {
    if hn<1 || hn>253 || cn<0 || cn>4096 {return 0;}
    return 95+9+hn+9+10+26+15+18+75+6+cn;
}
fn nt_encode_hello(h,cookie,n) {
    let hn=nt_hello_host_size(h);
    let bound=nt_hello_bound(hn,n);
    if !bound || bound>nt_hello_capacity() {return 0;}
    let m=nt_hello_bytes(h);
    ct13_put16(m+4,0x0303);
    cr_copy(m+6,nt_hello_random(h),32);
    store8(m+38,32);
    cr_copy(m+39,nt_hello_sid(h),32);
    let p=nt_write_suites(h,m+71);
    store8(p,1);store8(p+1,0);
    let ext=p+2;
    p=ext+2;
    if nt_hello_identity(h)==1 {p=nt_write_sni(p,nt_hello_host(h),hn);}
    if nt_hello_max(h)==0x0304 {p=nt_write_versions(p,nt_hello_min(h));}
    nt_ext(p,10,6);
    ct13_put16(p+4,4);
    ct13_put16(p+6,29);
    ct13_put16(p+8,23);
    p=nt_write_signatures(h,p+10);
    if nt_hello_min(h)==0x0303 {p=nt_write_legacy(p);}
    p=nt_write_alpn(nt_hello_alpn(h),p);
    if nt_hello_max(h)==0x0304 {
        p=nt_write_key_share(h,p);
        if !p {return 0;}
    }
    if n {
        nt_ext(p,44,n+2);
        ct13_put16(p+4,n);
        cr_copy(p+6,cookie,n);
        p=p+6+n;
    }
    if p-m>bound {return 0;}
    ct13_put16(ext,p-ext-2);
    store8(m,1);
    ct13_put24(m+1,p-m-4);
    store64(h+80,p-m);
    return 1;
}

// A uniformly sampled 256-bit value occasionally lies outside the P-256
// scalar range. Resample only for a new share, never a cookie-only retry.
fn nt_fresh_share(h,cookie,n) {
    let remaining=4;
    while remaining {
        if !crypto_random(nt_hello_secret(h),32) {return 0;}
        if nt_encode_hello(h,cookie,n) {return 1;}
        if nt_hello_group(h)!=23 {return 0;}
        remaining=remaining-1;
    }
    return 0;
}

// A cookie-only retry preserves the key share. A selected group must be
// supported and different from the first share. The random and session ID
// are fixed across both ClientHellos (RFC 8446 section 4.1.4).
fn nt_retry_ok(maximum,retried,first,group,n) {
    if maximum!=0x0304 || retried || n<0 || n>4096 {return 0;}
    if !group {return n>0;}
    return group!=first && (group==23 || group==29);
}
fn nt_hello_retry(h,group,cookie,n) {
    if !h || !nt_retry_ok(nt_hello_max(h),nt_hello_retried(h),nt_hello_group(h),group,n)
        || !cr_span(cookie,n) || cr_overlap(h,nt_hello_alloc_size(),cookie,n) {return 0;}
    store64(h+72,1);
    if group {
        store64(h+64,group);
        return nt_fresh_share(h,cookie,n);
    }
    return nt_encode_hello(h,cookie,n);
}
fn nt_hello_new(host,hn,trust,now,alpn,low,high,suite,group) {
    if !nt_policy_ok(alpn,low,high,suite,group) || now<0 || !tls_trust_count(trust) {return 0;}
    let kind=tls_verify_identity(host,hn);
    if !kind {return 0;}
    if suite {low=nt_suite_version(suite);high=low;}
    let h=cr_alloc(nt_hello_alloc_size());
    if !h {return 0;}
    store64(h,trust);store64(h+8,now);store64(h+16,hn);store64(h+24,kind);
    store64(h+32,alpn);store64(h+40,low);store64(h+48,high);store64(h+56,suite);
    store64(h+64,group);store64(h+72,0);store64(h+80,0);
    cr_copy(nt_hello_host(h),host,hn);store8(nt_hello_host(h)+hn,0);
    if !crypto_random(nt_hello_random(h),64) {return nt_hello_free(h);}
    if high==0x0304 {
        if !nt_fresh_share(h,0,0) {return nt_hello_free(h);}
    }else if !nt_encode_hello(h,0,0) {return nt_hello_free(h);}
    return h;
}
