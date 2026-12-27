// RFC 8446 sections 7.1, 7.2 and 7.3. Certificate-based handshake, no PSK.
// Both supported suites use SHA-256. All integers on the wire are big endian.
import "kdf.flex";

fn ct13_u16(p) {return (load8(p)<<8)|load8(p+1);}
fn ct13_u24(p) {return (load8(p)<<16)|ct13_u16(p+1);}
fn ct13_put16(p,v) {store8(p,v>>8);store8(p+1,v);return p+2;}
fn ct13_put24(p,v) {store8(p,v>>16);return ct13_put16(p+1,v);}

// Opaque session layout. Offsets 0..255 are bookkeeping. Each direction
// has one 96-byte traffic state (sequence, secret, key and IV). A peer never
// influences allocation sizes. The constructor checks the SHA context size.
fn ct13_tx(s) {return s+256;}
fn ct13_rx(s) {return s+352;}
fn ct13_master(s) {return s+448;}
fn ct13_private(s) {return s+480;}
fn ct13_sid(s) {return s+512;}
fn ct13_authkey(s) {return s+544;}
fn ct13_host(s) {return s+616;}
fn ct13_signkey(s) {return s+880;}
fn ct13_client_app(s) {return s+920;}
fn ct13_server_app(s) {return s+952;}
fn ct13_transcript(s) {return s+1024;}
fn ct13_snapshot(s) {return s+2048;}
fn ct13_label(s) {return s+3072;}
fn ct13_work(s) {return s+3200;}
// First message of each direction uses sequence zero.
fn ct13_keysize(suite) {if suite==0x1301 {return 16;}return 32;}
fn ct13_suite_ok(suite) {return suite==0x1301 || suite==0x1303;}

fn ct13_hash(s,out) {
    let c=ct13_snapshot(s);
    cr_copy(c,ct13_transcript(s),crypto_sha256_size());
    return crypto_sha256_final(c,out);
}
fn ct13_append(s,p,n) {return crypto_sha256_update(ct13_transcript(s),p,n);}

// Only internal protocol labels are accepted. The longest context used is
// the transcript hash. Output is always disjoint from the inputs.
fn ct13_expand(s,secret,text,len,context,n,out,size) {
    if len<1 || len>32 || (n!=0 && n!=32) || size<1 || size>32 {return 0;}
    let p=ct13_label(s);
    ct13_put16(p,size);
    store8(p+2,len+6);
    cr_copy(p+3,"tls13 ",6);
    cr_copy(p+9,text,len);
    store8(p+9+len,n);
    if n {cr_copy(p+10+len,context,n);}
    let ok=crypto_hkdf_expand_sha256(secret,32,p,10+len+n,out,size);
    crypto_wipe(p,128);
    return ok;
}
fn ct13_install(s,d,secret) {
    let size=ct13_keysize(load64(s+16));
    crypto_wipe(d,96);
    cr_copy(d+8,secret,32);
    return ct13_expand(s,d+8,"key",3,0,0,d+40,size) && ct13_expand(s,d+8,"iv",2,0,0,d+72,12);
}
fn ct13_pair(s,client,server) {
    if load64(s+8) {return ct13_install(s,ct13_tx(s),server) && ct13_install(s,ct13_rx(s),client);}
    return ct13_install(s,ct13_tx(s),client) && ct13_install(s,ct13_rx(s),server);
}

// Work area for the extract/derive ladder is disjoint from the ECDHE
// result. Never retain the shared secret or intermediate PRKs after use.
fn ct13_handshake_keys(s,shared) {
    let z=ct13_work(s);
    let empty=z+32;
    let early=z+64;
    let derived=z+96;
    let hs=z+128;
    let hash=z+160;
    let client=z+192;
    let server=z+224;
    cr_fill(z,0,32);
    let ok=crypto_sha256(0,0,empty)
        && crypto_hkdf_extract_sha256(z,32,z,32,early)
        && ct13_expand(s,early,"derived",7,empty,32,derived,32)
        && crypto_hkdf_extract_sha256(derived,32,shared,32,hs)
        && ct13_hash(s,hash)
        && ct13_expand(s,hs,"c hs traffic",12,hash,32,client,32)
        && ct13_expand(s,hs,"s hs traffic",12,hash,32,server,32)
        && ct13_pair(s,client,server)
        && ct13_expand(s,hs,"derived",7,empty,32,derived,32)
        && crypto_hkdf_extract_sha256(derived,32,z,32,ct13_master(s));
    crypto_wipe(z,256);
    crypto_wipe(shared,32);
    crypto_wipe(ct13_private(s),32);
    return ok;
}
fn ct13_finished(s,d,out) {
    let hash=ct13_work(s);
    let key=hash+32;
    let ok=ct13_hash(s,hash) && ct13_expand(s,d+8,"finished",8,0,0,key,32)
        && crypto_hmac_sha256(key,32,hash,32,out);
    crypto_wipe(hash,64);
    return ok;
}
// The server Finished is in this transcript. The client Finished is not.
fn ct13_derive_app(s) {
    let hash=ct13_work(s);
    let ok=ct13_hash(s,hash)
        && ct13_expand(s,ct13_master(s),"c ap traffic",12,hash,32,ct13_client_app(s),32)
        && ct13_expand(s,ct13_master(s),"s ap traffic",12,hash,32,ct13_server_app(s),32);
    crypto_wipe(ct13_master(s),32);
    crypto_wipe(hash,32);
    return ok;
}
fn ct13_use_app(s) {
    let ok=ct13_pair(s,ct13_client_app(s),ct13_server_app(s));
    crypto_wipe(ct13_client_app(s),64);
    crypto_wipe(ct13_transcript(s),crypto_sha256_size());
    crypto_wipe(ct13_signkey(s),32);
    return ok;
}
fn ct13_next_key(s,d) {
    let next=ct13_work(s);
    let ok=ct13_expand(s,d+8,"traffic upd",11,0,0,next,32) && ct13_install(s,d,next);
    crypto_wipe(next,32);
    return ok;
}
