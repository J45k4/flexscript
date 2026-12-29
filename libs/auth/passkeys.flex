// Native WebAuthn with anonymous attestation. The caller owns trusted
// origin/RP configuration, challenge consumption, credential storage, and
// atomic counter updates. No device access is needed on the server.
import "challenges.flex";
import "../fido/verify.flex";
import "../json/nodes.flex";

// Retained for source compatibility. There is no global library handle.
fn auth_passkeys_init() {return 1;}

fn auth_passkey_equal(a,b) {
    return a && b && m_len(a)==m_len(b) && crypto_equal(a,b,m_len(a));
}
fn auth_passkey_decode(text,limit) {
    let n=enc_base64url_size(text);
    if n<1 || n>limit {return 0;}
    return enc_base64url_decode(text);
}

// Return the exact signed bytes. Optional error word distinguishes invalid
// credential, encoding, ceremony binding and cross-origin requests.
fn auth_passkey_client(credential,expected,kind,origin,error) {
    if error {store64(error,1);}
    if !m_len(expected) || !m_len(origin) || (!m_eq(kind,"webauthn.create") && !m_eq(kind,"webauthn.get")) {return 0;}
    let id=j_string(credential,"id");
    if !m_eq(j_string(credential,"type"),"public-key") || !m_eq(id,j_string(credential,"rawId"))
        || !auth_passkey_decode(id,1024) {return 0;}
    if error {store64(error,2);}
    let encoded=j_string(j_get(credential,"response"),"clientDataJSON");
    let bytes=auth_passkey_decode(encoded,16384);
    if !bytes || enc_base64url_size(encoded)!=m_len(bytes) || !enc_utf8(bytes) {return 0;}
    let client=j_parse(bytes);
    let cross=j_get(client,"crossOrigin");
    let foreign=(cross && (j_kind(cross)!=5 || j_value(cross))) || j_get(client,"topOrigin");
    if !auth_client_ok(m_eq(j_string(client,"type"),kind),auth_passkey_equal(j_string(client,"challenge"),expected),
                       m_eq(j_string(client,"origin"),origin),foreign) {
        if error {
            store64(error,3);
            if foreign {store64(error,4);}
        }
        return 0;
    }
    if error {store64(error,0);}
    return bytes;
}

// Registration accepts fmt "none" and an empty attestation statement.
// WebAuthn map order may differ between browser implementations.
fn auth_passkey_enroll_policy(domain,id,encoded,uv) {
    let credential_id=auth_passkey_decode(id,1024);
    let p=auth_passkey_decode(encoded,16384);let n=enc_base64url_size(encoded);
    if !credential_id || !p || !fc_valid(p,n) {return 0;}
    let end=p+n;
    let stmt=fc_named(p,end,"attStmt");
    if !fc_equal(fc_named(p,end,"fmt"),end,"none") || fc_type(stmt,end)!=5 || fc_len(stmt,end)!=0 {return 0;}
    let field=fc_named(p,end,"authData");
    let raw=fc_data(field,end,2);if !raw {return 0;}
    let c=fido_cred_parse(domain,raw,fc_len(field,end),uv);if !c {return 0;}
    if fido_cred_id_len(c)!=enc_base64url_size(id) || !crypto_equal(credential_id,fido_cred_id(c),fido_cred_id_len(c)) {
        return fido_cred_free(c);
    }
    let row=j_object();
    j_add(row,"credential_id",j_text(id));
    j_add(row,"public_key",j_text(enc_base64url(fido_cred_cose(c),fido_cred_cose_len(c))));
    j_add(row,"counter",j_number(fido_cred_counter(c)));
    j_add(row,"backup_eligible",j_boolean(fido_cred_flags(c)&8));
    fido_cred_free(c);
    return row;
}
// Legacy split API. Call only after validating the corresponding client data.
fn auth_passkey_enroll(domain,id,encoded) {return auth_passkey_enroll_policy(domain,id,encoded,0);}

