// RFC 4251 binary types. A cursor is four words: base, extent, position,
// last string length. Errors stick until sw_begin resets the cursor.
// Treat input lengths as unsigned wire values, never as native pointers.
import "../crypto/common.flex";

fn sw_len(z) {
    if z<=0 {return -1;}
    let n=0;
    while load8(z+n) {n=n+1;}
    return n;
}
fn sw_eq(p,n,z) {return z>0 && n==sw_len(z) && crypto_equal(p,z,n);}
fn sw_begin(c,p,n) {
    store64(c,p);store64(c+8,n);store64(c+16,0);store64(c+24,0);
    if p<=0 || !cr_span(p,n) {store64(c+16,-1);}
    return c;
}
fn sw_ok(c) {return load64(c+16)>=0;}
fn sw_size(c) {return load64(c+16);}
fn sw_left(c) {
    if !sw_ok(c) {return -1;}
    return load64(c+8)-load64(c+16);
}
fn sw_error(c) {store64(c+16,-1);store64(c+24,0);return 0;}
fn sw_fits(at,n,limit) {return at>=0 && at<=limit && n>=0 && n<=limit-at;}
fn sw_take(c,n) {
    let at=load64(c+16);
    if !sw_fits(at,n,load64(c+8)) {return sw_error(c);}
    store64(c+16,at+n);
    return load64(c)+at;
}
fn sw_byte(c,x) {
    if x<0 || x>255 {return sw_error(c);}
    let p=sw_take(c,1);if !p {return 0;}
    store8(p,x);return 1;
}
fn sw_word(c,x) {
    if x<0 || x>0xffffffff {return sw_error(c);}
    let p=sw_take(c,4);if !p {return 0;}
    cr_store32be(p,x);return 1;
}
fn sw_quad(c,x) {
    let p=sw_take(c,8);if !p {return 0;}
    cr_store64be(p,x);return 1;
}
fn sw_bytes(c,p,n) {
    if !cr_span(p,n) {return sw_error(c);}
    let dst=sw_take(c,n);if !dst {return 0;}
    cr_copy(dst,p,n);return 1;
}
fn sw_string(c,p,n) {return sw_word(c,n) && sw_bytes(c,p,n);}
fn sw_text(c,z) {return sw_string(c,z,sw_len(z));}
fn sw_get8(c) {let p=sw_take(c,1);if !p {return 0;}return load8(p);}
fn sw_get32(c) {let p=sw_take(c,4);if !p {return 0;}return cr_load32be(p);}
fn sw_get64(c) {let p=sw_take(c,8);if !p {return 0;}return cr_load64be(p);}
fn sw_field(c) {
    let n=sw_get32(c);
    let p=sw_take(c,n);
    if p {store64(c+24,n);}
    return p;
}
fn sw_length(c) {return load64(c+24);}
fn sw_match(c,z) {
    let p=sw_field(c);
    return p && sw_eq(p,sw_length(c),z);
}

// Both Ed25519 blobs contain a name and a byte string. Check both lengths
// before returning a borrowed view into the received packet.
fn sw_ed_put(c,data,n) {
    return sw_word(c,19+n) && sw_text(c,"ssh-ed25519") && sw_string(c,data,n);
}
fn sw_ed_get(c,n) {
    let p=sw_field(c);
    if !p || sw_length(c)!=19+n || cr_load32be(p)!=11
        || !crypto_equal(p+4,"ssh-ed25519",11) || cr_load32be(p+15)!=n {
        return sw_error(c);
    }
    return p+19;
}
