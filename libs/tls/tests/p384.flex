// Public P-384 signatures and boundary cases. No private inputs.
import "../../crypto/p384.flex";
import "../../crypto/sha2.flex";

fn p384t_int(dst,s) {return crypto_unhex(s,96,dst,48)==48;}
fn p384t_pair(dst,x,y) {return p384t_int(dst,x) && p384t_int(dst+48,y);}
fn p384t_small(dst,v) {cr_fill(dst,0,48);store8(dst+47,v);}
fn p384t_order(dst) {
    return p384t_int(dst,"ffffffffffffffffffffffffffffffffffffffffffffffffc7634d81f4372ddf581a0db248b0a77aecec196accc52973");
}
fn p384t_generator(dst) {
    return p384t_pair(dst,
        "aa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab7",
        "3617de4a96262c6f5d9e98bf9292dc29f8f41dbd289a147ce9da3113b5f0b8c00a60b1ce1d7e819d7a431d7c90ea0e5f");
}

// RFC 6979 A.2.6. Both P-384/SHA-384 vectors have high s.
fn p384t_rfc(b) {
    let pub=b;let hash=b+96;let sig=b+144;let saved=b+240;
    if !p384t_pair(pub,
        "ec3a4e415b4e19a4568618029f427fa5da9a8bc4ae92e02e06aae5286b300c64def8f0ea9055866064a254515480bc13",
        "8015d9b72d7d57244ea8ef9ac0c621896708a59367f9dfb9f54ca84b3f1c9db1288b231c3ae0d4fe7344fd2533264720") ||
       !p384t_pair(sig,
        "94edbb92a5ecb8aad4736e56c691916b3f88140666ce9fa73d64c4ea95ad133c81a648152e44acf96e36dd1e80fabe46",
        "99ef4aeb15f178cea1fe40db2603138f130e740a19624526203b6351d0a3a94fa329c145786e679e7b82c71a38628ac8") ||
       !crypto_sha384("sample",6,hash) {return 1;}
    cr_copy(saved,b,240);
    if crypto_p384_validate(pub)!=1 || crypto_p384_verify(pub,hash,sig)!=1 || !crypto_equal(saved,b,240) {return 2;}
    if !crypto_sha384("test",4,hash) || crypto_p384_verify(pub,hash,sig) {return 3;}
    if !p384t_pair(sig,
        "8203b63d3c853e8d77227fb377bcf7b7b772e97892a80f36ab775d509d7a5feb0542a7f0812998da8f1dd3ca3cf023db",
        "ddd0760448d42d8a43af45af836fce4de8be06b485e9b61b827c2f13173923e06a739f040649a667bf3b828246baa5a5") ||
       crypto_p384_verify(pub,hash,sig)!=1 {return 4;}
    if !p384t_generator(pub) || !crypto_p384_validate(pub) || crypto_p384_verify(pub,hash,sig) {return 5;}
    return 0;
}

// NIST CAVP FIPS 186-4 SigGen.rsp, first P-384/SHA-384 case, low s.
// The digest is SHA-384 of the published 128-byte Msg.
fn p384t_cavp(pub,hash,sig) {
    return p384t_pair(pub,
        "c2b47944fb5de342d03285880177ca5f7d0f2fcad7678cce4229d6e1932fcac11bfc3c3e97d942a3c56bf34123013dbf",
        "37257906a8223866eda0743c519616a76a758ae58aee81c5fd35fbf3a855b7754a36d4a0672df95d6c44a81cf7620c2d") &&
        p384t_int(hash,"31a452d6164d904bb5724c878280231eae705c29ce9d4bc7d58e020e1085f17eebcc1a38f0ed0bf2b344d81fbd896825") &&
        p384t_pair(sig,
        "50835a9251bad008106177ef004b091a1e4235cd0da84fff54542b0ed755c1d6f251609d14ecf18f9e1ddfe69b946e32",
        "0475f3d30c6463b646e8d3bf2455830314611cbde404be518b14464fdb195fdcc92eb222e61f426a4a592c00a6a89721");
}
fn p384t_reject(b) {
    let pub=b;let hash=b+96;let sig=b+144;let tmp=b+240;
    if !p384t_cavp(pub,hash,sig) || crypto_p384_validate(pub)!=1 || crypto_p384_verify(pub,hash,sig)!=1 {return 10;}
    // Exercise every byte of the public inputs. Restore the reference
    // bytes after each check and confirm that the caller's inputs survive.
    cr_copy(tmp,b,240);
    let i=0;
    while i<240 {
        store8(b+i,load8(b+i)^1);
        if i<96 && crypto_p384_validate(pub) {return 11;}
        if crypto_p384_verify(pub,hash,sig) {return 12;}
        store8(b+i,load8(b+i)^1);
        i=i+1;
    }
    if !crypto_equal(b,tmp,240) {return 13;}
    i=0;
    while i<96 {
        cr_copy(tmp,sig,96);
        p384t_small(tmp+i,0);
        if crypto_p384_verify(pub,hash,tmp) {return 14;}
        if !p384t_order(tmp+i) || crypto_p384_verify(pub,hash,tmp) {return 15;}
        cr_fill(tmp+i,255,48);
        if crypto_p384_verify(pub,hash,tmp) {return 16;}
        i=i+48;
    }
    let end=0x7ffffffffffffff0;
    if crypto_p384_validate(0) || crypto_p384_validate(-1) || crypto_p384_validate(end) ||
       crypto_p384_verify(0,hash,sig) || crypto_p384_verify(pub,0,sig) || crypto_p384_verify(pub,hash,0) ||
       crypto_p384_verify(end,hash,sig) || crypto_p384_verify(pub,end,sig) || crypto_p384_verify(pub,hash,end) {return 17;}
    return 0;
}

