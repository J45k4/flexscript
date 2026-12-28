// SSH-2 transport negotiation, RFC 4253 and RFC 8731. Each direction
// selects its own AEAD according to the client's preference order.
import "hybrid.flex";
import "algorithms.flex";

fn kx_put_names(c,list,server,initial) {
    if !initial {return sw_text(c,list);}
    let suffix=",kex-strict-c-v00@openssh.com";
    if server {suffix=",kex-strict-s-v00@openssh.com";}
    let n=sw_len(list);let m=sw_len(suffix);
    return sw_word(c,n+m) && sw_bytes(c,list,n) && sw_bytes(c,suffix,m);
}
fn kx_compressions(s) {
    if load64(s+304) {return "zlib@openssh.com,none";}
    if st_server(s) {return "none,zlib@openssh.com";}
    return "none";
}
fn kx_ciphers() {return "chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com";}
fn kx_propose(s,c,p,server,initial) {
    sw_begin(c,p,1024);sw_byte(c,20);
    let cookie=sw_take(c,16);
    if !cookie || !crypto_random(cookie,16) {return 0;}
    kx_put_names(c,kx_local_kex(s),server,initial);
    if server {sw_text(c,"ssh-ed25519");}else {sw_text(c,kx_local_host(s));}
    sw_text(c,kx_ciphers());sw_text(c,kx_ciphers());
    sw_text(c,"hmac-sha2-256");sw_text(c,"hmac-sha2-256");
    sw_text(c,kx_compressions(s));sw_text(c,kx_compressions(s));sw_text(c,"");sw_text(c,"");
    sw_byte(c,0);sw_word(c,0);
    return sw_size(c);
}
// A server keeps the first common cipher in the client's list. As a
// client, larger IDs rank earlier in kx_ciphers(). Unknown names have ID 0.
fn kx_prefer(server,selected,next) {
    if !selected || (!server && next>selected) {return next;}
    return selected;
}
fn kx_cipher_id(p,n) {
    if n==29 && crypto_equal(p,sp_cipher_name(3),29) {return 3;}
    if n==22 && crypto_equal(p,sp_cipher_name(2),22) {return 2;}
    if n==22 && crypto_equal(p,sp_cipher_name(1),22) {return 1;}
    return 0;
}
fn kx_find(p,n,name) {
    let pos=kx_remote(p,n,name);
    if pos<=0 {return pos;}
    return 1+(pos==1);
}
fn kx_cipher(c,server) {
    let p=sw_field(c);let n=sw_length(c);
    if !p || n<1 || n>262144 {return -1;}
    let at=0;let found=0;
    while at<n {
        let size=kx_name_size(p+at,n-at);
        if size<1 {return -1;}
        found=kx_prefer(server,found,kx_cipher_id(p+at,size));
        at=at+size+1;
    }
    if at!=n+1 {return -1;}
    return found;
}
fn kx_choice(c,name) {
    let list=sw_field(c);
    return kx_find(list,sw_length(c),name);
}
fn kx_optional_list(c) {
    let list=sw_field(c);
    return list && (!sw_length(c) || kx_find(list,sw_length(c),"")>=0);
}
fn kx_first_ok(strict,sequence) {return !strict || sequence==1;}
fn kx_discard(guess,kex,host) {return guess && (kex!=2 || host!=2);}
// Return 2 to discard a wrong optimistic guess, 1 for normal operation.
fn kx_negotiate(s,c,p,n) {
    sw_begin(c,p,n);
    if sw_get8(c)!=20 || !sw_take(c,16) {return 0;}
    let alg=sw_field(c);let size=sw_length(c);
    let kex=kx_select(1,kx_local_kex(s),alg,size,st_server(s));
    let host_names=sw_field(c);
    let host=kx_select(2,kx_local_host(s),host_names,sw_length(c),st_server(s));
    let c2s=kx_cipher(c,st_server(s));
    let s2c=kx_cipher(c,st_server(s));
    if kex<=0 || host<=0 || c2s<=0 || s2c<=0 {return 0;}
    // All offered ciphers provide authentication. Both MAC fields must
    // still parse as name-lists.
    if !kx_optional_list(c) || !kx_optional_list(c) {return 0;}
    let names=sw_field(c);
    let zc=kx_select(3,kx_compressions(s),names,sw_length(c),st_server(s));
    names=sw_field(c);
    let zs=kx_select(3,kx_compressions(s),names,sw_length(c),st_server(s));
    if !zc || !zs {return 0;}
    if !kx_optional_list(c) || !kx_optional_list(c) {return 0;}
    let guess=sw_get8(c);
    if sw_get32(c) || sw_left(c)!=0 {return 0;}
    let strict=load64(s+48);
    if !ssh_epoch(s) {
        let marker="kex-strict-s-v00@openssh.com";
        if st_server(s) {marker="kex-strict-c-v00@openssh.com";}
        strict=kx_find(alg,size,marker)>0;
        if !kx_first_ok(strict,load64(st_rx(s)+48)) {return 0;}
    }
    // ChaCha uses the SSH sequence as its nonce. Require strict KEX from
    // the initial exchange onward and never silently choose another cipher.
    if !sp_allowed(c2s,strict) || !sp_allowed(s2c,strict) {return 0;}
    store64(s+48,strict);
    store64(s+312,(zc>>2)==2);store64(s+320,(zs>>2)==2);
    store64(s+280,host>>2);store64(s+288,kex>>2);
    store64(st_pending(s,0),c2s);store64(st_pending(s,1),s2c);
    if kx_discard(guess,kex&3,host&3) {return 2;}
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
fn kx_transcript(s,w,blob,bn) {
    let hash=w+512;let tmp=w+1536;let hybrid=load64(s+288)==2;
    let vc=st_version();let nc=sw_len(vc);let vs=s+384;let ns=load64(s+104);
    let ic=w+2048;let icn=load64(w+240);let is=w+3072;let isn=load64(w+248);
    if st_server(s) {
        vs=vc;ns=nc;vc=s+384;nc=load64(s+104);
        is=ic;isn=icn;ic=w+3072;icn=load64(w+248);
    }
    let kn=0;
    if hybrid {kn=kx_hybrid_secret(w+160,w+128);}
    else {kn=kx_mpint(w+160,w+128);}
    if !kn {return 0;}
    store64(w+232,kn);
    return crypto_sha256_init(hash)
        && kx_hash_field(hash,vc,nc,tmp) && kx_hash_field(hash,vs,ns,tmp)
        && kx_hash_field(hash,ic,icn,tmp) && kx_hash_field(hash,is,isn,tmp)
        && kx_hash_field(hash,blob,bn,tmp)
        && kx_hash_field(hash,kx_qc(w,hybrid),kx_qc_size(hybrid),tmp)
        && kx_hash_field(hash,kx_qs(w,hybrid),kx_qs_size(hybrid),tmp)
        && crypto_sha256_update(hash,w+160,kn) && crypto_sha256_final(hash,w+200);
}
fn kx_hash(s,w) {
    let c=sw_begin(w,w+320,64);
    return sw_ed_put(c,st_pub(s),32) && kx_transcript(s,w,w+324,51);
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
// Retain the signature over the session ID for an independent verifier.
// Later exchanges sign a different hash and must leave this pair intact.
fn kx_record_signature(s,sig,verified) {
    if verified!=1 {return 0;}
    if !load64(s+40) {cr_copy(st_host_signature(s),sig,64);}
    return 1;
}
// RFC 4253 section 7.2. Keep the four first digests at 384..511.
// The reply is finished, so 1728..1855 now holds two complete traffic
// keys. Only ChaCha needs a second digest, HASH(K || H || K1).
fn kx_key(w,direction) {return w+1728+direction*64;}
fn kx_expand(w,direction,cipher) {
    let key=kx_key(w,direction);
    cr_copy(key,w+448+direction*32,32);
    if cipher!=3 {return 1;}
    let p=w+1536;let n=load64(w+232);
    cr_copy(p+n+32,key,32);
    return crypto_sha256(p,n+64,key+32);
}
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
    return kx_expand(w,0,load64(st_pending(s,0))) && kx_expand(w,1,load64(st_pending(s,1)));
}
// Direction 0 = A/C (client to server), 1 = B/D (server to client).
// NEWKEYS itself still travels under the old key in that direction.
fn kx_direction(server,sending) {
    if sending {return server;}
    return 1-server;
}
fn kx_install(s,w,sending) {
    let direction=kx_direction(st_server(s),sending);
    let d=st_tx(s);if !sending {d=st_rx(s);}
    return sp_install_cipher(d,kx_key(w,direction),w+384+direction*32,
        load64(s+48),load64(st_pending(s,direction)))
        && st_zip_install(s,sending,load64(s+312+8*direction));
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
// A rekey must be signed by the very same public key or certificate.
// The proof retained for the session ID is always from the first exchange.
fn kx_host_sizes(id,bn,sn) {
    if id==1 {return bn==51 && sn==83;}
    return id>=2 && id<=8 && bn>=1 && bn<=st_host_max() && sn>=1 && sn<=st_signature_max();
}
fn kx_retain(s,id,blob,bn,sig,sn,verified) {
    if verified!=1 || !kx_host_sizes(id,bn,sn) {return 0;}
    if load64(s+40) {
        if st_host_len(s)!=bn {return 0;}
        return shk_equal_blob(st_host_blob(s),blob,bn);
    }
    // Preserve the original raw-key API for ordinary Ed25519 keys only.
    if id==1 && (!kx_accept_host(s,blob+19) || !kx_record_signature(s,sig+19,1)) {return 0;}
    cr_copy(st_host_blob(s),blob,bn);cr_copy(st_signature_blob(s),sig,sn);
    store64(s+256,id);store64(s+264,bn);store64(s+272,sn);
    return 1;
}
fn kx_client(s,w) {
    let hybrid=load64(s+288)==2;
    let c=sw_begin(w,kx_packet(w),1536);
    if !kx_public(w,hybrid) || !sw_byte(c,30)
        || !sw_string(c,kx_qc(w,hybrid),kx_qc_size(hybrid))
        || !st_send(s,kx_packet(w),sw_size(c)) {return 0;}
    let n=kx_expect(s,31);if !n {return 0;}
    sw_begin(c,st_in(s)+1,n-1);
    let blob=sw_field(c);let bn=sw_length(c);
    let qs=sw_field(c);
    if !blob || !qs || !kx_share_size(0,hybrid,sw_length(c)) {return 0;}
    let sig=sw_field(c);let sn=sw_length(c);let id=load64(s+280);
    if !sig || sw_left(c)!=0 || !kx_host_sizes(id,bn,sn) {return 0;}
    cr_copy(kx_qs(w,hybrid),qs,kx_qs_size(hybrid));
    if !kx_decaps(w,hybrid) || !kx_transcript(s,w,blob,bn) {return 0;}
    return kx_retain(s,id,blob,bn,sig,sn,shk_verify(id,blob,bn,sig,sn,w+200,32));
}
fn kx_server(s,w) {
    let n=kx_expect(s,30);if !n {return 0;}
    let c=sw_begin(w,st_in(s)+1,n-1);
    let qc=sw_field(c);let hybrid=load64(s+288)==2;
    if !qc || !kx_share_size(1,hybrid,sw_length(c)) || sw_left(c)!=0 {return 0;}
    cr_copy(kx_qc(w,hybrid),qc,kx_qc_size(hybrid));
    if !kx_encaps(w,hybrid) || !kx_hash(s,w)
        || !crypto_ed25519_sign(st_seed(s),w+200,32,w+256) {return 0;}
    sw_begin(c,kx_packet(w),1536);
    return sw_byte(c,31) && sw_ed_put(c,st_pub(s),32)
        && sw_string(c,kx_qs(w,hybrid),kx_qs_size(hybrid))
        && sw_ed_put(c,w+256,64) && st_send(s,kx_packet(w),sw_size(c));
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
// Both complete KEXINITs and the pending choices are now fixed. Keep
// the previous traffic state until NEWKEYS in each direction.
fn kx_finish(s,w) {
    if !crypto_random(w+32,32) {return 0;}
    if st_server(s) {if !kx_server(s,w) {return 0;}}
    else if !kx_client(s,w) {return 0;}
    if !kx_derive(s,w) {return 0;}
    store8(w+1664,21);
    if !st_send(s,w+1664,1) || !kx_install(s,w,1) {return 0;}
    if kx_expect(s,21)!=1 || !kx_install(s,w,0) {return 0;}
    store64(s+296,load64(s+288));
    store64(s+40,ssh_epoch(s)+1);store64(s+72,sn_now());
    return load64(s+72)>=0;
}
fn kx_exchange(s,w,peer_n) {
    let server=st_server(s);
    let local_n=kx_propose(s,w,w+2048,server,!ssh_epoch(s));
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
    return kx_finish(s,w);
}
fn kx_run(s,peer_n) {
    if !st_live(s) {return 0;}
    let deadline=load64(s+56);
    store64(s+56,st_deadline(s));
    let w=cr_alloc(kx_work_size());
    let ok=w && crypto_sha256_size()<=1024 && kx_exchange(s,w,peer_n);
    cr_free(w,kx_work_size());store64(s+56,deadline);
    if !ok {return st_fail(s,"SSH key exchange failed");}
    return 1;
}
