import "../../auth/passkeys.flex";

// Ceremony and verification policy give four distinct binding tags.
ensures (result!=0)==((creating==0 || creating==1) && (uv==0 || uv==1));
ensures !result || (result>=1 && result<=4);
fn faw_prove_tag(creating,uv) {return auth_passkey_tag(creating,uv);}

requires (a==0 || a==1) && (b==0 || b==1);
requires (u==0 || u==1) && (v==0 || v==1);
ensures result==(a==b && u==v);
fn faw_prove_separation(a,b,u,v) {return auth_passkey_tag(a,u)==auth_passkey_tag(b,v);}

// A matched slot always expires before parsing a response. Neither an
// expired slot nor a second take can return success.
requires writable_bytes(4096,8);
reads bytes(4096,8);
modifies bytes(4096,8);
ensures (result==1)==(now>=0 && old(load64(4096))>now);
ensures load64(4096)==0;
fn faw_prove_take(now) {return auth_consume_challenge(4096,1,now);}

requires writable_bytes(4096,8);
reads bytes(4096,8);
modifies bytes(4096,8);
ensures result==0 && load64(4096)==0;
fn faw_prove_once(now,later) {
    auth_consume_challenge(4096,1,now);
    return auth_consume_challenge(4096,1,later);
}

requires ttl<1 || ttl>300000;
reads nothing;
modifies nothing;
ensures result==0;
fn faw_prove_bad_ttl(table,rp,origin,binding,creating,uv,now,ttl) {
    return auth_passkey_begin(table,rp,origin,binding,creating,uv,now,ttl);
}

ensures result==(ceremony!=0 && challenge!=0 && origin!=0 && !cross);
fn faw_prove_origin(ceremony,challenge,origin,cross) {
    return auth_client_ok(ceremony,challenge,origin,cross);
}
