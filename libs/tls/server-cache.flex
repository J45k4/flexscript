// One serialized owner per sealed server configuration. No process-wide
// ticket key or session database. The config owns and frees the cache.
import "server-config.flex";
import "server-cache-offer.flex";
import "server-cache-keys.flex";
import "v13-auth.flex";

// Header: capacity, lifetime in seconds and next eviction index.
// Each slot contains a config (zero means vacant), creation time, identity,
// version, suite, ALPN, SNI length, opaque ID[32], secret[48], SNI[256].
fn ntsc_size(n) {
    if n<1 || n>1024 {return 0;}
    return 24+392*n;
}
fn ntsc_slot(c,i) {return c+24+392*i;}
fn ntsc_id(e) {return e+56;}
fn ntsc_secret(e) {return e+88;}
fn ntsc_name(e) {return e+136;}
fn ntsc_next(i,n) {
    if i+1==n {return 0;}
    return i+1;
}
fn ntsc_lifetime(t) {return t>=1 && t<=86400;}
fn nts_cache_new(capacity,lifetime) {
    let size=ntsc_size(capacity);
    if !size || !ntsc_lifetime(lifetime) {return 0;}
    let c=cr_alloc(size);
    if c {
        store64(c,capacity);
        store64(c+8,lifetime);
        store64(c+16,0);
    }
    return c;
}
fn nts_cache_free(c) {
    if c<=0 {return 0;}
    return cr_free(c,ntsc_size(load64(c)));
}

// Compare elapsed seconds, avoiding an addition that could wrap. An older
// in-flight handshake cannot use a session established in its future.
fn ntsc_fresh(issued,now,lifetime) {
    return issued>=0 && now>=issued && now-issued<lifetime;
}
// A fixed slot, including unused bytes of short secrets and DNS names.
fn ntsc_clear(e) {
    cr_clear32(e);cr_clear32(e+32);cr_clear32(e+64);cr_clear32(e+96);
    cr_clear32(e+128);cr_clear32(e+160);cr_clear32(e+192);cr_clear32(e+224);
    cr_clear32(e+256);cr_clear32(e+288);cr_clear32(e+320);cr_clear32(e+352);
    store64(e+384,0);
    return 1;
}
fn ntsc_prune(c,now) {
    let i=0;
    while i<load64(c) {
        let e=ntsc_slot(c,i);
        let issued=load64(e+8);
        if load64(e) && now>=issued && !ntsc_fresh(issued,now,load64(c+8)) {ntsc_clear(e);}
        i=i+1;
    }
    return 0;
}

// Only the approved suites have a cache format. The TLS 1.2 EMS master
// is 48 bytes even for suites using SHA-256.
fn ntsc_width(version,suite) {
    if version==0x0304 {return nt13_digest(suite);}
    if version==0x0303 && nt_suite_version(suite)==0x0303 {return 48;}
    return 0;
}
fn ntsc_policy(cache,trust,version,ems,group,share) {
    if !cache || trust {return 0;}
    if version==0x0303 {
        if !ems || ct13_u16(ems+2) {return 0;}
    }else if version!=0x0304 || !share || (group!=29 && group!=23) {return 0;}
    return cache;
}
fn ntsc_enabled(h,version) {
    if h<=0 || nts_config(h)<=0 || nts_identity(h)<=0 || nts_version(h)!=version ||
        !ntsc_width(version,nts_suite(h)) || nts_now(h)<0 ||
        nts_alpn(h)<0 || nts_alpn(h)>2 || nts_sni_size(h)>253 ||
        !cr_span(nts_sni(h),nts_sni_size(h)) {return 0;}
    let ems=0;
    if version==0x0303 {ems=nts_extension(h,23);}
    return ntsc_policy(nts_cache(h),nts_trust(h),version,ems,nts_group(h),nts_share(h));
}
fn ntsc_output(h,c,out,n) {
    return cr_span(out,n) && !cr_overlap(out,n,c,ntsc_size(load64(c))) &&
        !cr_overlap(out,n,h,128+nts_hello_size(h));
}
fn ntsc_metadata(e,h) {
    return load64(e)==nts_config(h) && load64(e+16)==nts_identity(h) &&
        load64(e+24)==nts_version(h) && load64(e+32)==nts_suite(h) &&
        load64(e+40)==nts_alpn(h) && load64(e+48)==nts_sni_size(h);
}
fn ntsc_lookup(c,h,id) {
    let i=0;
    while i<load64(c) {
        let e=ntsc_slot(c,i);
        if load64(e) && crypto_equal(ntsc_id(e),id,32) &&
            ntsc_fresh(load64(e+8),nts_now(h),load64(c+8)) && ntsc_metadata(e,h) &&
            nts_same_name(ntsc_name(e),load64(e+48),nts_sni(h),nts_sni_size(h)) {return e;}
        i=i+1;
    }
    return 0;
}