// OpenSSL-checked boundary cases for field and subgroup order reduction.
fn p384t_points(b) {
    let pub=b;let hash=b+96;let sig=b+144;
    // This point has x=n+2. With z=0 and r=s=2 the sum is the point
    // itself. Both 0 and n as input digests give z=0 after reduction.
    if !p384t_pair(pub,
        "ffffffffffffffffffffffffffffffffffffffffffffffffc7634d81f4372ddf581a0db248b0a77aecec196accc52975",
        "98b248e2aa2e6b74c382b3a9db8b52ec8b9a069fa43839834605494060c35d0f782a95716dfa9755d908150fc118f5ba") {return 20;}
    p384t_small(hash,0);p384t_small(sig,2);p384t_small(sig+48,2);
    if !crypto_p384_verify(pub,hash,sig) || !p384t_order(hash) || !crypto_p384_verify(pub,hash,sig) {return 21;}
    // The same residues as the accepted signature are out of range when
    // encoded as n+2 in either half. Neither scalar may be reduced.
    cr_copy(sig,pub,48);
    if crypto_p384_verify(pub,hash,sig) {return 22;}
    p384t_small(sig,2);cr_copy(sig+48,pub,48);
    if crypto_p384_verify(pub,hash,sig) {return 23;}
    // (n-1)*G + G is infinity.
    if !p384t_generator(pub) {return 24;}
    store8(hash+47,0x72);p384t_small(sig,1);p384t_small(sig+48,1);
    if crypto_p384_verify(pub,hash,sig) {return 25;}
    // x=0 is legal. Its congruent representative x=p must be rejected.
    p384t_small(pub,0);
    if !p384t_int(pub+48,"3cf99ef04f51a5ea630ba3f9f960dd593a14c9be39fd2bd215d3b4b08aaaf86bbf927f2c46e52ab06fb742b8850e521e") ||
       !crypto_p384_validate(pub) {return 26;}
    if !p384t_int(pub,"fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffeffffffff0000000000000000ffffffff") ||
       crypto_p384_validate(pub) || crypto_p384_verify(pub,hash,sig) {return 27;}
    cr_copy(pub+48,pub,48);p384t_small(pub,1);
    if crypto_p384_validate(pub) {return 28;}
    cr_fill(pub,0,96);
    if crypto_p384_validate(pub) || crypto_p384_verify(pub,hash,sig) {return 29;}
    return 0;
}

// Read-only Linux pages with a guard on both sides. Place each of the
// three inputs at both the start and the end of its respective page.
fn p384t_pages() {
    let p=cr_alloc(28672);
    if !p {return 30;}
    let rc=0;
    if !p384t_cavp(p+4096,p+12288,p+20480) || !p384t_cavp(p+8192-96,p+16384-48,p+24576-96) {rc=31;}
    let i=0;
    while !rc && i<7 {
        if syscall(10,p+4096*i,4096,i&1,0,0,0) {rc=32;}
        i=i+1;
    }
    if !rc && (!crypto_p384_validate(p+4096) || !crypto_p384_verify(p+4096,p+12288,p+20480)) {rc=33;}
    if !rc && (!crypto_p384_validate(p+8192-96) || !crypto_p384_verify(p+8192-96,p+16384-48,p+24576-96)) {rc=34;}
    if syscall(10,p,28672,3,0,0,0) {return 35;}
    cr_free(p,28672);
    return rc;
}

// Checked native programs use separately bounded allocations in place
// of mprotect. Exercise each exact input size and the internal contexts.
fn p384t_objects() {
    let pub=cr_alloc(96);let hash=cr_alloc(48);let sig=cr_alloc(96);
    if !pub || !hash || !sig {return 36;}
    let ok=p384t_cavp(pub,hash,sig) && crypto_p384_validate(pub) && crypto_p384_verify(pub,hash,sig);
    cr_free(pub,96);cr_free(hash,48);cr_free(sig,96);
    if !ok {return 37;}
    return 0;
}
fn main(argc,argv) {
    if argc==2 {
        let arg=load64(argv+8);let n=0;
        while load8(arg+n) {n=n+1;}
        if n==17 && crypto_equal(arg,"--checked-objects",17) {return p384t_objects();}
    }
    if argc!=1 {return 38;}
    let p=cr_alloc(481);
    if !p {return 39;}
    let rc=p384t_rfc(p+1);
    if !rc {rc=p384t_points(p+1);}
    if !rc {rc=p384t_reject(p+1);}
    if !rc {rc=p384t_pages();}
    cr_free(p,481);
    return rc;
}
