// CTAP2 authenticatorGetAssertion with a single allowed credential.
// Every published signature is checked against the selected public key.
import "verify.flex";
import "pin.flex";

fn fido_user_policy(uv,pin,pin_n) {
    if uv!=0 && uv!=1 {return 0;}
    if !pin_n {return pin==0;}
    return fpin_valid_pin(pin,pin_n);
}
fn fido_device_algorithm(alg) {return alg== -7 || alg== -8;}
fn fido_descriptor(w,id,n) {
    fc_array(w,1);fc_map(w,2);
    fc_text(w,"id");fc_bytes(w,id,n);
    fc_text(w,"type");fc_text(w,"public-key");
    return fc_size(w);
}
fn fido_pin_fields(w,first,protocol,mac) {
    if !protocol {return 1;}
    if protocol!=1 && protocol!=2 {return fc_error(w);}
    fc_int(w,first);fc_bytes(w,mac,16*protocol);
    fc_int(w,first+1);return fc_int(w,protocol);
}
fn fido_get_body(w,rp,id,id_n,hash,uv,protocol,mac) {
    let builtin=uv && !protocol;
    fc_map(w,4+2*(protocol!=0));
    fc_int(w,1);fc_text(w,rp);
    fc_int(w,2);fc_bytes(w,hash,32);
    fc_int(w,3);fido_descriptor(w,id,id_n);
    fc_int(w,5);fc_map(w,1+builtin);
    fc_text(w,"up");fc_bool(w,1);
    if builtin {fc_text(w,"uv");fc_bool(w,1);}
    fido_pin_fields(w,6,protocol,mac);
    return fc_size(w);
}
fn fido_allowed_id(p,end,id,id_n) {
    // CTAP permits omission if the allow list contained just one entry.
    if !p {return 1;}
    let actual=fc_blob(fc_named(p,end,"id"),end,id_n);
    return actual && crypto_equal(actual,id,id_n) && fc_equal(fc_named(p,end,"type"),end,"public-key");
}
fn fido_one_assertion(p,end) {
    let count=fc_get(p,end,5);
    return !count || fc_num(count,end,0)==1;
}
fn fido_get_result(p,end,rp,alg,pub,id,id_n,hash,uv,out) {
    if !fido_one_assertion(p,end) || !fido_allowed_id(fc_get(p,end,1),end,id,id_n) {return 0;}
    let data=fc_blob(fc_get(p,end,2),end,37);
    let s=fc_get(p,end,3);let sig=fc_data(s,end,2);
    // The compact representation preserves all 37 signed bytes. Never
    // remove signed extension data from a longer authenticatorData value.
    if !data || !sig || !fido_auth_header(rp,data,37,0,uv) || (load8(data+32)&128) {return 0;}
    if !fido_signature(alg,pub,hash,data,37,sig,fc_len(s,end),out) {return 0;}
    cr_copy(out+64,data+32,5);cr_fill(out+69,0,3);
    return 1;
}

// UV with a PIN uses clientPIN. UV with no PIN requests authenticator
// verification (for example a fingerprint). A PIN always requires UV.
// The caller supplies 72 separate output bytes: raw signature, flags,
// big-endian uint32 counter and three zero padding bytes.
fn fido_assert_raw(dev,rp,alg,pub,id,id_n,hash,uv,pin,pin_n,out) {
    if dev<=0 || !fido_device_algorithm(alg) || !fido_rp_len(rp)
        || id_n<1 || id_n>1024 || !cr_span(id,id_n) || !cr_span(hash,32)
        || !cr_span(out,72) || !fido_user_policy(uv,pin,pin_n) || !fido_pub_valid(alg,pub) {return 0;}
    let w=cr_alloc(9720);if !w {return 0;}
    let mac=w+24;let body=w+56;let reply=body+2048;
    let protocol=0;
    if pin_n {
        protocol=fido_pin_auth(dev,rp,pin,pin_n,2,hash,mac);
        if !protocol {return cr_free(w,9720);}
    }
    fc_writer(w,body,2048);
    let n=fido_get_body(w,rp,id,id_n,hash,uv,protocol,mac);
    let got=fido_ctap(dev,2,body,n,reply,7608);
    let ok=got>0 && fido_get_result(reply,reply+got,rp,alg,pub,id,id_n,hash,uv || pin_n,out);
    cr_free(w,9720);
    return ok;
}

// Require backup eligibility to stay the same as at registration. Keep
// counter persistence with the relying party, which can serialize updates.
fn fido_counter_floor(c,previous) {
    return previous>=0 && previous<=0xffffffff && previous>=fido_cred_counter(c);
}
fn fido_assert(dev,c,hash,uv,pin,pin_n,previous,out) {
    if c<=0 || !cr_span(out,72) || !fido_counter_floor(c,previous) {return -1;}
    let w=cr_alloc(72);if !w {return -1;}
    let ok=fido_assert_raw(dev,fido_cred_rp(c),fido_cred_alg(c),fido_cred_pub(c),
        fido_cred_id(c),fido_cred_id_len(c),hash,uv,pin,pin_n,w);
    let count= -1;
    if ok && ((load8(w+64)^fido_cred_flags(c))&8)==0 {
        count=fido_verified_counter(previous,cr_load32be(w+65),1);
        if count>=0 {cr_copy(out,w,72);}
    }
    cr_free(w,72);
    return count;
}
