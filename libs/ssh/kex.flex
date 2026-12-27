// SSH-2 transport negotiation, RFC 4253 and RFC 8731. This profile
// intentionally offers one choice per negotiated algorithm. AES-GCM
// authenticates packets itself, so no standalone MAC is ever installed.
import "stream.flex";
import "../crypto/curve25519.flex";

fn kx_names(server,initial) {
    if !initial {return "curve25519-sha256";}
    if server {return "curve25519-sha256,kex-strict-s-v00@openssh.com";}
    return "curve25519-sha256,kex-strict-c-v00@openssh.com";
}
fn kx_propose(c,p,server,initial) {
    sw_begin(c,p,1024);sw_byte(c,20);
    let cookie=sw_take(c,16);
    if !cookie || !crypto_random(cookie,16) {return 0;}
    sw_text(c,kx_names(server,initial));sw_text(c,"ssh-ed25519");
    sw_text(c,"aes128-gcm@openssh.com");sw_text(c,"aes128-gcm@openssh.com");
    sw_text(c,"hmac-sha2-256");sw_text(c,"hmac-sha2-256");
    sw_text(c,"none");sw_text(c,"none");sw_text(c,"");sw_text(c,"");
    sw_byte(c,0);sw_word(c,0);
    return sw_size(c);
}
// A valid nonempty RFC 4251 name-list. Return 2 for a first-choice
// match, 1 for a later match, 0 for no match, -1 for malformed input.
fn kx_find(p,n,name) {
    if !p || n<1 {return -1;}
    let i=0;let start=0;let found=0;
    while i<=n {
        if i==n || load8(p+i)==44 {
            let size=i-start;
            if !size || size>64 {return -1;}
            if !found && sw_eq(p+start,size,name) {found=1+(start==0);}
            start=i+1;
        }else if load8(p+i)<33 || load8(p+i)>126 {return -1;}
        i=i+1;
    }
    return found;
}
fn kx_choice(c,name) {
    let list=sw_field(c);
    return kx_find(list,sw_length(c),name);
}
fn kx_first_ok(strict,sequence) {return !strict || sequence==1;}
fn kx_discard(guess,kex,host) {return guess && (kex!=2 || host!=2);}
// Return 2 to discard a wrong optimistic guess, 1 for normal operation.
fn kx_negotiate(s,c,p,n) {
    sw_begin(c,p,n);
    if sw_get8(c)!=20 || !sw_take(c,16) {return 0;}
    let alg=sw_field(c);let size=sw_length(c);
    let kex=kx_find(alg,size,"curve25519-sha256");
    let host=kx_choice(c,"ssh-ed25519");
    if kex<=0 || host<=0 || kx_choice(c,"aes128-gcm@openssh.com")<=0
        || kx_choice(c,"aes128-gcm@openssh.com")<=0 {return 0;}
    // RFC 5647 AEAD ignores the peer's MAC preference. Both MAC fields
    // must still parse as name-lists.
    let i=0;
    while i<2 {
        let mac=sw_field(c);
        if !mac || (sw_length(c) && kx_find(mac,sw_length(c),"")<0) {return 0;}
        i=i+1;
    }
    if kx_choice(c,"none")<=0 || kx_choice(c,"none")<=0 {return 0;}
    sw_field(c);sw_field(c);
    let guess=sw_get8(c);
    if sw_get32(c) || sw_left(c)!=0 {return 0;}
    if !ssh_epoch(s) {
        let marker="kex-strict-s-v00@openssh.com";
        if st_server(s) {marker="kex-strict-c-v00@openssh.com";}
        let strict=kx_find(alg,size,marker)>0;
        if !kx_first_ok(strict,load64(st_rx(s)+48)) {return 0;}
        store64(s+48,strict);
    }
    if kx_discard(guess,kex,host) {return 2;}
    return 1;
}

