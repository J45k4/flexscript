import "../sha2.flex";

fn ts2_check(ok,msg) {
    if !ok {
        let n=0;
        while load8(msg+n) {n=n+1;}
        syscall(1,2,msg,n,0,0,0);
        syscall(60,1,0,0,0,0,0);
    }
    return 0;
}

fn ts2_init(d,ctx) {
    if d==32 {return crypto_sha256_init(ctx);}
    return crypto_sha512_init(ctx);
}
fn ts2_update(d,ctx,p,n) {
    if d==32 {return crypto_sha256_update(ctx,p,n);}
    return crypto_sha512_update(ctx,p,n);
}
fn ts2_final(d,ctx,out) {
    if d==32 {return crypto_sha256_final(ctx,out);}
    return crypto_sha512_final(ctx,out);
}
fn ts2_hash(d,p,n,out) {
    if d==32 {return crypto_sha256(p,n,out);}
    return crypto_sha512(p,n,out);
}
fn ts2_size(d) {
    if d==32 {return crypto_sha256_size();}
    return crypto_sha512_size();
}

fn ts2_guarded(p,n) {return load8(p-1)==165 && load8(p+n)==90;}
fn ts2_zeroed(p,n) {
    let i=0;
    while i<n {
        if load8(p+i) {return 0;}
        i=i+1;
    }
    return 1;
}

// Check every split for short vectors, including an empty middle update.
// Also split into many successive short chunks, or 8191-byte chunks for
// the million-byte vector. All buffers are deliberately unaligned.
fn ts2_vector(d,ctx,out,p,n,hex) {
    let size=ts2_size(d);
    let expected=out+66;
    ts2_check(!load8(hex+d*2) && crypto_unhex(hex,d*2,expected,d)==d,"SHA-2 invalid test digest\n");
    store8(ctx-1,165); store8(ctx+size,90);
    store8(out-1,165); store8(out+d,90);
    ts2_check(ts2_hash(d,p,n,out) && crypto_equal(out,expected,d),"SHA-2 one-shot vector\n");
    ts2_check(ts2_guarded(out,d),"SHA-2 one-shot output guard\n");
    let cut=0;
    while cut<=n && n<=257 {
        cr_fill(out,0,d);
        ts2_check(ts2_init(d,ctx) && ts2_update(d,ctx,p,cut)
            && ts2_update(d,ctx,0,0) && ts2_update(d,ctx,p+cut,n-cut)
            && ts2_final(d,ctx,out),"SHA-2 split update\n");
        ts2_check(crypto_equal(out,expected,d),"SHA-2 split digest\n");
        ts2_check(ts2_guarded(ctx,size) && ts2_guarded(out,d),"SHA-2 split guards\n");
        cut=cut+1;
    }
    ts2_check(ts2_init(d,ctx),"SHA-2 streaming init\n");
    let i=0;
    while i<n {
        let take=1;
        if n>257 {take=8191;}
        if take>n-i {take=n-i;}
        ts2_check(ts2_update(d,ctx,p+i,take),"SHA-2 streaming update\n");
        i=i+take;
    }
    cr_fill(out,0,d);
    ts2_check(ts2_final(d,ctx,out) && crypto_equal(out,expected,d),"SHA-2 streaming digest\n");
    ts2_check(ts2_guarded(ctx,size) && ts2_guarded(out,d),"SHA-2 streaming guards\n");
    ts2_check(ts2_zeroed(ctx,size),"SHA-2 context not wiped\n");
    return 0;
}

fn ts2_kat(ctx,out,p,n,sha256,sha512) {
    ts2_vector(32,ctx,out,p,n,sha256);
    ts2_vector(64,ctx,out,p,n,sha512);
    return 0;
}

