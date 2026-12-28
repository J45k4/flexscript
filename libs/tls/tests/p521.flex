// Public P-521 signatures, fixed-width encoding and allocation bounds.
import "../../crypto/p521.flex";
import "../../crypto/sha2.flex";

fn p521t_int(dst,s) {return crypto_unhex(s,132,dst,66)==66;}
fn p521t_pair(dst,x,y) {return p521t_int(dst,x) && p521t_int(dst+66,y);}
fn p521t_small(dst,v) {cr_fill(dst,0,66);store8(dst+65,v);}
fn p521t_order(dst) {
    return p521t_int(dst,"01fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffa51868783bf2f966b7fcc0148f709a5d03bb5c9b8899c47aebb6fb71e91386409");
}

// RFC 6979 A.2.7. Exercise both SHA-512 messages and the caller's
// left-zero-padding convention for SHA-256 and SHA-384.
fn p521t_rfc(b) {
    let pub=b;let hash=b+132;let sig=b+196;let saved=b+328;
    if !p521t_pair(pub,
        "01894550d0785932e00eaa23b694f213f8c3121f86dc97a04e5a7167db4e5bcd371123d46e45db6b5d5370a7f20fb633155d38ffa16d2bd761dcac474b9a2f5023a4",
        "00493101c962cd4d2fddf782285e64584139c2f91b47f87ff82354d6630f746a28a0db25741b5b34a828008b22acc23f924faafbd4d33f81ea66956dfeaa2bfdfcf5") ||
       !p521t_pair(sig,
        "00c328fafcbd79dd77850370c46325d987cb525569fb63c5d3bc53950e6d4c5f174e25a1ee9017b5d450606add152b534931d7d4e8455cc91f9b15bf05ec36e377fa",
        "00617cce7cf5064806c467f678d3b4080d6f1cc50af26ca209417308281b68af282623eaa63e5b5c0723d8b8c37ff0777b1a20f8ccb1dccc43997f1ee0e44da4a67a") ||
       !crypto_sha512("sample",6,hash) {return 1;}
    cr_copy(saved,b,328);
    if crypto_p521_validate(pub)!=1 || crypto_p521_verify(pub,hash,sig)!=1 || !crypto_equal(saved,b,328) {return 2;}
    if !crypto_sha512("test",4,hash) || crypto_p521_verify(pub,hash,sig) {return 3;}
    if !p521t_pair(sig,
        "013e99020abf5cee7525d16b69b229652ab6bdf2affcaef38773b4b7d08725f10cdb93482fdcc54edcee91eca4166b2a7c6265ef0ce2bd7051b7cef945babd47ee6d",
        "01fbd0013c674aa79cb39849527916ce301c66ea7ce8b80682786ad60f98f7e78a19ca69eff5c57400e3b3a0ad66ce0978214d13baf4e9ac60752f7b155e2de4dce3") ||
       crypto_p521_verify(pub,hash,sig)!=1 {return 4;}
    cr_fill(hash,0,32);
    if !crypto_sha256("sample",6,hash+32) || !p521t_pair(sig,
        "01511bb4d675114fe266fc4372b87682baecc01d3cc62cf2303c92b3526012659d16876e25c7c1e57648f23b73564d67f61c6f14d527d54972810421e7d87589e1a7",
        "004a171143a83163d6df460aaf61522695f207a58b95c0644d87e52aa1a347916e4f7a72930b1bc06dbe22ce3f58264afd23704cbb63b29b931f7de6c9d949a7ecfc") ||
       crypto_p521_verify(pub,hash,sig)!=1 {return 5;}
    if !crypto_sha384("sample",6,hash+16) || !p521t_pair(sig,
        "01ea842a0e17d2de4f92c15315c63ddf72685c18195c2bb95e572b9c5136ca4b4b576ad712a52be9730627d16054ba40cc0b8d3ff035b12ae75168397f5d50c67451",
        "01f21a3cee066e1961025fb048bd5fe2b7924d0cd797babe0a83b66f1e35eeaf5fde143fa85dc394a7dee766523393784484bdf3e00114a1c857cde1aa203db65d61") ||
       crypto_p521_verify(pub,hash,sig)!=1 {return 6;}
    return 0;
}