// Prefer an empty slot, otherwise evict in round-robin order. Reject ID
// collisions even across scopes. Finish the scan before replacing anything.
fn ntsc_victim(c,id) {
    let n=load64(c);
    let i=load64(c+16);
    let free=-1;
    let left=n;
    while left {
        let e=ntsc_slot(c,i);
        if load64(e) {
            if crypto_equal(ntsc_id(e),id,32) {return -1;}
        }else if free<0 {free=i;}
        i=ntsc_next(i,n);
        left=left-1;
    }
    if free>=0 {return free;}
    return load64(c+16);
}
fn ntsc_save(c,h,id,secret,d) {
    ntsc_prune(c,nts_now(h));
    let i=ntsc_victim(c,id);
    if i<0 {return 0;}
    let e=ntsc_slot(c,i);
    ntsc_clear(e);
    store64(e+8,nts_now(h));
    store64(e+16,nts_identity(h));
    store64(e+24,nts_version(h));
    store64(e+32,nts_suite(h));
    store64(e+40,nts_alpn(h));
    store64(e+48,nts_sni_size(h));
    cr_copy(ntsc_id(e),id,32);
    cr_copy(ntsc_secret(e),secret,d);
    cr_copy(ntsc_name(e),nts_sni(h),nts_sni_size(h));
    store64(e,nts_config(h));
    store64(c+16,ntsc_next(i,load64(c)));
    return 1;
}

// TLS 1.2 entries remain reusable until their original expiry. The version
// engine supplies a fresh ID and calls remember only after client Finished.
fn nts_remember12(h,sid,master) {
    let c=ntsc_enabled(h,0x0303);
    if !c || !cr_span(sid,32) || !cr_span(master,48) {return 0;}
    return ntsc_save(c,h,sid,master,48);
}
fn nts_resume12(h,master) {
    let c=ntsc_enabled(h,0x0303);
    if !c || nts_sid_size(h)!=32 || !ntsc_output(h,c,master,48) {return 0;}
    ntsc_prune(c,nts_now(h));
    let e=ntsc_lookup(c,h,nts_sid(h));
    if !e {return 0;}
    cr_copy(master,ntsc_secret(e),48);
    return 1;
}

// Make the only release of a TLS 1.3 PSK conditional on all bytes of the
// binder. The serialized owner erases the entire slot before returning it.
fn ntsc_accept(e,d,expected,b,out) {
    if load8(b)!=d || !nt13_finished_match(expected,b+1,d) {return 0;}
    cr_copy(out,ntsc_secret(e),d);
    ntsc_clear(e);
    return 1;
}
fn ntsc_consume(e,d,hello,prefix,b,out) {
    let w=cr_alloc(368);
    if !w {return 0;}
    let ok=ntsc_binder(w,d,ntsc_secret(e),hello,prefix,w+320) && ntsc_accept(e,d,w+320,b,out);
    cr_free(w,368);
    return ok;
}

// Both lists are already checked, nonempty and of equal cardinality.
// Select only one compatible identity. Its binder MUST verify, with no
// fallback to another offer or certificate authentication on failure.
fn nts_resume13(h,psk) {
    let mode=ntsc_offer(h);
    if mode<=0 {return mode;}
    let ext=nts_extension(h,41);
    if !ext {return 0;}
    let c=ntsc_enabled(h,0x0304);
    if !c {return 0;}
    let d=ntsc_width(nts_version(h),nts_suite(h));
    if !ntsc_output(h,c,psk,d) {return -1;}
    ntsc_prune(c,nts_now(h));
    let p=ext+6;
    let cut=p+ct13_u16(ext+4);
    let b=cut+2;
    let index=0;
    while p<cut {
        let n=ct13_u16(p);
        if n==32 {
            let e=ntsc_lookup(c,h,p+2);
            if e {
                let hello=nts_hello(h);
                if !ntsc_consume(e,d,hello,cut-hello,b,psk) {return -1;}
                return 1+index;
            }
        }
        p=p+6+n;
        b=b+1+load8(b);
        index=index+1;
    }
    return 0;
}

// No ticket if the client omitted modes or only offered non-DHE PSKs.
// Derive and store the PSK before publishing the ticket. All intermediate
// secrets and randomness are owned by this invocation and always wiped.
fn nts_ticket13(h,master,hash,out,capacity) {
    let c=ntsc_enabled(h,0x0304);
    if !c {return 0;}
    let mode=ntsc_offer(h);
    if mode<=0 {return mode;}
    let d=ntsc_width(nts_version(h),nts_suite(h));
    if capacity<ntsc_ticket_size() || !ntsc_output(h,c,out,ntsc_ticket_size()) ||
        !cr_span(master,d) || !cr_span(hash,d) || cr_overlap(master,d,out,ntsc_ticket_size()) ||
        cr_overlap(hash,d,out,ntsc_ticket_size()) {return -1;}
    let w=cr_alloc(228);
    if !w {return -1;}
    let psk=w+128;
    let random=w+176;
    let result=-1;
    if crypto_random(random,52) && ntsc_ticket_secret(w,d,master,hash,random+4,psk) &&
        ntsc_save(c,h,random+20,psk,d) {
        result=ntsc_ticket_wire(out,load64(c+8),random);
    }
    cr_free(w,228);
    return result;
}
