// Offline FIPS 203 ML-KEM-768 checks. See ../mlkem.md for the NIST
// ACVP sources and the optional full-vector and OpenSSL comparisons.
import "../mlkem.flex";

fn mlkem_test_hex(actual,hex,tmp) {
    return crypto_unhex(hex,64,tmp,32)==32 && crypto_equal(actual,tmp,32);
}
fn mlkem_test_digest(data,size,hex,tmp) {
    return crypto_sha3_256(data,size,tmp) && mlkem_test_hex(tmp,hex,tmp+32);
}

// NIST ML-KEM-encapDecap-FIPS203 group 2 tcId 26, raw ek.
fn mlkem_test_public(ek) {
    if crypto_unhex("018a1fc1e2bd2c86099ca1558111661dfc88832419cbeb09e5353c0d210fe7b8460807938f694247b9ab59f3024108848586ad27e376fc4abca36a300463015b470e819abd6da451a00ca1a4ca85fdab1c348b0640c03f64225e475957e515c2091c4c7b7c0307662a734cc9c39a6dbf3085a7a671cbc45e4124560d4b9acef9",256,ek+0,128)!=128 {return 0;}
    if crypto_unhex("9bcbf4364fb59ef725bf7e68c41cc52ddf788ab70c08bcb8723442484bdb4ead3863a3ccc385c83d466aac1920a825c1208384059fac353516cd259cba5bb13f8052ca89c4c8cf032906442d623c3fad02112a176576dc0af3c2b0f52cb33d69178d09ceba52a641c87b21338c66f1b0f8c7a39ce46a4c33047f0a5d0f34b385",256,ek+128,128)!=128 {return 0;}
    if crypto_unhex("7461dc073e3b4c8e73e453c8e09f9c2b283d349e304c8d1f4a73b45026b8477e217a0ba28669410b913928ccdb03aefd0c8b4ae5c8c4165e1802c334d68f53f5bfd86aa1ef432e83b8ab34157a27e78237c81ba70c8ed21827fe2849c5271f443218b112b4fec66095b74a64cba9a9c07713fcc646025787182d03589e209a5e",256,ek+256,128)!=128 {return 0;}
    if crypto_unhex("b671833bea59f6493fa4643393e34579e88aed44c5bb77c9fd6b8f4e214227f825f8e22135530d94c19ec309509da094f9b3a9272117617132d0f16c7d78bb56145b3bd26be33ac68379a4ef81bf348bc6f4f9178c4a85411b5cebcc02de10c0db133b2b64c96154b4ce48bb77acb130f3005f90810e4a8c02ca81a9178a19d8",256,ek+384,128)!=128 {return 0;}
    if crypto_unhex("1cd3a120920088b18322962980a0c3767d49a5b29313e8c65875675774f5b34c2a2a03ac2ab11595eae43e1d2c3d5fc753da454cfbca3601aba7a130cff84a6ea82526fda8c2e267a39e054ce43167e3b7a90b6088646c786e0a3c0d4a4e0d24279ca857f0539ede0a2536acbd1fe25db105a174babb2f5b462ef05b4b61818d",256,ek+512,128)!=128 {return 0;}
    if crypto_unhex("b60d261a95737b0659c376d2589f787a1f5187cea0d44578192829ac8cb9089dd5d95e03388e86600294869a88b8583c49c3013a7a9012997aa31441409a64c611541c3e70b55d28fa83dd4b6d02ab3314724fb2b60b38f5cdb6f647ec067c80697b8bf1b7f0ab8753919d90b24966497d2e46b6952966cfbca43296ba4ed215",256,ek+640,128)!=128 {return 0;}
    if crypto_unhex("14f991aef705a39a02efe86d1dc547622c48176716565036ff54923758218ec0872fa0643382a3fe5392cb326b47bcc13d5a16956c93330b44f4345314b5c80adc00e3427ba3a62b39e5579781591f71925c7bbe246a0aae119b1865751feb27d280bd316013002496b9f7929869b308f76cc5590a96f54bb0dac28a323831a2",256,ek+768,128)!=128 {return 0;}
    if crypto_unhex("51b2e65da3415272e91bb03453b71275beec997318b08c327248208a9d7ba3d8e94d5f31c1f4f0476dc48ad5473fb6662243d71c9939926d6783f774bd7237188b0b585b4315fa209b2e78980ff8586372cb926a0ed97a018ad1c3e0820abbb05d97e6cf7f42b160d874e27037163a629d2b1e84851cee2793720113faf8b79f",256,ek+896,128)!=128 {return 0;}
    if crypto_unhex("a3abf232448b71cba6e931120bceaa1363fb678985a20802bc6fb5a2c846ba1c404cbe0a1b9da6c482b00a288df11d47c906aec63281b170e775bc7555a50f49c8cae3698bb372a447242ac22a836cc4519b7b53ba1ec02b583a4320f39a4ee2ac80da994e989c8c88891c22c720c2e700d8a43d859a1c302b58ba31a8c0e0ab",256,ek+1024,128)!=128 {return 0;}
    if crypto_unhex("cbbbb57626cb6aea0f9898c3d99d7754bdaea7c07b21f23b899db09539e4a021",64,ek+1152,32)!=32 {return 0;}
    return 1;
}

