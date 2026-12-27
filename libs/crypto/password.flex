// Password storage with the second recommended profile from RFC 9106.
// Fixing the costs also bounds the work a stored record can request.
// A record is 97 bytes of PHC text, with no trailing NUL.
import "argon2id.flex";
import "base64.flex";

fn crypto_password_size() {return 97;}
fn cr_password_prefix() {return "$argon2id$v=19$m=65536,t=3,p=4$";}
fn cr_password_cost(password,n,salt,out) {
    return crypto_argon2id(password,n,salt,16,65536,3,4,out,32);
}

// fields holds the 24-byte and 44-byte padded encodings, in order.
// PHC omits the two '=' bytes on the salt and one on the tag.
fn cr_password_pack(record,fields,header) {
    cr_copy(record,header,31);
    cr_copy(record+31,fields,22);
    store8(record+53,36);
    cr_copy(record+54,fields+24,43);
    return 1;
}
fn cr_password_unpack(record,fields,header) {
    if !crypto_equal(record,header,31) || load8(record+53)!=36 {return 0;}
    cr_copy(fields,record+31,22);
    store8(fields+22,61);store8(fields+23,61);
    cr_copy(fields+24,record+54,43);
    store8(fields+67,61);
    return 1;
}

// Write to scratch first. Keep the new record private until complete.
fn crypto_password_hash(password,n,out,capacity) {
    if n>1048576 || !cr_span(password,n) || capacity<crypto_password_size() || !cr_span(out,capacity)
        || cr_overlap(password,n,out,crypto_password_size()) {return 0;}
    let w=cr_alloc(128);
    if !w {return 0;}
    let ok=crypto_random(w,16) && cr_password_cost(password,n,w,w+16)
        && crypto_base64(w,16,w+48,24)==24 && crypto_base64(w+16,32,w+72,44)==44;
    if ok {cr_password_pack(out,w+48,cr_password_prefix());}
    cr_free(w,128);
    return ok;
}
// Accept exactly our canonical PHC format. Restore padding to reuse the
// strict Base64 decoder, including its unused-bit checks on the final digit.
fn cr_password_decode(record,w) {
    return cr_password_unpack(record,w+48,cr_password_prefix())
        && crypto_unbase64(w+48,24,w,16)==16
        && crypto_unbase64(w+72,44,w+16,32)==32;
}
fn crypto_password_verify(password,n,record,size) {
    if size!=crypto_password_size() || n>1048576 || !cr_span(password,n) || !cr_span(record,size) {return 0;}
    let w=cr_alloc(128);
    if !w {return 0;}
    let valid=cr_password_decode(record,w) && cr_password_cost(password,n,w,w+48)
        && crypto_equal(w+16,w+48,32);
    cr_free(w,128);
    return valid;
}