// RFC 8731 treats the X25519 result, in its original byte order, as
// an unsigned big-endian integer. Encode the minimal positive mpint.
fn kx_positive(p,k,size) {
    let lead=load8(k)>>7;
    cr_store32be(p,size+lead);store8(p+4,0);
    cr_copy(p+4+lead,k,size);
    return size+lead+4;
}
// Count zero bytes from the low end of an eight-byte little-endian word.
// Inspect the low bytes after shifting, so sign extension is immaterial.
fn kx_zero_bytes(word) {
    if !word {return 8;}
    let n=0;
    if !(word&0xffffffff) {word=word>>32;n=4;}
    if !(word&65535) {word=word>>16;n=n+2;}
    return n+((word&255)==0);
}
requires readable_bytes(k,32);
reads bytes(k,32);
modifies nothing;
ensures result>=0 && result<=32;
ensures forall j in 0..32: j>=result || load8(k+j)==0;
ensures forall j in 0..32: j!=result || load8(k+j)!=0;
fn kx_leading(k) {
    let a=load64(k);let b=load64(k+8);
    let c=load64(k+16);let d=load64(k+24);
    if a {return kx_zero_bytes(a);}
    if b {return 8+kx_zero_bytes(b);}
    if c {return 16+kx_zero_bytes(c);}
    return 24+kx_zero_bytes(d);
}
fn kx_mpint(p,k) {
    let i=kx_leading(k);
    if i==32 {return 0;}
    return kx_positive(p,k+i,32-i);
}
fn kx_hash_field(ctx,p,n,tmp) {
    cr_store32be(tmp,n);
    return crypto_sha256_update(ctx,tmp,4) && crypto_sha256_update(ctx,p,n);
}
// Workspace layout: cursor, ephemeral scalar, Q_C, Q_S, shared secret,
// mpint, exchange hash, lengths, signature, encoded K_S, A/B/C/D,
// streaming SHA-256, KDF scratch, reply, local and remote KEXINIT.
fn kx_hash(s,w) {
    let c=w;let hash=w+512;let tmp=w+1536;
    let vc=st_version();let nc=sw_len(vc);let vs=s+384;let ns=load64(s+104);
    let ic=w+2048;let icn=load64(w+240);let is=w+3072;let isn=load64(w+248);
    if st_server(s) {
        vs=vc;ns=nc;vc=s+384;nc=load64(s+104);
        is=ic;isn=icn;ic=w+3072;icn=load64(w+248);
    }
    let kn=kx_mpint(w+160,w+128);
    if !kn {return 0;}
    store64(w+232,kn);
    sw_begin(c,w+320,64);
    if !sw_ed_put(c,st_pub(s),32) {return 0;}
    return crypto_sha256_init(hash)
        && kx_hash_field(hash,vc,nc,tmp) && kx_hash_field(hash,vs,ns,tmp)
        && kx_hash_field(hash,ic,icn,tmp) && kx_hash_field(hash,is,isn,tmp)
        && crypto_sha256_update(hash,w+320,sw_size(c))
        && kx_hash_field(hash,w+64,32,tmp) && kx_hash_field(hash,w+96,32,tmp)
        && crypto_sha256_update(hash,w+160,kn) && crypto_sha256_final(hash,w+200);
}
// The first host key and the initial exchange hash remain bound to the
// connection across every rekey. A failed exchange terminates the stream.
fn kx_accept_host(s,host) {
    if load64(s+40) {return crypto_equal(host,st_pub(s),32);}
    cr_copy(st_pub(s),host,32);
    return 1;
}
fn kx_session_id(s,hash) {
    if !load64(s+40) {cr_copy(st_sid(s),hash,32);}
    return st_sid(s);
}
// RFC 4253 section 7.2. Each requested value fits a single digest.
fn kx_derive(s,w) {
    let sid=kx_session_id(s,w+200);
    let p=w+1536;let n=load64(w+232);
    cr_copy(p,w+160,n);cr_copy(p+n,w+200,32);cr_copy(p+n+33,sid,32);
    let i=0;
    while i<4 {
        store8(p+n+32,65+i);
        if !crypto_sha256(p,n+65,w+384+i*32) {return 0;}
        i=i+1;
    }
    return 1;
}
fn kx_skip(type) {return type==2 || type==3 || type==4;}
fn kx_allow_extra(epoch,strict,type,count) {
    if !epoch && strict {return 0;}
    return kx_skip(type) && count<64;
}
fn kx_expect(s,type) {
    let n=st_read(s);let count=0;
    while n && load8(st_in(s))!=type {
        if !kx_allow_extra(ssh_epoch(s),load64(s+48),load8(st_in(s)),count) {return 0;}
        count=count+1;n=st_read(s);
    }
    return n;
}
fn kx_client(s,w) {
    let c=sw_begin(w,w+1664,384);
    if !crypto_x25519_public(w+32,w+64) || !sw_byte(c,30) || !sw_string(c,w+64,32)
        || !st_send(s,w+1664,sw_size(c)) {return 0;}
    let n=kx_expect(s,31);if !n {return 0;}
    sw_begin(c,st_in(s)+1,n-1);
    let host=sw_ed_get(c,32);
    let qs=sw_field(c);
    if !host || !qs || sw_length(c)!=32 {return 0;}
    let sig=sw_ed_get(c,64);
    if !sig || sw_left(c)!=0 {return 0;}
    if !kx_accept_host(s,host) {return 0;}
    cr_copy(w+96,qs,32);cr_copy(w+256,sig,64);
    return crypto_x25519(w+32,w+96,w+128) && kx_hash(s,w)
        && crypto_ed25519_verify(st_pub(s),w+200,32,w+256);
}
fn kx_server(s,w) {
    let n=kx_expect(s,30);if !n {return 0;}
    let c=sw_begin(w,st_in(s)+1,n-1);
    let qc=sw_field(c);
    if !qc || sw_length(c)!=32 || sw_left(c)!=0 {return 0;}
    cr_copy(w+64,qc,32);
    if !crypto_x25519_public(w+32,w+96) || !crypto_x25519(w+32,w+64,w+128)
        || !kx_hash(s,w) || !crypto_ed25519_sign(st_seed(s),w+200,32,w+256) {return 0;}
    sw_begin(c,w+1664,384);
    return sw_byte(c,31) && sw_ed_put(c,st_pub(s),32) && sw_string(c,w+96,32)
        && sw_ed_put(c,w+256,64) && st_send(s,w+1664,sw_size(c));
}
fn kx_peer_init(s) {
    let count=0;
    while count<65536 {
        let n=st_read(s);if !n {return 0;}
        let type=load8(st_in(s));
        if type==20 {return n;}
        if !kx_skip(type) {
            if !ssh_epoch(s) || type<50 || !st_defer(s,n) {return 0;}
        }
        count=count+1;
    }
    return 0;
}
fn kx_exchange(s,w,peer_n) {
    let server=st_server(s);
    let local_n=kx_propose(w,w+2048,server,!ssh_epoch(s));
    if local_n<=0 || !st_send(s,w+2048,local_n) {return 0;}
    if !peer_n {peer_n=kx_peer_init(s);}
    if peer_n<1 || peer_n>262144 {return 0;}
    cr_copy(w+3072,st_in(s),peer_n);
    store64(w+240,local_n);store64(w+248,peer_n);
    let negotiated=kx_negotiate(s,w,w+3072,peer_n);
    if !negotiated {return 0;}
    if negotiated==2 {
        if !st_read(s) || load8(st_in(s))<30 || load8(st_in(s))>49 {return 0;}
    }
    if !crypto_random(w+32,32) {return 0;}
    if server {if !kx_server(s,w) {return 0;}}
    else if !kx_client(s,w) {return 0;}
    if !kx_derive(s,w) {return 0;}
    store8(w+1664,21);
    if !st_send(s,w+1664,1) {return 0;}
    let tx=server*32;let rx=32-tx;
    sp_install(st_tx(s),w+448+tx,w+384+tx,load64(s+48));
    if kx_expect(s,21)!=1 {return 0;}
    sp_install(st_rx(s),w+448+rx,w+384+rx,load64(s+48));
    store64(s+40,ssh_epoch(s)+1);store64(s+72,sn_now());
    return load64(s+72)>=0;
}
fn kx_run(s,peer_n) {
    if !st_live(s) {return 0;}
    let deadline=load64(s+56);
    store64(s+56,st_deadline(s));
    let w=cr_alloc(265216);
    let ok=w && crypto_sha256_size()<=1024 && kx_exchange(s,w,peer_n);
    cr_free(w,265216);store64(s+56,deadline);
    if !ok {return st_fail(s,"SSH key exchange failed");}
    return 1;
}
