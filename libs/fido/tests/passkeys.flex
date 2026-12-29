// End-to-end, in-memory relying party using a disposable Ed25519 credential.
// The device is counterless, so challenge consumption alone prevents replay.
import "../../auth/passkeys.flex";

fn fwt_client(challenge,creating) {
    let kind="webauthn.get";if creating {kind="webauthn.create";}
    let obj=j_object();
    j_add(obj,"type",j_text(kind));
    j_add(obj,"challenge",j_text(challenge));
    j_add(obj,"origin",j_text("https://login.example.org"));
    return j_encode(obj);
}
fn fwt_credential(client,response) {
    j_add(response,"clientDataJSON",j_text(enc_base64url(client,m_len(client))));
    let credential=j_object();
    j_add(credential,"type",j_text("public-key"));
    j_add(credential,"id",j_text("AQ"));
    j_add(credential,"rawId",j_text("AQ"));
    j_add(credential,"response",response);
    return credential;
}
fn fwt_registration(rp,seed,challenge) {
    let pub=m_take(32);let data=m_take(128);
    if !crypto_ed25519_public(seed,pub) || !crypto_sha256(rp,m_len(rp),data) {return 0;}
    cr_fill(data+32,0,24);
    store8(data+32,69);store8(data+54,1);store8(data+55,1);
    let w=fc_writer(m_take(24),data+56,72);
    fc_map(w,4);fc_int(w,1);fc_int(w,1);fc_int(w,3);fc_int(w,-8);
    fc_int(w,-1);fc_int(w,6);fc_int(w,-2);fc_bytes(w,pub,32);
    let n=fc_size(w);if n<=0 {return 0;}
    let obj=m_take(256);
    fc_writer(w,obj,256);fc_map(w,3);
    fc_text(w,"fmt");fc_text(w,"none");fc_text(w,"authData");fc_bytes(w,data,56+n);
    fc_text(w,"attStmt");fc_map(w,0);
    let response=j_object();
    j_add(response,"attestationObject",j_text(enc_base64url(obj,fc_size(w))));
    return fwt_credential(fwt_client(challenge,1),response);
}
fn fwt_login(rp,seed,challenge) {
    let client=fwt_client(challenge,0);
    let data=m_take(69);let sig=m_take(64);
    if !crypto_sha256(rp,m_len(rp),data) || !crypto_sha256(client,m_len(client),data+37) {return 0;}
    store8(data+32,5);cr_store32be(data+33,0);
    if !crypto_ed25519_sign(seed,data,69,sig) {return 0;}
    let response=j_object();
    j_add(response,"authenticatorData",j_text(enc_base64url(data,37)));
    j_add(response,"signature",j_text(enc_base64url(sig,64)));
    j_add(response,"userHandle",j_text("Ag"));
    return fwt_credential(client,response);
}
fn main() {
    let rp="example.org";let origin="https://login.example.org";let session="alice/1";
    let seed=m_take(32);cr_fill(seed,0x24,32);
    let table=auth_challenges(4);
    if auth_passkey_begin(table,rp,origin,session,1,1,100,300001)
        || auth_passkey_begin(table,rp,origin,session,2,1,100,1)
        || auth_passkey_begin(table,rp,origin,"",1,1,100,1) {return 1;}
    let create=auth_passkey_begin(table,rp,origin,session,1,1,100,30000);
    let get=auth_passkey_begin(table,rp,origin,session,0,1,100,30000);
    if m_len(create)!=43 || m_len(get)!=43 || m_eq(create,get) {return 2;}
    let reg=fwt_registration(rp,seed,create);
    let row=auth_passkey_register_once(table,rp,origin,session,101,reg,1);
    if !row || auth_passkey_register_once(table,rp,origin,session,101,reg,1) {return 3;}
    let login=fwt_login(rp,seed,get);
    if auth_passkey_login_once(table,rp,origin,session,101,login,row,"Ag",0)!= -1
        || auth_passkey_login_once(table,rp,origin,"alice/2",101,login,row,"Ag",1)!= -1
        || auth_passkey_login_once(table,rp,"https://other.example.org",session,101,login,row,"Ag",1)!= -1
        || auth_passkey_login_once(table,"other.org",origin,session,101,login,row,"Ag",1)!= -1 {return 4;}
    if auth_passkey_login_once(table,rp,origin,session,101,login,row,"Ag",1)!=0
        || auth_passkey_login_once(table,rp,origin,session,101,login,row,"Ag",1)!= -1 {return 5;}
    get=auth_passkey_begin(table,rp,origin,session,0,1,200,30);
    login=fwt_login(rp,seed,get);
    if auth_passkey_login_once(table,rp,origin,session,201,login,row,"Aw",1)!= -1
        || auth_passkey_login_once(table,rp,origin,session,202,login,row,"Ag",1)!= -1 {return 6;}
    get=auth_passkey_begin(table,rp,origin,session,0,1,300,30);
    login=fwt_login(rp,seed,get);
    if auth_passkey_login_once(table,rp,origin,session,330,login,row,"Ag",1)!= -1
        || auth_passkey_login_once(table,rp,origin,session,329,login,row,"Ag",1)!= -1 {return 7;}
    return 0;
}
