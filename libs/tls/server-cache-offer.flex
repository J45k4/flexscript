// RFC 8446 sections 4.2.9 and 4.2.11. The enclosing ClientHello parser
// has already checked extension boundaries and uniqueness. Always validate
// both vectors completely, including offers after a candidate we could use.
import "server-config.flex";

// -1 malformed, 0 no supported mode, otherwise offset of psk_dhe_ke.
// Ignore unknown modes (including GREASE). psk_ke alone is insufficient.
requires n>=0 && n<=65535 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures (result== -1)==(n<2 || n>256 || load8(p)!=n-1);
ensures result>= -1 && result<=255;
ensures result<=0 || (result<n && load8(p+result)==1);
fn ntsc_mode_at(p,n) {
    if n<2 || n>256 || load8(p)!=n-1 {return -1;}
    let i=1;
    invariant i>=1 && i<=n;
    decreases n-i;
    while i<n {
        if load8(p+i)==1 {return i;}
        i=i+1;
    }
    return 0;
}

// The return offset points to the uint16 binders length. Hash everything
// before that field, leaving the original enclosing lengths unchanged.
fn ntsc_prefix(p,n) {
    if n<44 || n>65535 {return 0;}
    let ids=ct13_u16(p);
    if ids<7 || ids>n-37 || ct13_u16(p+2+ids)!=n-4-ids {return 0;}
    return 2+ids;
}
fn ntsc_identity_size(p,left) {
    if left<7 {return 0;}
    let k=ct13_u16(p);
    if !k || k>left-6 {return 0;}
    return 2+k+4; // length, identity, obfuscated_ticket_age
}
fn ntsc_binder_size(p,left) {
    if left<33 {return 0;}
    let k=load8(p);
    if k<32 || k>left-1 {return 0;}
    return 1+k;
}
// Each paired iteration consumes at least 7 identity and 33 binder
// bytes. Return the number of complete pairs, or zero on any mismatch.
fn ntsc_vectors(p,n) {
    let cut=ntsc_prefix(p,n);
    if !cut {return 0;}
    let i=2;
    let j=cut+2;
    let pairs=0;
    while i<cut {
        let a=ntsc_identity_size(p+i,cut-i);
        let b=ntsc_binder_size(p+j,n-j);
        if !a || !b {return 0;}
        i=i+a;
        j=j+b;
        pairs=pairs+1;
    }
    if i!=cut || j!=n {return 0;}
    return pairs;
}

// Return the supported mode only after syntax validation. No cache,
// credentials or selected suite are required to check an offer.
fn ntsc_offer(h) {
    if nts_extension(h,42) {return -1;} // no early_data
    let modes=nts_extension(h,45);
    let psk=nts_extension(h,41);
    if !modes {
        if psk {return -1;}
        return 0;
    }
    let mode=ntsc_mode_at(modes+4,ct13_u16(modes+2));
    if mode<0 {return -1;}
    if !psk {return mode>0;}
    let n=ct13_u16(psk+2);
    if psk+4+n!=nts_hello(h)+nts_hello_size(h) || !ntsc_vectors(psk+4,n) {return -1;}
    return mode>0;
}
fn nts_psk_valid(h) {return ntsc_offer(h)>=0;}
