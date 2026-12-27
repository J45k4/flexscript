// Independent reference fixtures, checked with Python cryptography
// (OpenSSL 4.1.1) and libsodium 1.0.22. The SHA-512 digests below summarize
// concatenated raw outputs, in case order, for each operation separately.
// No external provider is needed when running this test.
import "../curve25519.flex";

fn cd_length(i) {
    if i<2 {return i;}
    if i<5 {return 47+i-2;}
    if i<8 {return 79+i-5;}
    if i<11 {return 111+i-8;}
    if i<14 {return 127+i-11;}
    if i<16 {return 255+i-14;}
    return 257*(i-15);
}

fn cd_digest(out,p,n,expected) {
    return crypto_unhex(expected,128,out+64,64)==64
        && crypto_sha512(p,n,out) && crypto_equal(out,out+64,64);
}

// Stress the field multiplier all the way to its signed limb bounds.
// Reference: represent each input by sum(d[j] << ceil(25.5*j)), then
// multiply modulo 2^255-19 and emit 32 little-endian bytes.
fn cd_limbs(p,inbytes,i,second) {
    let j=0;
    while j<10 {
        let w=cr_load32le(inbytes+3*j);
        let d=(w&0x7ffffff)*(1-2*((w>>27)&1));
        if i==0 {d=0x7ffffff;}
        if i==1 {d=0x7ffffff*(1-2*second);}
        store64(p+8*j,d);
        j=j+1;
    }
    return 0;
}

fn cd_cases(w) {
    let seed=w;let peer=w+32;let l=w+64;let t=w+96;
    let msg=w+256;let edpub=msg+4112;let sig=edpub+1024;
    let xpub=sig+2048;let shared=xpub+1024;
    let scalar=shared+1024;let field=scalar+2048;
    c25519_order(l);
    let i=0;
    while i<32 {
        // The same 32 raw bytes serve as Ed25519 seed and X25519 secret.
        // Peer bytes are arbitrary u coordinates, including high-bit inputs.
        let j=0;
        while j<32 {
            store8(seed+j,29*i+17*j+j*j);
            store8(peer+j,193*i+47*j+11*j*j);
            j=j+1;
        }
        let n=cd_length(i);
        j=0;
        while j<n {
            store8(msg+j,31*i+157*j+13*(j>>8));
            j=j+1;
        }
        let a=edpub+32*i;let s=sig+64*i;
        if !crypto_ed25519_public(seed,a) || !crypto_ed25519_validate(a) {return 1;}
        if !crypto_ed25519_sign(seed,msg,n,s) || !crypto_ed25519_verify(a,msg,n,s) {return 2;}
        if !crypto_x25519_public(seed,xpub+32*i) || !crypto_x25519(seed,peer,shared+32*i) {return 3;}
        // Python integer reference, x=LE(seed), y=LE(peer): emit
        // (x+2^256*y) mod L and (x+x*y) mod L, each as 32 LE bytes.
        c25519_sc_reduce(scalar+64*i,seed,l,t);
        c25519_sc_muladd(scalar+64*i+32,seed,peer,seed,l,t);
        cd_limbs(t,seed,i,0);cd_limbs(t+80,peer,i,1);
        c25519_mul(t,t,t+80);
        c25519_pack(field+32*i,t);
        i=i+1;
    }
    if !cd_digest(t,edpub,1024,"65e7f7b88a07a4be03771687321194317867f7ff94368036c8b9e3673ecc625dd9161482303bd4b1ed11502413dc39c2ad028e65abe5bdc0e053960e6d8941da") {return 10;}
    if !cd_digest(t,sig,2048,"919d073d1710bb85ae218b50ded8826b7dc10ec9876388c7f8817c6afa526211da66f6f5d3677f9aa1783d6ec9f5de3735215a509de483cd138323de38eb9b38") {return 11;}
    if !cd_digest(t,xpub,1024,"2f57841966c2fec29f0589fb2dea747cb96f3c21d2e559f8a53ba134491430e0dabf5937f8f2c1a9dffd897669f76307ca2d1d4fd06cb165b5bd375947c19c48") {return 12;}
    if !cd_digest(t,shared,1024,"7f2784ded01b33c17566b7781b582320181756b37c1abff7f36f218e6f67347daa9d607b5345368565fe750009302527719c9e91e698b1662cc7b59eded59095") {return 13;}
    if !cd_digest(t,scalar,2048,"3e59a4cf1dd33905cb9cf4eed22606bedc98cb0097e82aeaa5a215c308366c3ae7dd68ef2503075c790885657ad2522580e28948da3caa8b15d95967ba24c92c") {return 14;}
    if !cd_digest(t,field,1024,"648241101d60076b234a20d544dc50151e592f5116a6fc8c929f8e6718ed1e530f3e1e68eb1066f119e0e75f3f0b019959fc617e5ce3dc669e8a170be4052f7b") {return 15;}
    return 0;
}

fn main() {
    let w=cr_alloc(12560);
    if !w {return 90;}
    let rc=cd_cases(w);
    cr_free(w,12560);
    return rc;
}
