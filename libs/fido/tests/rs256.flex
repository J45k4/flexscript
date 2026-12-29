// Existing SHA-256 signatures over DER TBSCertificate bytes, checked
// independently with Python cryptography. Only public values are needed.
import "../rs256.flex";

fn frt_int(dst,a,b,c,d) {
    return crypto_unhex(a,128,dst,64)==64 && crypto_unhex(b,128,dst+64,64)==64 &&
        crypto_unhex(c,128,dst+128,64)==64 && crypto_unhex(d,128,dst+192,64)==64;
}

// Amazon Root CA 1. Certificate SHA-256 fingerprint
// 8ecde6884f3d87b1125ba31ac3fcb13d7016de7f57cc904fe1cb97c6ae98196e
fn frt_amazon(n,digest,sig) {
    return frt_int(n,
        "b2788071ca78d5e371af478050747d6ed8d78876f49968f7582160f97484012fac022d86d3a0437a4eb2a4d036ba01be8ddb48c80717364cf4ee8823c73eeb37",
        "f5b519f84968b0ded7b976381d619ea4fe8236a5e54a56e445e1f9fdb416fa74da9c9b35392ffab02050066c7ad080b2a6f9afec47198f503807dca2873958f8",
        "bad5a9f948673096ee94785e6f89a351c0308666a14566ba54eba3c391f948dcffd1e8302d7d2d747035d78824f79ec4596ebb738717f2324628b843fab71daa",
        "cab4f29f240e2d4bf7715c5e69ffea9502cb388aae50386fdbfb2d621bc5c71e54e177e067c80f9c8723d63f40207f2080c4804c3e3b24268e04ae6c9ac8aa0d") &&
        crypto_unhex("6fc4b8ac3d2b52c08baf56255e43d22c762962e4facab01ace16d48ec008be0a",64,digest,32)==32 &&
        frt_int(sig,
        "98f2375a4190a11ac57651282036230eaee628bbaaf894ae48a4307f1bfc248d4bb4c8a197f6b6f17a70c85393cc0828e39825cf23a4f9de21d37c8509ad4e9a",
        "753ac20b6a897876444718656c8d418e3b7f9acbf4b5a750d7052c37e8034bade961a0026ef5f2f0c5b2ed5bb7dcfa945c779e13a57f52ad95f2f8933bde8b5c",
        "5bca5a525b60af14f74befa3fb9f40956d3154fc42d3c7461f23add90f48709ad9757871d1724334756e5759c2025c266029cf2319168e8843a5d4e4cb08fb23",
        "1143e843297262a1a95d5e08d490aeb8d8ce14c2d055f286f6c49343776661c0b9e841d7977860036e4a72aea5d17dba109e866c1b8ab95933f8ebc490bef1b9");
}

// Starfield Root Certificate Authority - G2. Certificate SHA-256 fingerprint
// 2ce1cb0bf9d2f9e102993fbe215152c3b2dd0cabde1c68e5319b839154dbb7f5
fn frt_starfield(n,digest,sig) {
    return frt_int(n,
        "bdedc103fcf68ffc02b16f5b9f48d99d79e2a2b703615618c347b6d7ca3d352e8943f7a1699bde8a1afd13209cb44977322956fdb9ec8cdd22fa72dc276197ee",
        "f65a84ec6e19b9892cdc845bd574fb6b5fc589a51052894655f4b8751ce67fe454ae4bf85572570219f8177159eb1e280774c59d48be6cb4f4a4b0f364377992",
        "c0ec465e7fe16d534c62afcd1f0b63bb3a9dfbfc7900986174cf26824063f3b2726a190d99cad40e75cc37fb8b89c159f1627f5fb35f6530f8a7b74d765a1e76",
        "5e34c0e89656998ab3f07fa4cdbddc32317c91cfe05f11f86baa495cd19994d1a2e3635b0976b55662e14b741d96d426d4080459d0980e0ee6defcc3ec1f90f1") &&
        crypto_unhex("71b437f087f3700ffd4e2fa46f42b6b810d7bf19adfedf951c023edd65b50b05",64,digest,32)==32 &&
        frt_int(sig,
        "1159fa254f036f94993b9a1f828539d47605945ee128936d625d09c2a0a8d4b07538f1346a9de49f8a862651e62cd1c62d6e95204a9201ecb88a677b31e2672e",
        "8c9503262e439d4a31f60eb50cbbb7e2377f22ba00a30e7b52fb6bbb3bc4d379514ecd90f4670719c83c467a0d017dc558e76de68530179a24c410e004f7e0f2",
        "7fd4aa0aff421d37ed94e5645912207738d3323e3881759673fa688fb1cbce1fc5ecfa9c7ecf7eb1f1072db6fcbfcaa4bfd097054abcea18280290bd54780921",
        "71d3d17d1dd916b0a9613dd00a0022fcc77bcb0964450b3b4081f77d7c32f598ca588e7d2aee90597364f936745e25a1f566052e7f3915a92afb508b8e8569f4");
}