fn mlkem_test_vectors(w) {
    let seed=w+cr_mlkem_work_size();let dk=seed+64;let ek=dk+1152;
    let ct=dk+2400;let kr=ct+1088;let tmp=kr+64;
    // NIST ML-KEM-keyGen-FIPS203 group 2 tcId 26. Compare the SHA3-256
    // digests of the complete public key and expanded decapsulation key.
    if crypto_unhex("662f991d44c84d2580dd89393968ec2ddd33b905195c3596ec5293cd714f78cb",64,seed,32)!=32
        || crypto_unhex("c843f5583d31b7593c28859da3a127764d124352b6a7cc5b87d74ffc22894e05",64,seed+32,32)!=32
        || !cr_mlkem_keygen(seed,dk,w) {return 1;}
    if !mlkem_test_digest(ek,1184,"fc9cb40f71a8c3d42287012fa224bba234ce4ca619b72a9a5641e610ebb871e5",tmp)
        || !mlkem_test_digest(dk,2400,"9a9ad7b1d349aebd64272a4a9a7deca30d83b4be65ce0468f87295025bfb4def",tmp) {return 2;}
    // OpenSSL 4.1.1 encapsulation with the preceding public key and m=0.
    cr_fill(seed,0,32);
    if !cr_mlkem_encaps(ek,seed,ct,kr,w)
        || !mlkem_test_digest(ct,1088,"95110d72cd082f1c903d8802245c3f05a6ae491cf04af2de895216e4cfc66959",tmp)
        || !mlkem_test_hex(kr,"7b993656d15591851873292a13083bfcf3112938a4583c7d5942f3413978487d",tmp) {return 3;}
    if !crypto_mlkem768_decaps(dk,ct,tmp) || !crypto_equal(kr,tmp,32) {return 4;}
    // Independent SHAKE256(z || c) fixture after a last-byte change.
    store8(ct+1087,load8(ct+1087)^128);
    if !crypto_mlkem768_decaps(dk,ct,kr)
        || !mlkem_test_hex(kr,"43be5dd13b4f42916e6509c489dfaca567393b799758fe35351a687afa805f83",tmp) {return 5;}
    // NIST ML-KEM-encapDecap-FIPS203 group 2 tcId 26, a different ek.
    if !mlkem_test_public(ek)
        || crypto_unhex("e6fdbf2bfa64beeac0fc8b546bdf79004a222e0aa372258f1f403246603258de",64,seed,32)!=32
        || !cr_mlkem_encaps(ek,seed,ct,kr,w) {return 6;}
    if !mlkem_test_digest(ct,1088,"166f507dcae2a00d9b2efd45e2574a62246c909b361287ebaf4456c30e1c9311",tmp)
        || !mlkem_test_hex(kr,"35ef26ba6059871449db4367b76aac203869e75362f6e6af7864af6e0de22c88",tmp) {return 7;}
    return 0;
}

fn mlkem_test_quantize(d) {
    let step=1<<d;let i=0;
    while i<3329 {
        if cr_mlkem_compress(i,d)!=((step*i+1664)/3329)%step {return 0;}
        i=i+1;
    }
    i=0;
    while i<step {
        let x=cr_mlkem_decompress(i,d);
        if x!=(3329*i+step/2)/step || cr_mlkem_compress(x,d)!=i {return 0;}
        i=i+1;
    }
    return 1;
}

// Exhaust the whole 25-bit reduction domain against ordinary remainder.
// The variable-latency instruction belongs only to the reference test.
fn mlkem_test_arithmetic() {
    let i=0;
    while i<33554432 {
        if cr_mlkem_reduce(i)!=i%3329 {return 8;}
        i=i+1;
    }
    if !mlkem_test_quantize(1) || !mlkem_test_quantize(4) || !mlkem_test_quantize(10) {return 9;}
    return 0;
}

