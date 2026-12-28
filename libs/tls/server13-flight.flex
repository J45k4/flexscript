// RFC 8446 server flight. The dispatcher has negotiated a complete,
// immutable ClientHello. It owns h and the credentials referenced by h.
import "server-cache.flex";
import "v13.flex";

// Keep the shared record and traffic slots. The client-only hello word
// at +112 stays zero, including on errors in the shared send routines.
// +96 client authentication required, +104 PSK selected, +120 borrowed h,
// +128 SHA-256 client fingerprint, +160 PSK then optional ticket master,
// +208 ephemeral scalar. The first direction starts at +256.
fn nts13_hello(s) {return load64(s+120);}
fn nts13_leaf(s) {return s+128;}
fn nts13_saved(s) {return s+160;}
fn nts13_private(s) {return s+208;}
fn nts13_forget_saved(s) {
    cr_clear32(nts13_saved(s));
    return cr_clear16(nts13_saved(s)+32);
}

// A positive selection is one plus the wire index. A malformed offer or
// bad binder is fatal even if a full handshake would otherwise be possible.
fn nts13_initial(trust,cache,selected) {
    if selected<0 || selected>65536 || (selected && !cache) || (trust && cache) {return 0;}
    if trust {return 4;}
    return 6;
}
fn nts13_share_size(group) {
    if group==29 {return 32;}
    if group==23 {return 65;}
    return 0;
}
fn nts13_auth_ok(kind,scheme) {
    return (kind==1 || kind==2 || kind==4) && nt13_signature(kind,scheme,1);
}
// Even after negotiation, bound every borrowed view used by the engine
// to the actual handshake, including the SEC1 tag for a P-256 point.
fn nts13_hello_ok(m,n,group,share) {
    if n<47 || n>65536 || load8(m)!=1 || ct13_u24(m+1)!=n-4 ||
        ct13_u16(m+4)!=0x0303 || load8(m+38)>32 || n<47+load8(m+38) {return 0;}
    let size=nts13_share_size(group);
    return size && share>=m+47+load8(m+38) && share<=m+n-size;
}
fn nts13_parameters(h) {
    return h>0 && nts_config(h)>0 && nts_version(h)==0x0304 && nt13_digest(nts_suite(h)) &&
        nts_identity(h)>0 && nts_alpn(h)>=0 && nts_alpn(h)<=2 &&
        nts13_hello_ok(nts_hello(h),nts_hello_size(h),nts_group(h),nts_share(h));
}

// Generate a fresh ephemeral share even with a PSK. As for the native
// client, resample a P-256 secret if it lies outside the scalar range.
fn nts13_exchange(group,secret,peer,out,shared) {
    if group==29 {
        return crypto_random(secret,32) && crypto_x25519_public(secret,out) &&
            crypto_x25519(secret,peer,shared);
    }
    if group!=23 || load8(peer)!=4 {return 0;}
    store8(out,4);
    let remaining=4;
    while remaining {
        if !crypto_random(secret,32) {return 0;}
        if crypto_p256_public(secret,out+1) {
            return crypto_p256(secret,peer+1,shared) && c25519_nonzero(shared);
        }
        remaining=remaining-1;
    }
    return 0;
}

// Server ordering of traffic secrets: TX is "s", RX is "c". HKDF's
// first IKM is the validated PSK or Hash.length zero bytes. In both
// modes and for both hashes the ECDHE result is exactly 32 bytes.
fn nts13_handshake_keys(s,selected) {
    let d=nt13_width(s);
    let z=ct13_work(s);
    let empty=z+48;
    let early=z+96;
    let derived=z+144;
    let hs=z+192;
    let hash=z+240;
    let pair=z+288;
    cr_fill(z,0,d);
    let ikm=z;
    if selected {ikm=nts13_saved(s);}
    let ok=cr_kdf_init(d,ct13_snapshot(s)) && cr_kdf_final(d,ct13_snapshot(s),empty)
        && cr_hmac(d,z,d,ikm,d,early)
        && nt13_expand(s,early,"derived",7,empty,d,derived,d)
        && cr_hmac(d,derived,d,nt13_shared(s),32,hs)
        && nt13_hash(s,hash)
        && nt13_expand(s,hs,"s hs traffic",12,hash,d,pair,d)
        && nt13_expand(s,hs,"c hs traffic",12,hash,d,pair+48,d)
        && nt13_pair(s,pair)
        && nt13_expand(s,hs,"derived",7,empty,d,derived,d)
        && cr_hmac(d,derived,d,z,d,ct13_master(s));
    crypto_wipe(z,384);
    crypto_wipe(nt13_shared(s),32);
    nts13_forget_saved(s);
    return ok;
}
fn nts13_select_psk(p,selected) {
    if !selected {return p;}
    return ct13_put16(ct13_ext(p,41,2),selected-1);
}
fn nts13_key_fields(p,group) {
    let size=nts13_share_size(group);
    p=ct13_put16(ct13_ext(p,43,2),0x0304);
    p=ct13_put16(ct13_ext(p,51,size+4),group);
    return ct13_put16(p,size);
}
fn nts13_server_hello(s,h,selected) {
    let m=ct13_msg(s);
    ct13_put16(m+4,0x0303);
    if !crypto_random(m+6,32) || nt13_retry_random(m+6) {return 0;}
    let sid=nts_sid_size(h);
    store8(m+38,sid);
    cr_copy(m+39,nts_sid(h),sid);
    let p=ct13_put16(m+39+sid,nts_suite(h));
    store8(p,0);
    let ext=p+1;
    let group=nts_group(h);
    p=nts13_key_fields(ext+2,group);
    let ok=nts13_exchange(group,nts13_private(s),nts_share(h),p,nt13_shared(s));
    crypto_wipe(nts13_private(s),32);
    if !ok {return 0;}
    p=nts13_select_psk(p+nts13_share_size(group),selected);
    ct13_put16(ext,p-ext-2);
    ct13_header(m,2,p-m);
    if !nt13_append(s,m,p-m) || !ct13_send_record(s,22,m,p-m,0) ||
        !nts13_handshake_keys(s,selected) {return 0;}
    // Appendix D.4 compatibility mode. CCS has no transcript entry and
    // consumes no sequence number in either protected epoch.
    if sid {
        store8(m,1);
        return ct13_send_record(s,20,m,1,0);
    }
    return 1;
}

