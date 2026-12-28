// RFC 8446 sections 4.4.1 and 7. A single schedule covers both transcript
// algorithms. The negotiated suite selects the transcript hash.
// Share the existing record arena, endian helpers and extension bitmap.
import "../crypto/tls13-hello.flex";

// Keep the record counters, AEAD keys and IVs in the ct13 direction slots.
// Store the longer traffic secrets separately, 256 bytes past each slot.
// The old profile's private key, hostname and signing buffers are unused.
//   448 master[48], 512 tx secret[48], 608 rx secret[48]
//   704 application pair[96], 800 nonce[12], 816 control[64], 880 ECDHE[32]
//   1024 transcript, 2048 second context, 3072 HkdfLabel, 3200 scratch
fn nt13_secret(d) {return d+256;}
fn nt13_app(s) {return s+704;}
fn nt13_control(s) {return s+816;}
fn nt13_shared(s) {return s+880;}
fn nt13_digest(suite) {
    if suite==0x1302 {return 48;}
    if suite==0x1301 || suite==0x1303 {return 32;}
    return 0;
}
fn nt13_width(s) {return nt13_digest(load64(s+16));}

// Before suite selection the second context holds SHA-384(ClientHello1).
// After selection it is scratch for a non-destructive transcript snapshot.
fn nt13_start(s,p,n) {
    return crypto_sha256_update(ct13_transcript(s),p,n) &&
        crypto_sha384_init(ct13_snapshot(s)) && crypto_sha384_update(ct13_snapshot(s),p,n);
}
fn nt13_select(s,suite) {
    let d=nt13_digest(suite);
    if !d {return 0;}
    if load64(s+16) {return load64(s+16)==suite;}
    if d==48 {cr_copy(ct13_transcript(s),ct13_snapshot(s),crypto_sha384_size());}
    crypto_wipe(ct13_snapshot(s),1024);
    store64(s+16,suite);
    return 1;
}
fn nt13_append(s,p,n) {return cr_kdf_update(nt13_width(s),ct13_transcript(s),p,n);}
fn nt13_hash(s,out) {
    let d=nt13_width(s);
    let c=ct13_snapshot(s);
    cr_copy(c,ct13_transcript(s),cr_kdf_ctx_size(d));
    let ok=cr_kdf_final(d,c,out);
    crypto_wipe(c,cr_kdf_ctx_size(d));
    return ok;
}

// Replace ClientHello1 by a synthetic Handshake(message_hash) before
// appending HelloRetryRequest. The second ClientHello will follow it.
fn nt13_rewrite(s) {
    let d=nt13_width(s);
    let p=nt13_control(s);
    ct13_header(p,254,4+d);
    let ok=cr_kdf_final(d,ct13_transcript(s),p+4) &&
        cr_kdf_init(d,ct13_transcript(s)) && nt13_append(s,p,4+d);
    crypto_wipe(p,64);
    return ok;
}

// Internal labels only. Context is empty or a full transcript digest.
fn nt13_label_size(d,len,n,size) {
    if (d!=32 && d!=48) || len<1 || len>32 || (n && n!=d) || size<1 || size>d {return 0;}
    return 10+len+n;
}
fn nt13_expand(s,secret,text,len,context,n,out,size) {
    let d=nt13_width(s);
    let total=nt13_label_size(d,len,n,size);
    if !total {return 0;}
    let p=ct13_label(s);
    ct13_put16(p,size);
    store8(p+2,6+len);
    cr_copy(p+3,"tls13 ",6);
    cr_copy(p+9,text,len);
    store8(p+9+len,n);
    if n {cr_copy(p+10+len,context,n);}
    let ok=cr_hkdf_expand(d,secret,d,p,total,out,size);
    crypto_wipe(p,128);
    return ok;
}
fn nt13_forget_direction(d) {
    // Use fixed stores for these two noncontiguous fields. The proof
    // checks every byte including the unused tail of a SHA-256 secret.
    cr_clear32(d);cr_clear32(d+32);cr_clear32(d+64);
    cr_clear32(nt13_secret(d));cr_clear16(nt13_secret(d)+32);
    return 0;
}
fn nt13_install(s,d,secret) {
    nt13_forget_direction(d);
    let p=cr_copy(nt13_secret(d),secret,nt13_width(s));
    return nt13_expand(s,p,"key",3,0,0,d+40,ct13_keysize(load64(s+16))) &&
        nt13_expand(s,p,"iv",2,0,0,d+72,12);
}
fn nt13_pair(s,p) {
    return nt13_install(s,ct13_tx(s),p) && nt13_install(s,ct13_rx(s),p+48);
}

// HKDF-Extract(salt, input) = HMAC(salt, input). With no PSK the input
// to the first and last extracts is Hash.length zero bytes. Both supported
// ECDHE groups contribute exactly 32 bytes, even with SHA-384.
fn nt13_handshake_keys(s) {
    let d=nt13_width(s);
    let z=ct13_work(s);
    let empty=z+48;
    let early=z+96;
    let derived=z+144;
    let hs=z+192;
    let hash=z+240;
    let pair=z+288;
    cr_fill(z,0,d);
    let ok=cr_kdf_init(d,ct13_snapshot(s)) && cr_kdf_final(d,ct13_snapshot(s),empty)
        && cr_hmac(d,z,d,z,d,early)
        && nt13_expand(s,early,"derived",7,empty,d,derived,d)
        && cr_hmac(d,derived,d,nt13_shared(s),32,hs)
        && nt13_hash(s,hash)
        && nt13_expand(s,hs,"c hs traffic",12,hash,d,pair,d)
        && nt13_expand(s,hs,"s hs traffic",12,hash,d,pair+48,d)
        && nt13_pair(s,pair)
        && nt13_expand(s,hs,"derived",7,empty,d,derived,d)
        && cr_hmac(d,derived,d,z,d,ct13_master(s));
    crypto_wipe(z,384);
    crypto_wipe(nt13_shared(s),32);
    return ok;
}
fn nt13_finished(s,direction,out) {
    let d=nt13_width(s);
    let hash=ct13_work(s);
    let key=hash+48;
    let ok=nt13_hash(s,hash) &&
        nt13_expand(s,nt13_secret(direction),"finished",8,0,0,key,d) &&
        cr_hmac(d,key,d,hash,d,out);
    crypto_wipe(hash,96);
    return ok;
}

// The application secrets include server Finished and exclude the entire
// client flight, even when the server requested a client certificate.
fn nt13_application_keys(s) {
    let d=nt13_width(s);
    let hash=ct13_work(s);
    let ok=nt13_hash(s,hash) &&
        nt13_expand(s,ct13_master(s),"c ap traffic",12,hash,d,nt13_app(s),d) &&
        nt13_expand(s,ct13_master(s),"s ap traffic",12,hash,d,nt13_app(s)+48,d);
    crypto_wipe(ct13_master(s),48);
    crypto_wipe(hash,48);
    return ok;
}
fn nt13_next_key(s,direction) {
    let next=ct13_work(s);
    let ok=nt13_expand(s,nt13_secret(direction),"traffic upd",11,0,0,next,nt13_width(s))
        && nt13_install(s,direction,next);
    crypto_wipe(next,48);
    return ok;
}