// Independent schoolbook product in Z_q[X]/(X^256+1), including wrap
// and sign. Check NTT inversion separately on one of the inputs.
fn mlkem_test_product(w) {
    let a=w+2048;let b=a+2048;let c=b+2048;
    let expected=c+2048;let saved=expected+2048;
    cr_mlkem_roots(w);
    cr_fill(c,0,4096);
    let i=0;
    while i<256 {
        store64(a+8*i,(3328+31*i+191*i*i)%3329);
        store64(b+8*i,(3328+71*i+177*i*i)%3329);
        i=i+1;
    }
    cr_copy(saved,a,2048);
    i=0;
    while i<256 {
        let j=0;
        while j<256 {
            let term=load64(a+8*i)*load64(b+8*j);
            if i+j>=256 {term= -term;}
            let slot=expected+8*((i+j)&255);
            store64(slot,load64(slot)+term);
            j=j+1;
        }
        i=i+1;
    }
    cr_mlkem_ntt(a,w);cr_mlkem_ntt(b,w);
    cr_mlkem_mac(c,a,b,w);
    cr_mlkem_inverse(a,w);cr_mlkem_inverse(c,w);
    if !crypto_equal(a,saved,2048) {return 10;}
    i=0;
    while i<256 {
        if load64(c+8*i)!=((load64(expected+8*i)%3329)+3329)%3329 {return 11;}
        i=i+1;
    }
    return 0;
}

fn mlkem_test_compare(w) {
    let a=w;let b=a+1088;let good=b+1088;let bad=good+32;let key=bad+32;
    cr_fill(a,71,2176);cr_fill(good,23,32);cr_fill(bad,98,32);
    if !cr_mlkem_select(key,good,bad,cr_mlkem_ciphertext_diff(a,b))
        || !crypto_equal(key,good,32) {return 12;}
    let i=0;
    while i<1088 {
        store8(b+i,71^128);
        cr_fill(key,42,32);
        if !cr_mlkem_select(key,good,bad,cr_mlkem_ciphertext_diff(a,b))
            || !crypto_equal(key,bad,32) {return 13;}
        store8(b+i,71);
        i=i+1;
    }
    return 0;
}

fn mlkem_test_api(w) {
    let ek=w+1;let dk=ek+1186;let ct=dk+2402;let key=ct+1090;let peer=key+34;
    let saved=w+5000;let expected=w+10000;
    cr_fill(w,165,4800);
    if !crypto_mlkem768_keypair(ek,dk) || !crypto_equal(ek,dk+1152,1184) {return 14;}
    if !crypto_mlkem768_encaps(ek,ct,key) || !crypto_mlkem768_decaps(dk,ct,peer)
        || !crypto_equal(key,peer,32) {return 15;}
    if load8(ek-1)!=165 || load8(ek+1184)!=165 || load8(dk-1)!=165 || load8(dk+2400)!=165
        || load8(ct-1)!=165 || load8(ct+1088)!=165 || load8(key-1)!=165 || load8(key+32)!=165
        || load8(peer-1)!=165 || load8(peer+32)!=165 {return 16;}
    cr_copy(saved,w,4800);
    // Reject invalid addresses and all pairwise overlaps before any write.
    let top=0x7ffffffffffffff0;
    if crypto_mlkem768_keypair(0,dk) || crypto_mlkem768_keypair(ek,top)
        || crypto_mlkem768_keypair(ek,ek+1183) || crypto_mlkem768_keypair(dk+2399,dk) {return 17;}
    if crypto_mlkem768_encaps(0,ct,key) || crypto_mlkem768_encaps(ek,0,key)
        || crypto_mlkem768_encaps(ek,ct,top) || crypto_mlkem768_encaps(ek,ek+1183,key)
        || crypto_mlkem768_encaps(ek,ct,ek) || crypto_mlkem768_encaps(ek,ct,ct+1087) {return 18;}
    if crypto_mlkem768_decaps(top,ct,key) || crypto_mlkem768_decaps(dk,0,key)
        || crypto_mlkem768_decaps(dk,ct,0) || crypto_mlkem768_decaps(dk,dk+2399,key)
        || crypto_mlkem768_decaps(dk,ct,dk) || crypto_mlkem768_decaps(dk,ct,ct+1087) {return 19;}
    if !crypto_equal(w,saved,4800) {return 20;}
    // Noncanonical coefficients at the first and last positions.
    cr_mlkem_store_pair(ek,3329,0);
    if crypto_mlkem768_encaps(ek,ct,key) {return 21;}
    cr_mlkem_store_pair(ek,3328,3328);
    if !cr_mlkem_canonical(ek) {return 22;}
    cr_mlkem_store_pair(ek+1149,3328,4095);
    if crypto_mlkem768_encaps(ek,ct,key) {return 23;}
    cr_copy(ek,dk+1152,1184);
    store8(dk+2367,load8(dk+2367)^1);
    if crypto_mlkem768_decaps(dk,ct,peer) {return 24;}
    store8(dk+2367,load8(dk+2367)^1);
    cr_mlkem_store_pair(dk+1149,0,3329);
    if crypto_mlkem768_decaps(dk,ct,peer) {return 25;}
    cr_copy(dk,saved+(dk-w),2400);
    cr_mlkem_store_pair(dk+1152,3329,0);
    if !crypto_sha3_256(dk+1152,1184,dk+2336) || crypto_mlkem768_decaps(dk,ct,peer) {return 26;}
    cr_copy(dk,saved+(dk-w),2400);
    if !crypto_equal(w,saved,4800) {return 27;}
    // With an altered ciphertext the public call still succeeds, and
    // changing z changes exactly the fallback key.
    store8(ct,load8(ct)^1);
    let i=0;
    while i<2 {
        cr_copy(expected,dk+2368,32);cr_copy(expected+32,ct,1088);
        if !crypto_shake256(expected,1120,expected+1120,32)
            || !crypto_mlkem768_decaps(dk,ct,peer) || !crypto_equal(peer,expected+1120,32)
            || crypto_equal(peer,key,32) {return 28;}
        store8(dk+2368,load8(dk+2368)^1);
        i=i+1;
    }
    // A second use of the public APIs must draw new randomness.
    if !crypto_mlkem768_encaps(ek,ct,peer) || crypto_equal(peer,key,32) {return 29;}
    if !crypto_mlkem768_keypair(ek,dk) || crypto_equal(ek,saved+1,1184) {return 30;}
    return 0;
}
fn mlkem_test_exchange(ek,dk,ct,ss,peer) {
    return crypto_mlkem768_keypair(ek,dk) && crypto_mlkem768_encaps(ek,ct,ss)
        && crypto_mlkem768_decaps(dk,ct,peer) && crypto_equal(ss,peer,32);
}

