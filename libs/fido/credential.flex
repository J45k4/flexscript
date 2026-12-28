// CTAP2 authenticatorMakeCredential. Use a fresh registration challenge,
// an opaque 1..64 byte account handle and a distinct RP per application.
import "assertion.flex";

fn fido_make_body(w,rp,user,user_n,name,alg,resident,uv,protocol,mac,hash,exclude,exclude_n) {
    let builtin=uv && !protocol;
    let options=resident || builtin;
    fc_map(w,4+options+(exclude_n!=0)+2*(protocol!=0));
    fc_int(w,1);fc_bytes(w,hash,32);
    fc_int(w,2);fc_map(w,2);
    fc_text(w,"id");fc_text(w,rp);fc_text(w,"name");fc_text(w,rp);
    fc_int(w,3);fc_map(w,3);
    fc_text(w,"id");fc_bytes(w,user,user_n);
    fc_text(w,"name");fc_text(w,name);fc_text(w,"displayName");fc_text(w,name);
    fc_int(w,4);fc_array(w,1);fc_map(w,2);
    fc_text(w,"alg");fc_int(w,alg);fc_text(w,"type");fc_text(w,"public-key");
    if exclude_n {fc_int(w,5);fido_descriptor(w,exclude,exclude_n);}
    if options {
        fc_int(w,7);fc_map(w,resident+builtin);
        if resident {fc_text(w,"rk");fc_bool(w,1);}
        if builtin {fc_text(w,"uv");fc_bool(w,1);}
    }
    fido_pin_fields(w,8,protocol,mac);
    return fc_size(w);
}

// Anonymous enrollment. Validate a packed self signature when present.
// A device certificate chain is deliberately discarded, as for WebAuthn
// attestation "none". It conveys no trusted manufacturer identity here.
fn fido_attestation(fmt,stmt,end,c,hash) {
    if fc_type(stmt,end)!=5 {return 0;}
    if fc_equal(fmt,end,"none") {return fc_len(stmt,end)==0;}
    if !fc_equal(fmt,end,"packed") {return 0;}
    let alg=fc_num(fc_named(stmt,end,"alg"),end,0);
    let s=fc_named(stmt,end,"sig");let sig=fc_data(s,end,2);let n=fc_len(s,end);
    if !alg || !sig || n<1 {return 0;}
    let chain=fc_named(stmt,end,"x5c");
    if chain {
        let cert=fc_first(chain,end,4);let left=fc_len(chain,end);
        if !cert || !left || fc_len(stmt,end)!=3 {return 0;}
        while left>0 {
            if !fc_data(cert,end,2) || fc_len(cert,end)<1 {return 0;}
            cert=fc_next(cert,end);left=left-1;
        }
        return 1;
    }
    return fc_len(stmt,end)==2 && alg==fido_cred_alg(c)
        && fido_signature(alg,fido_cred_pub(c),hash,fido_cred_data(c),fido_cred_size(c),sig,n,0);
}
fn fido_make_result(p,end,rp,alg,uv,hash,exclude,exclude_n) {
    let field=fc_get(p,end,2);
    let auth=fc_data(field,end,2);if !auth {return 0;}
    let c=fido_cred_parse(rp,auth,fc_len(field,end),uv);if !c {return 0;}
    if alg!=fido_cred_alg(c) || (exclude_n==fido_cred_id_len(c) && crypto_equal(exclude,fido_cred_id(c),exclude_n))
        || !fido_attestation(fc_get(p,end,1),fc_get(p,end,3),end,c,hash) {return fido_cred_free(c);}
    return c;
}
fn fido_make_credential_ex(dev,rp,user,user_n,name,alg,resident,uv,pin,pin_n,exclude,exclude_n) {
    let name_n=fc_strlen(name,64);
    if dev<=0 || !fido_rp_len(rp) || !fido_device_algorithm(alg) || !fido_user_policy(uv,pin,pin_n)
        || user_n<1 || user_n>64 || !cr_span(user,user_n) || name_n<1 || !fc_utf8(name,name_n)
        || (resident!=0 && resident!=1) || exclude_n>1024 || !cr_span(exclude,exclude_n) {return 0;}
    let w=cr_alloc(9744);if !w {return 0;}
    let hash=w+24;let mac=w+56;let body=w+88;let reply=body+2048;
    if !crypto_random(hash,32) {return cr_free(w,9744);}
    let protocol=0;
    if pin_n {
        protocol=fido_pin_auth(dev,rp,pin,pin_n,1,hash,mac);
        if !protocol {return cr_free(w,9744);}
    }
    fc_writer(w,body,2048);
    let n=fido_make_body(w,rp,user,user_n,name,alg,resident,uv,protocol,mac,hash,exclude,exclude_n);
    let got=fido_ctap(dev,1,body,n,reply,7608);
    let c=0;
    if got>0 {c=fido_make_result(reply,reply+got,rp,alg,uv || pin_n,hash,exclude,exclude_n);}
    cr_free(w,9744);
    return c;
}
fn fido_make_credential(dev,rp,user,user_n,name,alg,resident,uv,pin,pin_n) {
    return fido_make_credential_ex(dev,rp,user,user_n,name,alg,resident,uv,pin,pin_n,0,0);
}
