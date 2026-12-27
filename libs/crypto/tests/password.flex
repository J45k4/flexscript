import "../password.flex";

// Exercise the parser before the expensive password derivation. A change
// to any fixed header byte or separator must reject the entire record.
fn password_parse_tests(p,known) {
    let w=p+104;
    cr_copy(p,known,97);
    if !cr_password_decode(p,w) {return 0;}
    let i=0;
    while i<16 {
        if load8(w+i)!=i {return 0;}
        i=i+1;
    }
    i=0;
    while i<97 {
        let c=load8(p+i);
        // Padding is absent in both PHC fields, including the last digit.
        if i<31 || i==53 {store8(p+i,c^1);}
        else {store8(p+i,61);}
        if cr_password_decode(p,w) {return 0;}
        store8(p+i,c);
        i=i+1;
    }
    // The last salt digit has four unused bits, the tag digit two.
    i=0;
    while i<64 {
        store8(p+52,cr_b64_digit(i));
        if cr_password_decode(p,w)!=((i&15)==0) {return 0;}
        store8(p+52,load8(known+52));
        store8(p+96,cr_b64_digit(i));
        if cr_password_decode(p,w)!=((i&3)==0) {return 0;}
        store8(p+96,load8(known+96));
        i=i+1;
    }
    return 1;
}

fn main() {
    // Independent PHC output from cryptography Argon2id. Salt 00..0f.
    let known="$argon2id$v=19$m=65536,t=3,p=4$AAECAwQFBgcICQoLDA0ODw$Lu0Ko+Hz4vqqaWif39pzUY/WWJeUPr0FVe82qGIJ3EA";
    let p=cr_alloc(240);
    if !p || crypto_password_size()!=97 {return 1;}
    if !password_parse_tests(p,known) {return 11;}
    if !crypto_password_verify("example password",16,known,97) {return 2;}
    if crypto_password_verify("example password",15,known,97) {return 3;}
    if crypto_password_verify(0,0,known,96) || crypto_password_verify(0,0,known,98) {return 4;}
    cr_copy(p,known,97);
    store8(p+96,66);
    if crypto_password_verify("example password",16,p,97) {return 5;}
    cr_copy(p,known,97);
    store8(p+20,57);
    if crypto_password_verify("example password",16,p,97) {return 6;}
    if crypto_password_hash(p,16,p+3,97) || crypto_password_hash("test",4,p,96) {return 7;}
    cr_fill(p,0xab,240);
    if !crypto_password_hash("example password",16,p+1,97) || load8(p)!=0xab || load8(p+98)!=0xab {return 8;}
    if !crypto_password_verify("example password",16,p+1,97) {return 9;}
    if !crypto_password_hash("example password",16,p+101,97) || crypto_equal(p+32,p+132,22) {return 10;}
    return cr_free(p,240);
}
