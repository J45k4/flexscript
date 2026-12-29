// Separate, one-use application approvals. The verifier retains the
// request in private storage and sends only the 48-byte challenge to the
// signer. Use serialized access to a request and its credential counter.
import "credential.flex";

fn fido_login_kind() {return 1;}
fn fido_release_kind() {return 2;}
fn fido_os_login_kind() {return 3;}
fn fido_os_grant_kind() {return 4;}
fn fa_digest_kind(kind) {return kind==2 || kind==4;}
fn fa_scope_size(kind,n) {
    if kind==1 {return n>11;}
    if kind==2 {return n>13;}
    return (kind==3 || kind==4) && n==12;
}
fn fa_scope(kind,rp,n) {
    if !fa_scope_size(kind,n) {return 0;}
    if kind==1 {return crypto_equal(rp,"flex:login:",11);}
    if kind==2 {return crypto_equal(rp,"flex:release:",13);}
    if kind==3 {return crypto_equal(rp,"flexos:login",12);}
    return crypto_equal(rp,"flexos:grant",12);
}
fn fa_action(kind) {
    if kind==1 {return "login";}
    if kind==2 {return "release";}
    if kind==3 {return "flexos.login";}
    if kind==4 {return "flexos.grant.fs.read";}
    return 0;
}
fn fa_deadline(now,ttl) {
    if now<0 || now>=253402300800000 || ttl<1 || ttl>300000 {return 0;}
    let end=now+ttl;
    if end>=253402300800000 {return 0;}
    return end;
}
fn fa_live(start,end,now) {
    return start>=0 && start<=now && now<end && end<=253402300799999 && end-start<=300000;
}
fn fa_fields(c,kind,subject,digest) {
    if c<=0 || !fido_device_algorithm(fido_cred_alg(c)) || !(fido_cred_flags(c)&4) {return 0;}
    let rp=fido_cred_rp(c);
    if !fa_scope(kind,rp,fido_rp_len(rp)) || !fido_rp_len(subject) {return 0;}
    if fa_digest_kind(kind) {return cr_span(digest,32);}
    return digest==0;
}

// A deterministic CBOR array gives an unambiguous length for every
// element. Include the exact enrolled public credential ID and RP as
// well as the action, account/artifact/app, content digest and challenge.
fn fa_hash(c,kind,subject,digest,challenge,out) {
    if !fa_fields(c,kind,subject,digest) || !cr_span(challenge,48) || !cr_span(out,32) {return 0;}
    let w=cr_alloc(2072);if !w {return 0;}
    fc_writer(w,w+24,2048);fc_array(w,9);
    fc_text(w,"Flexscript approval v1");fc_text(w,fido_cred_rp(c));
    fc_bytes(w,fido_cred_id(c),fido_cred_id_len(c));fc_int(w,fido_cred_alg(c));
    fc_bytes(w,fido_cred_pub(c),fido_pub_size(fido_cred_alg(c)));fc_text(w,fa_action(kind));
    fc_text(w,subject);fc_bytes(w,digest,32*fa_digest_kind(kind));
    fc_bytes(w,challenge,48);
    let ok=fc_size(w)>0 && crypto_sha256(w+24,fc_size(w),out);
    cr_free(w,2072);
    return ok;
}

// Layout: live marker, issue and expiry times in big-endian milliseconds,
// 32 fresh random bytes, then the private expected clientDataHash.
fn fido_request(c,kind,subject,digest,now,ttl) {
    let end=fa_deadline(now,ttl);
    if !end {return 0;}
    let req=cr_alloc(88);if !req {return 0;}
    cr_store64be(req+8,now);cr_store64be(req+16,end);
    if !crypto_random(req+24,32) || !fa_hash(c,kind,subject,digest,req+8,req+56) {return cr_free(req,88);}
    store64(req,1);
    return req;
}
fn fido_challenge(req) {
    if req<=0 || load64(req)!=1 {return 0;}
    return req+8;
}
fn fido_request_free(req) {return cr_free(req,88);}
fn fa_consume(req) {
    if req<=0 || load64(req)!=1 {return 0;}
    store64(req,0);return 1;
}
fn fa_take(req,n) {return fa_consume(req) && n==72;}

// Independent signer. Display and confirm trusted local action details
// before calling this. The token confirms UP and UV, not transaction text.
fn fido_respond(dev,c,kind,subject,digest,challenge,n,pin,pin_n,out) {
    if dev<=0 || n!=48 || !cr_span(challenge,48) || !cr_span(out,72) {return 0;}
    let w=cr_alloc(32);if !w {return 0;}
    let ok=fa_hash(c,kind,subject,digest,challenge,w)
        && fido_assert(dev,c,w,1,pin,pin_n,fido_cred_counter(c),out)>=0;
    cr_free(w,32);
    return ok;
}

// Reconstruct the exact signed authenticatorData || clientDataHash.
// This profile has mandatory UP and UV and no signed extensions.
fn fa_flags(flags,registered,padding) {
    return !padding && fido_flags(flags,0,1) && !(flags&128) && !((flags^registered)&8);
}
fn fa_verify(c,hash,raw,previous) {
    if !cr_span(raw,72) || !fa_flags(load8(raw+64),fido_cred_flags(c),
        load8(raw+69)|load8(raw+70)|load8(raw+71)) || previous<fido_cred_counter(c) {return -1;}
    let ok=fido_compact_signature(fido_cred_alg(c),fido_cred_pub(c),fido_cred_data(c),hash,raw);
    return fido_verified_counter(previous,cr_load32be(raw+65),ok);
}

// Consume on every attempt, including a bad signature or expired request.
// Supply the server's original action, a fresh trusted clock reading and
// the last persisted counter. Commit the returned counter before acting.
fn fido_finish(req,c,kind,subject,digest,now,previous,raw,n) {
    if !fa_take(req,n) || !fa_live(cr_load64be(req+8),cr_load64be(req+16),now) {return -1;}
    let hash=cr_alloc(32);if !hash {return -1;}
    let count= -1;
    if fa_hash(c,kind,subject,digest,req+8,hash) && crypto_equal(hash,req+56,32) {
        count=fa_verify(c,hash,raw,previous);
    }
    cr_free(hash,32);
    return count;
}
