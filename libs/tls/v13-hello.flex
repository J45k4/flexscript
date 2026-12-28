// ServerHello, HelloRetryRequest and EncryptedExtensions. The transport's
// dispatch decision provides no evidence of a valid negotiated version.
import "v13-record.flex";
import "verify.flex";
import "../crypto/curve25519.flex";
import "../crypto/p256.flex";

fn nt13_retry_random(p) {
    return cr_load64be(p)==0xcf21ad74e59a6111 && cr_load64be(p+8)==0xbe1d8c021e65b891 &&
        cr_load64be(p+16)==0xc2a211167abb8c5e && cr_load64be(p+24)==0x079e09e2c8a8339c;
}
fn nt13_selection(previous,suite,offered,retry) {
    if !offered || !nt13_digest(suite) {return 0;}
    return !previous || (!retry && previous==suite);
}
fn nt13_retry_group(current,group) {
    return (group==23 || group==29) && group!=current;
}
fn nt13_cookie(p,n) {
    return n>=3 && n<=4098 && ct13_u16(p)==n-2;
}

// Only the two encodings corresponding to the offered key share are legal.
// The curve primitives additionally validate the point or reject a zero
// X25519 result. Return the offset of the peer key, excluding the SEC1 tag.
fn nt13_share_offset(p,n,current) {
    if n<4 || ct13_u16(p)!=current || ct13_u16(p+2)!=n-4 {return 0;}
    if current==29 && n==36 {return 4;}
    if current==23 && n==69 && load8(p+4)==4 {return 5;}
    return 0;
}
fn nt13_retry(s,m,n,group,cookie,len) {
    if (!group && !len) || !nt13_rewrite(s) || !nt13_append(s,m,n) {return 0;}
    let h=nt13_hello(s);
    if !nt_hello_retry(h,group,cookie,len) {return 0;}
    let p=nt_hello_bytes(h);
    let size=nt_hello_size(h);
    return nt13_append(s,p,size) && ct13_send_record(s,22,p,size,0);
}
fn nt13_agree(s,key) {
    let h=nt13_hello(s);
    let secret=nt_hello_secret(h);
    let shared=nt13_shared(s);
    let ok=0;
    if nt_hello_group(h)==29 {ok=crypto_x25519(secret,key,shared);}
    else if nt_hello_group(h)==23 {ok=crypto_p256(secret,key,shared);}
    nt13_forget_share(h);
    return ok && nt13_handshake_keys(s);
}
fn nt13_server_prefix(m,n,sid) {
    return n>=76 && ct13_u16(m+4)==0x0303 && load8(m+38)==32 &&
        crypto_equal(m+39,sid,32) && !load8(m+73) && ct13_u16(m+74)==n-76;
}
fn nt13_server_hello(s,m,n) {
    let h=nt13_hello(s);
    if !nt13_server_prefix(m,n,nt_hello_sid(h)) {return 0;}
    let retry=nt13_retry_random(m+6);
    let suite=ct13_u16(m+71);
    if !nt13_selection(load64(s+16),suite,nt_hello_offers(h,suite),retry) ||
        !ct13_extensions(s,m+76,n-76) {return 0;}

    let version=0;
    let key=0;
    let group=0;
    let cookie=0;
    let len=0;
    let p=m+76;
    while p<m+n {
        let kind=ct13_u16(p);
        let k=ct13_u16(p+2);
        p=p+4;
        if kind==43 {
            if k!=2 || ct13_u16(p)!=0x0304 {return 0;}
            version=1;
        }else if kind==51 {
            if retry {
                if k!=2 || !nt13_retry_group(nt_hello_group(h),ct13_u16(p)) {return 0;}
                group=ct13_u16(p);
            }else {
                let offset=nt13_share_offset(p,k,nt_hello_group(h));
                if !offset {return 0;}
                key=p+offset;
            }
        }else if kind==44 && retry {
            if !nt13_cookie(p,k) {return 0;}
            cookie=p+2;
            len=k-2;
        }else {return 0;}
        p=p+k;
    }
    if !version || !nt13_select(s,suite) {return 0;}
    if retry {return nt13_advance(s,2,1,nt13_retry(s,m,n,group,cookie,len));}
    return nt13_advance(s,2,0,key && nt13_append(s,m,n) && nt13_agree(s,key));
}

fn nt13_word_list(p,n) {
    return n>=4 && !(n&1) && ct13_u16(p)==n-2;
}
fn nt13_encrypted_extensions(s,m,n) {
    if n<6 || ct13_u16(m+4)!=n-6 || !ct13_extensions(s,m+6,n-6) {return 0;}
    let h=nt13_hello(s);
    let alpn=0;
    let p=m+6;
    while p<m+n {
        let kind=ct13_u16(p);
        let k=ct13_u16(p+2);
        p=p+4;
        if kind==0 {
            if k || nt_hello_identity(h)!=1 {return 0;}
        }else if kind==10 {
            if !nt13_word_list(p,k) {return 0;}
        }else if kind==16 {
            alpn=nt_hello_select_alpn(h,p,k);
            if alpn<1 || alpn>2 || !(nt_hello_alpn(h)&alpn) {return 0;}
        }else {return 0;}
        p=p+k;
    }
    if !alpn && nt_hello_alpn(h)==2 {return 0;}
    store64(s+104,alpn);
    return nt13_append(s,m,n);
}