fn auth_passkey_verify_policy(domain,public_key,expected_handle,previous,client,response,uv) {
    if !m_len(expected_handle) || !m_len(client) || m_len(client)>16384 {return -1;}
    let handle=j_get(response,"userHandle");
    if handle && j_kind(handle)!=0 {
        if j_kind(handle)!=2 || !auth_passkey_equal(j_value(handle),expected_handle)
            || !auth_passkey_decode(j_value(handle),64) {return -1;}
    }
    let data=j_string(response,"authenticatorData");let signature=j_string(response,"signature");
    let raw=auth_passkey_decode(data,8192);let sig=auth_passkey_decode(signature,256);
    let cose=auth_passkey_decode(public_key,4096);if !raw || !sig || !cose {return -1;}
    let pub=m_take(256);let hash=m_take(32);
    let alg=fido_public_key(cose,enc_base64url_size(public_key),pub);
    if !alg || !crypto_sha256(client,m_len(client),hash) {return -1;}
    return fido_verify_assertion(domain,alg,pub,hash,raw,enc_base64url_size(data),
        sig,enc_base64url_size(signature),uv,previous);
}
// Supply the encoded user handle and original verified webauthn.get bytes.
// Return the new uint32 counter or -1 on failure. Zero is valid.
fn auth_passkey_verify(domain,public_key,expected_handle,previous,client,response) {
    return auth_passkey_verify_policy(domain,public_key,expected_handle,previous,client,response,0);
}

// Prefer these combined operations. Pass the exact origin from configuration
// and a freshly consumed challenge. Keep the row bound to the same account.
fn auth_passkey_register(domain,origin,expected,credential,uv) {
    if !auth_passkey_client(credential,expected,"webauthn.create",origin,0) {return 0;}
    return auth_passkey_enroll_policy(domain,j_string(credential,"id"),
        j_string(j_get(credential,"response"),"attestationObject"),uv);
}
fn auth_passkey_login(domain,origin,expected,credential,row,handle,uv) {
    let client=auth_passkey_client(credential,expected,"webauthn.get",origin,0);
    if !client || !auth_passkey_equal(j_string(credential,"id"),j_string(row,"credential_id"))
        || j_kind(j_get(row,"counter"))!=1 {return -1;}
    let response=j_get(credential,"response");
    let eligible=j_get(row,"backup_eligible");
    if eligible {
        let data=j_string(response,"authenticatorData");
        let raw=auth_passkey_decode(data,8192);
        if j_kind(eligible)!=5 || !raw || enc_base64url_size(data)<37
            || j_value(eligible)!=!!(load8(raw+32)&8) {return -1;}
    }
    return auth_passkey_verify_policy(domain,j_string(row,"public_key"),handle,j_integer(row,"counter"),client,response,uv);
}

// For in-process relying parties. The trusted binding selects a session,
// invitation or login attempt. Distinct challenges are used for registration
// and authentication, and for each UV policy. Serialize access to the table.
fn auth_passkey_tag(creating,uv) {
    if (creating!=0 && creating!=1) || (uv!=0 && uv!=1) {return 0;}
    return 1+2*creating+uv;
}
fn auth_passkey_binding(domain,binding,creating,uv) {
    let tag=auth_passkey_tag(creating,uv);
    if !tag || !fido_rp_len(domain) || !m_len(binding) {return 0;}
    let hash=auth_challenge_binding(domain,binding);
    if !hash {return 0;}
    return m_cat("webauthn:",m_cat(m_int(tag),hash));
}
fn auth_passkey_begin(table,domain,origin,binding,creating,uv,now,ttl) {
    if ttl<1 || ttl>300000 {return 0;}
    let key=auth_passkey_binding(domain,binding,creating,uv);
    if !key {return 0;}
    return auth_challenge_issue(table,origin,key,now,ttl);
}
fn auth_passkey_register_once(table,domain,origin,binding,now,credential,uv) {
    let key=auth_passkey_binding(domain,binding,1,uv);
    if !key {return 0;}
    let expected=auth_challenge_take(table,origin,key,now);
    if !expected {return 0;}
    return auth_passkey_register(domain,origin,expected,credential,uv);
}
fn auth_passkey_login_once(table,domain,origin,binding,now,credential,row,handle,uv) {
    let key=auth_passkey_binding(domain,binding,0,uv);
    if !key {return -1;}
    let expected=auth_challenge_take(table,origin,key,now);
    if !expected {return -1;}
    return auth_passkey_login(domain,origin,expected,credential,row,handle,uv);
}