// Exercise the entire fixed-length comparison, including the separator,
// every DER byte, and both ends of the digest.
fn frt_encoding(em,digest) {
    store8(em,0);store8(em+1,1);
    cr_fill(em+2,255,202);
    if crypto_unhex("003031300d060960864801650304020105000420",40,em+204,20)!=20 {return 1;}
    cr_copy(em+224,digest,32);
    if !frs256_encoded(em,digest) {return 2;}
    let i=0;
    while i<256 {
        let v=load8(em+i);
        store8(em+i,v^1);
        if frs256_encoded(em,digest) {return 3;}
        store8(em+i,v);
        i=i+1;
    }
    return 0;
}

fn frt_cases(b) {
    let n=b;let digest=b+256;let sig=b+288;let tmp=b+544;
    if !frt_amazon(n,digest,sig) || !fido_rs256_valid(n) {return 4;}
    cr_copy(tmp,b,544);
    if fido_rs256_verify(n,digest,sig)!=1 || !crypto_equal(tmp,b,544) {return 5;}
    let code=frt_encoding(tmp,digest);
    if code {return code;}
    let end=0x7ffffffffffffff0;
    if fido_rs256_valid(0) || fido_rs256_valid(-1) || fido_rs256_valid(end) ||
        fido_rs256_verify(0,digest,sig) || fido_rs256_verify(n,0,sig) || fido_rs256_verify(n,digest,0) ||
        fido_rs256_verify(end,digest,sig) || fido_rs256_verify(n,end,sig) || fido_rs256_verify(n,digest,end) {return 6;}
    cr_copy(tmp,n,256);
    store8(tmp,127);
    if fido_rs256_valid(tmp) || fido_rs256_verify(tmp,digest,sig) {return 7;}
    cr_copy(tmp,n,256);
    store8(tmp+255,load8(n+255)&254);
    if fido_rs256_valid(tmp) || fido_rs256_verify(tmp,digest,sig) {return 8;}
    let i=0;
    while i<32 {
        cr_copy(tmp,digest,32);
        store8(tmp+i,load8(tmp+i)^1);
        if fido_rs256_verify(n,tmp,sig) {return 9;}
        i=i+1;
    }
    i=0;
    while i<256 {
        cr_copy(tmp,sig,256);
        store8(tmp+i,load8(tmp+i)^1);
        if fido_rs256_verify(n,digest,tmp) {return 10;}
        i=i+1;
    }
    cr_fill(tmp,0,256);
    if fido_rs256_verify(n,digest,tmp) {return 11;}
    store8(tmp+255,1);
    if fido_rs256_verify(n,digest,tmp) || fido_rs256_verify(n,digest,n) {return 12;}
    cr_fill(tmp,255,256);
    if fido_rs256_verify(n,digest,tmp) {return 13;}
    cr_copy(tmp,n,256);
    if !frt_starfield(n,digest,sig) || fido_rs256_verify(n,digest,sig)!=1 ||
        fido_rs256_verify(tmp,digest,sig) {return 14;}
    // For this fixture s+n fits the wire size. It has the same residue
    // as s, but RSAVP1 must reject it before exponentiation.
    let carry=0;
    i=256;
    while i>0 {
        i=i-1;
        let v=load8(sig+i)+load8(n+i)+carry;
        store8(tmp+i,v);
        carry=v>>8;
    }
    if carry || fido_rs256_verify(n,digest,tmp) {return 15;}
    return 0;
}

// Exercise each odd 16-bit suffix with both extremes of the high half.
fn frt_factors() {
    let low=1;
    while low<65536 {
        let high=0xffff0000|low;
        if ((low*frs256_factor(low))&0xffffffff)!=0xffffffff ||
            ((high*frs256_factor(high))&0xffffffff)!=0xffffffff {return 24;}
        low=low+2;
    }
    return 0;
}

// Each read-only input ends at a guard page on native Linux x86-64.
fn frt_pages() {
    let p=cr_alloc(24576);
    if !p {return 16;}
    let n=p+4096-256;let digest=p+12288-32;let sig=p+20480-256;
    if !frt_amazon(n,digest,sig) {return 17;}
    let i=0;
    while i<24576 {
        if syscall(10,p+i,4096,1,0,0,0) || syscall(10,p+i+4096,4096,0,0,0,0) {return 18;}
        i=i+8192;
    }
    let ok=fido_rs256_verify(n,digest,sig);
    if syscall(10,p,24576,3,0,0,0) {return 19;}
    cr_free(p,24576);
    if !ok {return 20;}
    return 0;
}

// Optional binary interface for tests/fido/rs256.py. An extra argument
// selects one modulus || signature input and returns the raw recovered
// bytes, or no bytes for an invalid modulus or representative.
fn frt_io(fd,p,n) {
    while n>0 {
        let done=syscall(fd,fd,p,n,0,0,0);
        if done>0 {p=p+done;n=n-done;}
        else if done!=-4 {return 0;}
    }
    return 1;
}
fn frt_reference(p) {
    let n=p+2048;
    if !frt_io(0,n,512) {return 22;}
    if !fido_rs256_valid(n) {return 0;}
    let em=frs256_recover(p,n,n+256);
    if em && !frt_io(1,em,256) {return 23;}
    return 0;
}

fn main(argc,argv) {
    let p=cr_alloc(2560);
    if !p {return 21;}
    let result=0;
    if argc==2 {result=frt_reference(p);}
    else {
        result=frt_cases(p+1);
        if !result {result=frt_factors();}
        if !result {result=frt_pages();}
    }
    cr_free(p,2560);
    return result;
}
