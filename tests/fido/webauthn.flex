// Input is a pair of disposable browser responses created by the oracle.
// Distinguish invalid enrollment (2) from invalid assertion (3).
import "auth/passkeys.flex";

fn main(argc,argv) {
    if argc!=4 || !auth_passkeys_init() {return 1;}
    let registration=j_parse(load64(argv+8));
    let login=j_parse(load64(argv+16));
    let uv=m_number(load64(argv+24));
    let origin="https://login.example.org";let rp="example.org";
    let row=auth_passkey_register(rp,origin,"registration",registration,uv);
    if !row {return 2;}
    let n=auth_passkey_login(rp,origin,"authentication",login,row,"YWNjb3VudA",uv);
    if n<0 {return 3;}
    if !m_eq(j_string(row,"credential_id"),j_string(registration,"id")) {return 4;}
    let client=auth_passkey_client(login,"authentication","webauthn.get",origin,0);
    if !client || auth_passkey_verify(rp,j_string(row,"public_key"),"YWNjb3VudA",
        j_integer(row,"counter"),client,j_get(login,"response"))!=n {return 5;}
    if auth_passkey_verify("other.example.org",j_string(row,"public_key"),"YWNjb3VudA",
        j_integer(row,"counter"),client,j_get(login,"response"))>=0 {return 6;}
    if n>0 {
        j_put(row,"counter",j_number(n));
        if auth_passkey_login(rp,origin,"authentication",login,row,"YWNjb3VudA",uv)!= -1 {return 7;}
    }
    m_print(1,m_int(n));return 0;
}
