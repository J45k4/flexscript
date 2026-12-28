// OpenSSH security-key signatures and client authentication. The FIDO
// layer verifies the assertion against the key, application and challenge
// before any signature bytes are released to the SSH caller.
import "sk-key.flex";
import "mfa.flex";
import "../fido/assertion.flex";

fn ssk_require_uv(flags,pin_n) {return (flags&4)!=0 || pin_n>0;}
// Assertion flags are distinct from the flags stored in an identity.
// Only UP, UV and valid backup eligibility/state bits can be represented
// here. The OpenSSH signature has no field for authenticator extensions.
fn ssk_approved(verified,flags,uv) {
    return verified==1 && (flags&~0x1c)==1 && (!(flags&16) || (flags&8)!=0)
        && (!uv || (flags&4)!=0);
}
fn ssk_inputs(key,dev,pin,pin_n) {
    return ssk_valid(key) && cr_span(dev,fh_size()) && pin_n<=63 && cr_span(pin,pin_n)
        && !cr_overlap(dev,fh_size(),key,ssk_size()) && !cr_overlap(dev,fh_size(),pin,pin_n)
        && fh_live(dev) && fido_user_policy(ssh_sk_uv(key),pin,pin_n);
}
// Reject impossible capacities before asking for a touch. The actual
// ECDSA length depends on the two signed mpint encodings.
fn ssk_capacity(alg,cap) {return (alg== -7 && cap>=57) || (alg== -8 && cap>=103);}
fn ssk_buffers(key,dev,pin,pin_n,msg,n,out,cap) {
    return ssk_inputs(key,dev,pin,pin_n) && cr_span(msg,n) && ssk_output(key,out,cap)
        && !cr_overlap(dev,fh_size(),msg,n) && !cr_overlap(dev,fh_size(),out,cap)
        && !cr_overlap(msg,n,out,cap) && !cr_overlap(pin,pin_n,out,cap)
        && ssk_capacity(load64(key),cap);
}

fn ssk_pair(pair,raw) {
    let r=kx_mpint(pair,raw);if !r {return 0;}
    let s=kx_mpint(pair+r,raw+32);if !s {return 0;}
    return r+s;
}
// Neither the flags nor the counter belong inside the signature string.
// Preserve the counter's original big-endian bytes.
fn ssk_signature_fields(c,alg,raw,pair) {
    let sig=raw;let n=64;
    if alg== -7 {sig=pair;n=ssk_pair(pair,raw);}
    return n>0 && sw_string(c,sig,n) && sw_byte(c,load8(raw+64)) && sw_word(c,cr_load32be(raw+65));
}
// w contains a cursor, 128 bytes of staging and up to two 37-byte
// positive mpints. Check capacity before touching the destination.
fn ssk_signature(w,alg,raw,out,cap) {
    let c=sw_begin(w,w+32,128);
    if !sw_text(c,ssk_name(alg)) || !ssk_signature_fields(c,alg,raw,w+160) {return -1;}
    let n=sw_size(c);
    if n>cap {return -1;}
    cr_copy(out,w+32,n);
    return n;
}
fn ssh_sk_sign(key,dev,pin,pin_n,msg,n,out,cap) {
    if !ssk_buffers(key,dev,pin,pin_n,msg,n,out,cap) {return -1;}
    let w=cr_alloc(344);if !w {return -1;}
    let hash=w+240;let raw=w+272;
    let alg=load64(key);let uv=ssk_require_uv(load64(key+8),pin_n);
    let size= -1;
    if crypto_sha256(msg,n,hash) {
        let ok=fido_assert_raw(dev,ssh_sk_rp(key),alg,ssk_point(key),ssk_id(key),
            load64(key+16),hash,uv,pin,pin_n,raw);
        if ssk_approved(ok,load8(raw+64),uv) {size=ssk_signature(w,alg,raw,out,cap);}
    }
    cr_free(w,344);
    return size;
}

// RFC 4252 signs string(session_id) followed by the exact type-50
// payload up to (and excluding) the signature string.
fn ssk_userauth(s,user,key) {
    let c=su_userauth(s,user,"publickey");
    if !sw_byte(c,1) || !sw_text(c,ssk_name(load64(key)))
       || !sw_string(c,ssk_blob(key),load64(key+24)) {return 0;}
    return c;
}
// Submit on an already started userauth service, including after PK_OK.
fn ssk_submit(s,user,key,dev,pin,pin_n,sig) {
    let c=ssk_userauth(s,user,key);
    if !c || !sn_left(sn_now(),st_deadline(s)) {return 0;}
    let msg=su_prefix(st_out(s),st_sid(s));
    let n=ssh_sk_sign(key,dev,pin,pin_n,msg,36+sw_size(c),sig,128);
    if n<1 || !sw_string(c,sig,n) || !st_message(s,c) {return 0;}
    return su_login_reply(s);
}
fn ssk_request(s,user,key,dev,pin,pin_n,sig) {
    if !su_start(s) {return 0;}
    return ssk_submit(s,user,key,dev,pin,pin_n,sig);
}
fn ssk_continue(reply,mfa) {return reply==2 && mfa==1;}
fn ssh_auth_sk(s,user,key,dev,pin,pin_n,mfa) {
    if !su_ready(s,user,0) || (mfa!=0 && mfa!=1) || !ssk_inputs(key,dev,pin,pin_n) {return 0;}
    let sig=cr_alloc(128);if !sig {return 0;}
    store64(s+56,st_deadline(s));
    let reply=ssk_request(s,user,key,dev,pin,pin_n,sig);
    cr_free(sig,128);
    let ok=reply==1;
    if ssk_continue(reply,mfa) {ok=su_interactive_tty(s,user);}
    return su_result(s,ok==1 && sn_left(sn_now(),load64(s+56))>0);
}