// Each buffer occupies a separate page between two inaccessible pages.
// Put the first byte against the lower guard, then the last against the upper.
fn mlkem_test_pages() {
    let p=cr_alloc(45056);
    if !p {return 31;}
    let rc=0;let i=0;
    while i<6 && !rc {
        if syscall(10,p+8192*i,4096,0,0,0,0)!=0 {rc=32;}
        i=i+1;
    }
    if !rc && !mlkem_test_exchange(p+4096,p+12288,p+20480,p+28672,p+36864) {rc=33;}
    if !rc && !mlkem_test_exchange(p+8192-1184,p+16384-2400,p+24576-1088,p+32768-32,p+40960-32) {rc=34;}
    if syscall(10,p,45056,3,0,0,0)!=0 {return 35;}
    cr_free(p,45056);
    return rc;
}

fn mlkem_test_unchanged(p,n,byte) {
    let i=0;
    while i<n {
        if load8(p+i)!=byte {return 0;}
        i=i+1;
    }
    return 1;
}

// Checked native programs cannot set guard pages. Use exact allocations.
// Denying getrandom must leave both outputs unchanged in each public API
// that requires fresh entropy. A key full of 0x44 is canonical.
fn mlkem_test_objects(random) {
    let ek=cr_alloc(1184);let dk=cr_alloc(2400);let ct=cr_alloc(1088);
    let ss=cr_alloc(32);let peer=cr_alloc(32);
    if !ek || !dk || !ct || !ss || !peer {return 36;}
    let rc=0;
    if random {
        if !mlkem_test_exchange(ek,dk,ct,ss,peer) {rc=37;}
    } else {
        cr_fill(ek,68,1184);cr_fill(dk,77,2400);cr_fill(ct,90,1088);cr_fill(ss,120,32);
        if crypto_mlkem768_keypair(ek,dk) || !mlkem_test_unchanged(ek,1184,68)
            || !mlkem_test_unchanged(dk,2400,77) {rc=38;}
        if !cr_mlkem_canonical(ek) || crypto_mlkem768_encaps(ek,ct,ss)
            || !mlkem_test_unchanged(ct,1088,90) || !mlkem_test_unchanged(ss,32,120) {rc=39;}
    }
    cr_free(ek,1184);cr_free(dk,2400);cr_free(ct,1088);cr_free(ss,32);cr_free(peer,32);
    return rc;
}

fn main(argc,argv) {
    let size=cr_mlkem_work_size()+4096;
    let w=cr_alloc(size);
    if !w {return 90;}
    let rc=mlkem_test_vectors(w+1);
    if !rc && argc==1 {
        rc=mlkem_test_arithmetic();
        if !rc {rc=mlkem_test_product(w+1);}
        if !rc {rc=mlkem_test_compare(w+1);}
        if !rc {rc=mlkem_test_api(w);}
        if !rc {rc=mlkem_test_pages();}
    } else if !rc && argc==2 {
        let arg=load64(argv+8);let n=0;
        while load8(arg+n) {n=n+1;}
        if n==17 && crypto_equal(arg,"--checked-objects",17) {rc=mlkem_test_objects(1);}
        else if n==15 && crypto_equal(arg,"--denied-random",15) {rc=mlkem_test_objects(0);}
        else {rc=91;}
    } else if !rc {rc=91;}
    cr_free(w,size);
    return rc;
}