// NIST CAVP FIPS 186-4 SigGen.rsp, first P-521/SHA-512 case.
// The digest is SHA-512 of the published 128-byte Msg.
fn p521t_cavp(pub,hash,sig) {
    return p521t_pair(pub,
        "0061387fd6b95914e885f912edfbb5fb274655027f216c4091ca83e19336740fd81aedfe047f51b42bdf68161121013e0d55b117a14e4303f926c8debb77a7fdaad1",
        "00e7d0c75c38626e895ca21526b9f9fdf84dcecb93f2b233390550d2b1463b7ee3f58df7346435ff0434199583c97c665a97f12f706f2357da4b40288def888e59e6") &&
        crypto_unhex("65f83408092261bda599389df03382c5be01a81fe00a36f3f4bb6541263f801627c440e50809712b0cace7c217e6e5051af81de9bfec3204dcd63c4f9a741047",128,hash,64)==64 &&
        p521t_pair(sig,
        "004de826ea704ad10bc0f7538af8a3843f284f55c8b946af9235af5af74f2b76e099e4bc72fd79d28a380f8d4b4c919ac290d248c37983ba05aea42e2dd79fdd33e8",
        "0087488c859a96fea266ea13bf6d114c429b163be97a57559086edb64aed4a18594b46fb9efc7fd25d8b2de8f09ca0587f54bd287299f47b2ff124aac566e8ee3b43");
}

fn p521t_reject(b) {
    let pub=b;let hash=b+132;let sig=b+196;let tmp=b+328;
    if !p521t_cavp(pub,hash,sig) || crypto_p521_validate(pub)!=1 || crypto_p521_verify(pub,hash,sig)!=1 {return 10;}
    cr_copy(tmp,b,328);
    // The read-only inputs may overlap, including a digest that begins
    // inside one of the larger buffers. None of these signatures match.
    if crypto_p521_verify(pub,pub,pub) || crypto_p521_verify(pub,pub+1,sig) ||
       crypto_p521_verify(pub,sig+2,sig) || !crypto_equal(b,tmp,328) {return 7;}
    let i=0;
    while i<328 {
        store8(b+i,load8(b+i)^1);
        if i<132 && crypto_p521_validate(pub) {return 11;}
        if crypto_p521_verify(pub,hash,sig) {return 12;}
        store8(b+i,load8(b+i)^1);
        i=i+1;
    }
    if !crypto_equal(b,tmp,328) {return 13;}
    // Each unused wire bit must be rejected, even when masking it off
    // would recover an otherwise valid point or signature.
    i=0;
    while i<132 {
        let bit=2;
        while bit<=128 {
            store8(pub+i,load8(pub+i)^bit);
            if crypto_p521_validate(pub) || crypto_p521_verify(pub,hash,sig) {return 14;}
            store8(pub+i,load8(pub+i)^bit);
            store8(sig+i,load8(sig+i)^bit);
            if crypto_p521_verify(pub,hash,sig) {return 15;}
            store8(sig+i,load8(sig+i)^bit);
            bit=bit*2;
        }
        cr_copy(tmp,sig,132);
        p521t_small(tmp+i,0);
        if crypto_p521_verify(pub,hash,tmp) {return 16;}
        if !p521t_order(tmp+i) || crypto_p521_verify(pub,hash,tmp) {return 17;}
        cr_fill(tmp+i,255,66);
        if crypto_p521_verify(pub,hash,tmp) {return 18;}
        i=i+66;
    }
    let end=0x7ffffffffffffff0;
    if crypto_p521_validate(0) || crypto_p521_validate(-1) || crypto_p521_validate(end) ||
       crypto_p521_verify(0,hash,sig) || crypto_p521_verify(pub,0,sig) || crypto_p521_verify(pub,hash,0) ||
       crypto_p521_verify(end,hash,sig) || crypto_p521_verify(pub,end,sig) || crypto_p521_verify(pub,hash,end) {return 19;}
    return 0;
}