fn ts2_vectors(ctx,out,data) {
    // FIPS 180-4 / NIST SHA examples, including both long-message examples.
    ts2_kat(ctx,out,0,0,
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e");
    ts2_kat(ctx,out,"abc",3,
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f");
    ts2_kat(ctx,out,"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",56,
        "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
        "204a8fc6dda82f0a0ced7beb8e08a41657c16ef468b228a8279be331a703c33596fd15c13b1b07f9aa1d3bea57789ca031ad85c7a71dd70354ec631238ca3445");
    ts2_kat(ctx,out,"abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu",112,
        "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1",
        "8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909");
    cr_fill(data,97,1000000);
    ts2_kat(ctx,out,data,1000000,
        "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
        "e718483d0ce769644e2e42c7bc15b4638e1f98b13b2044285632a803afa973ebde0ff244877ea60a4cb0432ce577c31beb009c5c2c49aa2e4eadb217ad8cc09b");

    // Binary padding and block boundaries. Expected digests from Python
    // hashlib over bytes(i & 255 for i in range(n)).
    let i=0;
    while i<257 {store8(data+i,i); i=i+1;}
    ts2_kat(ctx,out,data,55,
        "463eb28e72f82e0a96c0a4cc53690c571281131f672aa229e0d45ae59b598b59",
        "6856647f269c2ee3d8128f0b25427659d880641ef343300dd3cd4679168f58d6527fda70b4ebc854e2065e172b7d58c1536992c0810599259ba84a2b40c65414");
    ts2_kat(ctx,out,data,56,
        "da2ae4d6b36748f2a318f23e7ab1dfdf45acdc9d049bd80e59de82a60895f562",
        "8b12b2f6fe400a51d29656e2b8c42a1bbfe6fcf3e425da430db05d1a2dda14790dee20fa8b22d8762afffe4988a5c98a4430d22a17e41e23d90fa61ab75671a9");
    ts2_kat(ctx,out,data,57,
        "2fe741af801cc238602ac0ec6a7b0c3a8a87c7fc7d7f02a3fe03d1c12eac4d8f",
        "92cb9f2e4eee07c7b32b06cf4917fbe54365f55247cc9b5bc4478d9fada52b07d1c302b3959d0ca9a75a629653ea7c245a8fbba2a265cda4ea70ac5a860a6f3d");
    ts2_kat(ctx,out,data,63,
        "29af2686fd53374a36b0846694cc342177e428d1647515f078784d69cdb9e488",
        "9dc9c5598e55dc42955695320839788e353f1d7f6ba74df74c80a8a52f463c0697f57f68835d1418f4ce9b6530cd79bd0f4c6f7e13c93feb1218c0b65c2c0561");
    ts2_kat(ctx,out,data,64,
        "fdeab9acf3710362bd2658cdc9a29e8f9c757fcf9811603a8c447cd1d9151108",
        "ee4320ebaf3fdb4f2c832b137200c08e235e0fa7bbd0eb1740c7063ba8a0d151da77e003398e1714a955d475b05e3e950b639503b452ec185de4229bc4873949");
    ts2_kat(ctx,out,data,65,
        "4bfd2c8b6f1eec7a2afeb48b934ee4b2694182027e6d0fc075074f2fabb31781",
        "02856cef735f9acec6b9e33f0fbc8f9804d2aa54187f382b8ae842e5d3696c07459aad2a5aed25ea5e117eb1c7ba35da6a7a8adce9e6afe3ad79e9fa42d5bba8");
    ts2_kat(ctx,out,data,111,
        "60780e9451bdc43cf4530ffc95cbb0c4eb24dae2c39f55f334d679e076c08065",
        "a1a111449b198d9b1f538bad7f3fc1022b3a5b1a5e90a0bc860de8512746cbc31599e6c834de3a3235327af0b51ff57bf7acf1974a73014d9c3953812edc7c8d");
    ts2_kat(ctx,out,data,112,
        "09373f127d34e61dbbaa8bc4499c87074f2ddb10e1b465f506d7d70a15011979",
        "c5fbd731d19d2ae1180f001be72c2c1aaba1d7b094b3748880e24593b8e117a750e11c1bd867cc2f96dace8c8b74abd2d5c4f236be444e77d30d1916174070b9");
    ts2_kat(ctx,out,data,113,
        "13aaa9b5fb739cdb0e2af99d9ac0a409390adc4d1cb9b41f1ef94f8552060e92",
        "61b2e77db697dfe5571fff3ed06bd60c41e1e7b7c08a80de01cb16526d9a9a52d690dfbe792278a60f6e2b4c57a97c729773f26e258d2393890c985d645f6715");
    ts2_kat(ctx,out,data,127,
        "92ca0fa6651ee2f97b884b7246a562fa71250fedefe5ebf270d31c546bfea976",
        "eab89674feaa34e27aebeeff3c0a4d70070bb872d5e9f186cf1dbbdee517b6e35724d629ff025a5b07185e911ada7e3c8acf830aa0e4f71777bd2d44f504f7f0");
    ts2_kat(ctx,out,data,128,
        "471fb943aa23c511f6f72f8d1652d9c880cfa392ad80503120547703e56a2be5",
        "1dffd5e3adb71d45d2245939665521ae001a317a03720a45732ba1900ca3b8351fc5c9b4ca513eba6f80bc7b1d1fdad4abd13491cb824d61b08d8c0e1561b3f7");
    ts2_kat(ctx,out,data,129,
        "5099c6a56203f9687f7d33f4bfdf576d31dc91f6b695ecea38b2770c87631135",
        "1d9da57fbbdab09afb3506ab2d223d06109d65c1c8ad197f50138f714bc4c3f2fe5787922639c680acad1c651f955990425954ce2cba0c5cc83f2667d878eb0f");
    ts2_kat(ctx,out,data,255,
        "3f8591112c6bbe5c963965954e293108b7208ed2af893e500d859368c654eabe",
        "15025c9d135861ff5a549df0bfd6c398fd126613496d4e97627651e68b7b1f80407f187d7978464f0f78bfeea787600faaebbe991eddb60671cd0ce874f0a744");
    ts2_kat(ctx,out,data,256,
        "40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880",
        "1e7b80bc8edc552c8feeb2780e111477e5bc70465fac1a77b29b35980c3f0ce4a036a6c9462036824bd56801e62af7e9feba5c22ed8a5af877bf7de117dcac6d");
    ts2_kat(ctx,out,data,257,
        "54acfbfedc4d8da40f76f275e1a98f10af8ef1fb9fb39e5a67a00aabcbe6597c",
        "b00ad21342988b64ec9a44cd800a8f022a3fbcc018b95b87d35d80134f7e47f6db8e69b2d79301121402b2cdb029e3e592a53128cb54a648e7dd240ac1162cb2");
    return 0;
}

fn ts2_api(d,ctx,copy,out,data) {
    let size=ts2_size(d);
    let top=0x7fffffffffffffff;
    let expected=out+66;
    cr_fill(ctx,0,size);
    cr_fill(out,0,d);
    ts2_check(!ts2_init(d,0) && !ts2_init(d,-1) && !ts2_init(d,top),"SHA-2 invalid context\n");
    ts2_check(!ts2_update(d,0,data,1) && !ts2_final(d,0,out)
        && !ts2_update(d,ctx,data,1) && !ts2_final(d,ctx,out),"SHA-2 missing init\n");
    ts2_check(!ts2_hash(d,0,1,out) && !ts2_hash(d,data,-1,out)
        && !ts2_hash(d,top,1,out) && !ts2_hash(d,data,1,0)
        && !ts2_hash(d,data,1,top) && ts2_zeroed(out,d),"SHA-2 bad one-shot spans\n");
    ts2_check(ts2_init(d,ctx) && ts2_update(d,ctx,"a",1),"SHA-2 init prefix\n");
    cr_copy(copy,ctx,size);
    ts2_check(!ts2_update(d,ctx,0,1) && !ts2_update(d,ctx,data,-1)
        && !ts2_update(d,ctx,top,1) && !ts2_update(d,ctx,ctx-1,2)
        && !ts2_update(d,ctx,ctx+size-1,1),"SHA-2 invalid updates\n");
    ts2_check(!ts2_final(d,ctx,0) && !ts2_final(d,ctx,top)
        && !ts2_final(d,ctx,ctx+size-1) && !ts2_final(d,ctx,ctx),"SHA-2 invalid final\n");
    ts2_check(!ts2_update(96-d,ctx,data,1) && !ts2_final(96-d,ctx,out),"SHA-2 variant mismatch\n");
    ts2_check(crypto_equal(copy,ctx,size) && ts2_zeroed(out,d),"SHA-2 rejection changed state\n");
    ts2_check(ts2_update(d,ctx,"bc",2) && ts2_update(d,copy,"bcdef",5)
        && ts2_final(d,ctx,out) && ts2_hash(d,"abc",3,expected)
        && crypto_equal(out,expected,d),"SHA-2 first branch\n");
    ts2_check(!ts2_update(d,ctx,0,0) && !ts2_final(d,ctx,out)
        && ts2_zeroed(ctx,size) && crypto_equal(out,expected,d),"SHA-2 consumed context\n");
    ts2_check(ts2_final(d,copy,out) && ts2_hash(d,"abcdef",6,expected)
        && crypto_equal(out,expected,d),"SHA-2 copied branch\n");
    // Reinitialization discards an unfinished prefix. The exact byte after
    // the context may be reused first for input and then for output.
    cr_copy(ctx+size,"abcdef",6);
    ts2_check(ts2_init(d,ctx) && ts2_update(d,ctx,"discard",7)
        && ts2_init(d,ctx) && ts2_update(d,ctx,ctx+size,6)
        && ts2_final(d,ctx,ctx+size) && crypto_equal(ctx+size,expected,d),"SHA-2 adjacent buffers\n");
    cr_copy(data,"abcdef",6);
    ts2_check(ts2_hash(d,data,6,data) && crypto_equal(data,expected,d),"SHA-2 in-place output\n");
    cr_copy(data,"abcdef",6);
    ts2_check(ts2_hash(d,data,6,data+1) && crypto_equal(data+1,expected,d),"SHA-2 overlapping output\n");
    return 0;
}

// Synthetic byte counters exercise the length transitions without hashing
// exabytes. The digest of a synthetic context is never used as a test oracle.
fn ts2_counts(ctx,copy,out) {
    let max=0x1fffffffffffffff;
    ts2_check(!crypto_sha256("a",max+1,out),"SHA-256 oversized input\n");
    ts2_check(crypto_sha256_init(ctx),"SHA-256 counter init\n");
    store64(ctx+8,max-1);
    ts2_check(crypto_sha256_update(ctx,"a",1) && load64(ctx+8)==max,"SHA-256 maximum length\n");
    cr_copy(copy,ctx,crypto_sha256_size());
    ts2_check(!crypto_sha256_update(ctx,"a",1)
        && crypto_equal(ctx,copy,crypto_sha256_size()),"SHA-256 length overflow\n");
    ts2_check(crypto_sha512_init(ctx),"SHA-512 counter init\n");
    store64(ctx+8,0x7fffffffffffffff);
    ts2_check(crypto_sha512_update(ctx,"a",1) && load64(ctx+8)==0x8000000000000000
        && !load64(ctx+16),"SHA-512 signed boundary is not a carry\n");
    store64(ctx+8,-2);
    store64(ctx+16,5);
    ts2_check(crypto_sha512_update(ctx,"ab",2) && !load64(ctx+8)
        && load64(ctx+16)==6,"SHA-512 counter carry\n");
    store64(ctx+8,-2);
    store64(ctx+16,max);
    ts2_check(crypto_sha512_update(ctx,"a",1) && load64(ctx+8)==-1
        && load64(ctx+16)==max,"SHA-512 maximum length\n");
    cr_copy(copy,ctx,crypto_sha512_size());
    ts2_check(!crypto_sha512_update(ctx,"a",1)
        && crypto_equal(ctx,copy,crypto_sha512_size()),"SHA-512 length overflow\n");
    cr_sha2_length(out+16,128,5,0xd000000000000001);
    ts2_check(cr_load64be(out)==46 && cr_load64be(out+8)==0x8000000000000008,"SHA-512 bit length\n");
    return 0;
}

fn main() {
    let size=crypto_sha512_size();
    let total=2*size+1000200;
    let mem=cr_alloc(total);
    ts2_check(mem>0,"SHA-2 test allocation\n");
    let ctx=mem+1;
    let copy=ctx+size+2;
    let out=copy+size+2;
    let data=out+132;
    ts2_vectors(ctx,out,data);
    ts2_api(32,ctx,copy,out,data);
    ts2_api(64,ctx,copy,out,data);
    ts2_counts(ctx,copy,out);
    cr_free(mem,total);
    return 0;
}
