// TLS 1.2 with ECDHE, AEAD and extended master secret. All protocol
// integers use network byte order. The three RSA suites use signatures
// exclusively. There is no RSA key transport or static ECDH.
import "../crypto/kdf.flex";

fn nt12_u16(p) {return (load8(p)<<8)|load8(p+1);}
fn nt12_u24(p) {return (load8(p)<<16)|nt12_u16(p+1);}
fn nt12_put16(p,v) {store8(p,v>>8);store8(p+1,v);return p+2;}
fn nt12_handshake_header(p,type,n) {
    store8(p,type);
    store8(p+1,(n-4)>>16);
    return nt12_put16(p+2,n-4);
}
fn nt12_rsa(suite) {return suite==0xc02f || suite==0xc030 || suite==0xcca8;}
fn nt12_ecdsa(suite) {return suite==0xc02b || suite==0xc02c || suite==0xcca9;}
fn nt12_suite_ok(suite) {return nt12_rsa(suite) || nt12_ecdsa(suite);}
fn nt12_chacha(suite) {return suite==0xcca8 || suite==0xcca9;}
fn nt12_keylen(suite) {
    if suite==0xc02b || suite==0xc02f {return 16;}
    return 32;
}
fn nt12_ivlen(suite) {
    if nt12_chacha(suite) {return 12;}
    return 4;
}
fn nt12_digest(suite) {
    if suite==0xc02c || suite==0xc030 {return 48;}
    return 32;
}
fn nt12_blocklen(suite) {return 2*(nt12_keylen(suite)+nt12_ivlen(suite));}

// Session offsets 0..127 contain the protocol state (see v12-record).
// Each traffic direction occupies 64 bytes: sequence, key, fixed IV.
fn nt12_tx(s) {return s+128;}
fn nt12_rx(s) {return s+192;}
fn nt12_random(s) {return s+256;}
fn nt12_peer(s) {return s+288;}
fn nt12_expected(s) {return s+360;}
fn nt12_aead_work(s) {return s+384;}
fn nt12_authkey(s) {return s+448;}
fn nt12_work(s) {return s+1536;}
fn nt12_schedule(s) {return s+1792;}
fn nt12_transcript(s) {return s+2048;}
fn nt12_snapshot(s) {return s+3072;}

fn nt12_append(s,p,n) {
    return cr_kdf_update(nt12_digest(load64(s+16)),nt12_transcript(s),p,n);
}
fn nt12_hash(s,out) {
    let d=nt12_digest(load64(s+16));
    let ctx=nt12_snapshot(s);
    cr_copy(ctx,nt12_transcript(s),cr_kdf_ctx_size(d));
    return cr_kdf_final(d,ctx,out);
}

// RFC 5246 section 5. A(0) = label || seed, A(i+1) = HMAC(K,A(i)).
// HMAC reads every input before writing its result, so the recurrence
// can update A in place. All callers use disjoint output and fixed labels.
fn nt12_prf(d,key,kn,label,ln,seed,sn,out,n) {
    if (d!=32 && d!=48) || n<1 || n>88 {return 0;}
    let size=cr_kdf_size(d)+2*d;
    let w=cr_alloc(size);
    if !w {return 0;}
    let a=w+cr_kdf_size(d);
    let block=a+d;
    let ok=cr_hmac_seed(w,d,key,kn) && cr_hmac_run(w,d,label,ln,seed,sn,0,0,a);
    let at=0;
    while ok && at<n {
        if at {ok=cr_hmac_run(w,d,a,d,0,0,0,0,a);}
        ok=ok && cr_hmac_run(w,d,a,d,label,ln,seed,sn,block);
        if ok {
            let take=cr_kdf_take(d,n-at);
            cr_copy(out+at,block,take);
            at=at+take;
        }
    }
    cr_free(w,size);
    if !ok {crypto_wipe(out,at);}
    return ok;
}

// The only key lengths are 16 and 32, the only fixed IV lengths 4 and
// 12. Copy exactly those bytes into a fresh, zero-sequence traffic state.
fn nt12_traffic(d,key,k,iv,v) {
    cr_clear32(d);
    cr_clear32(d+32);
    cr_copy16(d+8,key);
    if k==32 {cr_copy16(d+24,key+16);}
    cr_store32le(d+40,cr_load32le(iv));
    if v==12 {store64(d+44,load64(iv+4));}
    return 1;
}

// No MAC keys for AEAD. Partition the key block in RFC 5246 section 6.3
// order, starting both directions with sequence number zero.
fn nt12_install(s,block) {
    let suite=load64(s+16);
    let k=nt12_keylen(suite);
    let v=nt12_ivlen(suite);
    nt12_traffic(nt12_tx(s),block,k,block+2*k,v);
    nt12_traffic(nt12_rx(s),block+k,k,block+2*k+v,v);
    return 1;
}

// RFC 7627. The session hash includes ClientKeyExchange (and the empty
// client Certificate if requested). The key block seed reverses the order
// of the two randoms used in the ServerKeyExchange signature.
fn nt12_derive(s,client_random,shared,master) {
    let suite=load64(s+16);
    let d=nt12_digest(suite);
    let hash=nt12_schedule(s);
    let seed=hash+48;
    let block=seed+64;
    cr_copy(seed,nt12_random(s),32);
    cr_copy(seed+32,client_random,32);
    let ok=nt12_hash(s,hash)
        && nt12_prf(d,shared,32,"extended master secret",22,hash,d,master,48)
        && nt12_prf(d,master,48,"key expansion",13,seed,64,block,nt12_blocklen(suite))
        && nt12_install(s,block);
    crypto_wipe(shared,32);
    crypto_wipe(hash,256);
    return ok;
}

// Each verify_data is the first 12 bytes of its own PRF invocation.
fn nt12_finished(s,master,server,out) {
    let d=nt12_digest(load64(s+16));
    let hash=nt12_schedule(s);
    let label="client finished";
    if server {label="server finished";}
    let ok=nt12_hash(s,hash) && nt12_prf(d,master,48,label,15,hash,d,out,12);
    crypto_wipe(hash,48);
    return ok;
}