// Offline OpenSSL-checked cases for the two different moduli.
fn p521t_points(b) {
    let pub=b;let hash=b+132;let sig=b+196;
    // With x=n+1, z=0 and r=s=1 the sum is the point itself and x mod n=1.
    if !p521t_pair(pub,
        "01fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffa51868783bf2f966b7fcc0148f709a5d03bb5c9b8899c47aebb6fb71e9138640a",
        "00a3fdf71a87029f50ae7208efce0410ed3129c20f5140ad2b59814b9f086f80b1888b712a205bb0b6fca452fa2f82ee6351e17aa37568dc150079d557690451d572") {return 20;}
    cr_fill(hash,0,64);p521t_small(sig,1);p521t_small(sig+66,1);
    if crypto_p521_verify(pub,hash,sig)!=1 {return 21;}
    // Reject n+1 in either scalar even though the residue is 1.
    cr_copy(sig,pub,66);
    if crypto_p521_verify(pub,hash,sig) {return 22;}
    p521t_small(sig,1);cr_copy(sig+66,pub,66);
    if crypto_p521_verify(pub,hash,sig) {return 23;}
    // With Q=G, z=1, r=n-1 and s=1 the verification sum is infinity.
    if !p521t_pair(pub,
        "00c6858e06b70404e9cd9e3ecb662395b4429c648139053fb521f828af606b4d3dbaa14b5e77efe75928fe1dc127a2ffa8de3348b3c1856a429bf97e7e31c2e5bd66",
        "011839296a789a3bc0045c8a5fb42c7d1bd998f54449579b446817afbd17273e662c97ee72995ef42640c550b9013fad0761353c7086a272c24088be94769fd16650") ||
       !crypto_p521_validate(pub) || !p521t_order(sig) {return 24;}
    store8(hash+63,1);store8(sig+65,8);p521t_small(sig+66,1);
    if crypto_p521_verify(pub,hash,sig) {return 25;}
    // x=0 is legal. The congruent representative x=p must be rejected.
    p521t_small(pub,0);
    if !p521t_int(pub+66,"012df13601594a883ef2d935e44bb90bf4d6619b74e52af7552f97769011c0719eb439cfab2a88d40fe59a2bed1f43557169a2d0a2ccd280c607b92bbf51ffe0b078") ||
       !crypto_p521_validate(pub) {return 26;}
    cr_fill(pub,255,66);store8(pub,1);
    if crypto_p521_validate(pub) || crypto_p521_verify(pub,hash,sig) {return 27;}
    // The same point with x=0 and the equivalent y+p is noncanonical.
    p521t_small(pub,0);
    if !p521t_int(pub+66,"032df13601594a883ef2d935e44bb90bf4d6619b74e52af7552f97769011c0719eb439cfab2a88d40fe59a2bed1f43557169a2d0a2ccd280c607b92bbf51ffe0b077") ||
       crypto_p521_validate(pub) || crypto_p521_verify(pub,hash,sig) {return 28;}
    cr_fill(pub+66,255,66);store8(pub+66,1);p521t_small(pub,1);
    if crypto_p521_validate(pub) {return 8;}
    cr_fill(pub,0,132);
    if crypto_p521_validate(pub) || crypto_p521_verify(pub,hash,sig) {return 29;}
    return 0;
}

// Read-only Linux pages with a guard on both sides. Place each of the
// three inputs at both the start and the end of its respective page.
fn p521t_pages() {
    let p=cr_alloc(28672);
    if !p {return 30;}
    let rc=0;
    if !p521t_cavp(p+4096,p+12288,p+20480) || !p521t_cavp(p+8192-132,p+16384-64,p+24576-132) {rc=31;}
    let i=0;
    while !rc && i<7 {
        if syscall(10,p+4096*i,4096,i&1,0,0,0) {rc=32;}
        i=i+1;
    }
    if !rc && (!crypto_p521_validate(p+4096) || !crypto_p521_verify(p+4096,p+12288,p+20480)) {rc=33;}
    if !rc && (!crypto_p521_validate(p+8192-132) || !crypto_p521_verify(p+8192-132,p+16384-64,p+24576-132)) {rc=34;}
    if syscall(10,p,28672,3,0,0,0) {return 35;}
    cr_free(p,28672);
    return rc;
}

// Checked native programs use separately bounded allocations in place
// of mprotect. Exercise each exact input size and the internal contexts.
fn p521t_objects() {
    let pub=cr_alloc(132);let hash=cr_alloc(64);let sig=cr_alloc(132);
    if !pub || !hash || !sig {return 36;}
    let ok=p521t_cavp(pub,hash,sig) && crypto_p521_validate(pub) && crypto_p521_verify(pub,hash,sig);
    store8(hash+63,load8(hash+63)^1);
    ok=ok && !crypto_p521_verify(pub,hash,sig);
    store8(hash+63,load8(hash+63)^1);
    store8(sig+66,2);
    ok=ok && !crypto_p521_verify(pub,hash,sig);
    store8(pub+66,2);
    ok=ok && !crypto_p521_validate(pub);
    cr_free(pub,132);cr_free(hash,64);cr_free(sig,132);
    if !ok {return 37;}
    return 0;
}
fn main(argc,argv) {
    if argc==2 {
        let arg=load64(argv+8);let n=0;
        while load8(arg+n) {n=n+1;}
        if n==17 && crypto_equal(arg,"--checked-objects",17) {return p521t_objects();}
    }
    if argc!=1 {return 38;}
    let p=cr_alloc(657);
    if !p {return 39;}
    let rc=p521t_rfc(p+1);
    if !rc {rc=p521t_points(p+1);}
    if !rc {rc=p521t_reject(p+1);}
    if !rc {rc=p521t_pages();}
    cr_free(p,657);
    return rc;
}