// A flight can contain several protected records. The shared nt13_seal
// handles a single empty queue, so use its header and AEAD to append here.
fn nts13_wire_room(offset,count,n) {
    let total=ct13_record_size(n,1);
    if offset || count<0 || n<1 || total<0 || count>270336-total {return 0;}
    return total;
}
fn nts13_fragment(s,p,n) {
    let count=load64(s+32);
    let total=nts13_wire_room(load64(s+24),count,n);
    if !total {return 0;}
    let hdr=ct13_wire(s)+count;
    let text=nt13_wire_header(hdr,total);
    cr_copy(text,p,n);
    store8(text+n,22);
    if !nt13_aead(s,ct13_tx(s),hdr,total-5,0) {return 0;}
    store64(s+32,count+total);
    return 1;
}
fn nts13_send(s,m,n) {
    if n<4 || n>262144 || !nt13_append(s,m,n) {return 0;}
    let at=0;
    while at<n {
        let k=nt13_take(at,n,16384);
        if !nts13_fragment(s,m+at,k) {return 0;}
        at=at+k;
    }
    crypto_wipe(m,n);
    return 1;
}
fn nts13_extensions(m,sni,alpn) {
    let p=m+6;
    if sni {p=ct13_ext(p,0,0);}
    p=nt_write_alpn(alpn,p);
    ct13_put16(m+4,p-m-6);
    ct13_header(m,8,p-m);
    return p-m;
}

fn nts13_entry_end(at,n) {
    // At least the 8-byte list prefix and 5-byte entry framing must
    // fit, with one or more bytes of DER. Bound both inputs before adding.
    if at<8 || at>262138 || n<1 || n>262131 {return 0;}
    let end=at+5+n;
    if end>262144 {return 0;}
    return end;
}
fn nts13_list_header(m,n) {
    ct13_header(m,11,n);
    store8(m+4,0);
    ct13_put24(m+5,n-8);
    return n;
}
fn nts13_certificate(m,chain,count) {
    if count<1 || count>16 || !cr_span(chain,count*16) {return 0;}
    let i=0;
    let at=8;
    while i<count {
        let der=load64(chain+16*i);
        let n=load64(chain+16*i+8);
        let end=nts13_entry_end(at,n);
        if !end || !cr_span(der,n) {return 0;}
        ct13_put24(m+at,n);
        cr_copy(m+at+3,der,n);
        ct13_put16(m+end-2,0);
        at=end;
        i=i+1;
    }
    return nts13_list_header(m,at);
}
fn nts13_authenticate(s,h,m) {
    let id=nts_identity(h);
    let scheme=nts_scheme(h);
    if !nts13_auth_ok(tls_identity_kind(id),scheme) {return 0;}
    if nts_trust(h) {
        let request=nts_mtls_request(0x0304,m,4096);
        if request<15 || request>4096 || !nts13_send(s,m,request) {return 0;}
    }
    let size=nts13_certificate(m,tls_identity_chain(id),tls_identity_count(id));
    if !size || !nts13_send(s,m,size) {return 0;}
    // The server signature covers the transcript through Certificate.
    let p=ct13_work(s);
    if !nt13_verify_input(s,p) {return 0;}
    let n=tls_identity_sign(id,scheme,p,98+nt13_width(s),m+8,1024);
    crypto_wipe(p,146);
    if n<1 || n>1024 {return 0;}
    ct13_header(m,15,n+8);
    ct13_put16(m+4,scheme);
    ct13_put16(m+6,n);
    return nts13_send(s,m,n+8);
}
fn nts13_server_finished(s,h,m) {
    let n=4+nt13_width(s);
    ct13_header(m,20,n);
    if !nt13_finished(s,ct13_tx(s),m+4) || !nts13_send(s,m,n) {return 0;}
    // Both application secrets bind server Finished. Keep only the client
    // handshake read keys until the verified client Finished, and only a
    // cache-enabled handshake needs the master past this point.
    if nts_cache(h) {cr_copy(nts13_saved(s),ct13_master(s),nt13_width(s));}
    let ok=nt13_application_keys(s) && nt13_install(s,ct13_tx(s),nt13_app(s)+48);
    crypto_wipe(nt13_app(s)+48,48);
    return ok;
}
fn nts13_flight(s,h) {
    let selected=nts_resume13(h,nts13_saved(s));
    let phase=nts13_initial(nts_trust(h),nts_cache(h),selected);
    if !phase {return 0;}
    store64(s+16,nts_suite(h));
    store64(s+96,phase==4);
    store64(s+104,selected!=0);
    store64(s+120,h);
    let m=ct13_msg(s);
    if !cr_kdf_init(nt13_width(s),ct13_transcript(s)) ||
        !nt13_append(s,nts_hello(h),nts_hello_size(h)) || !nts13_server_hello(s,h,selected) ||
        !nts13_send(s,m,nts13_extensions(m,nts_sni(h),nts_alpn(h))) ||
        (!selected && !nts13_authenticate(s,h,m)) || !nts13_server_finished(s,h,m) {return 0;}
    store64(s,phase);
    return 1;
}
