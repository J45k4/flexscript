// RFC 4231, RFC 5869 Appendix A and RFC 7914 section 11. Additional
// fixtures use Python hmac.digest and hashlib.pbkdf2_hmac as references.
// No external oracle is needed to compile or run this test.
import "../kdf.flex";

fn kdf_test_ramp(p,n,start) {
    let i=0;
    while i<n {store8(p+i,start+i);i=i+1;}
    return p;
}

// Guard both sides of each deliberately unaligned result.
fn kdf_test_guard(out,n) {
    cr_fill(out-1,0xa5,n+2);
    return 0;
}
fn kdf_test_hex(out,n,hex,expected) {
    if load8(out-1)!=0xa5 || load8(out+n)!=0xa5 {return 0;}
    return !load8(hex+n*2) && crypto_unhex(hex,n*2,expected,n)==n && crypto_equal(out,expected,n);
}

fn kdf_test_hmac(w,key,kn,msg,n,h256,h512) {
    let out=w+1;
    kdf_test_guard(out,32);
    if !crypto_hmac_sha256(key,kn,msg,n,out) || !kdf_test_hex(out,32,h256,w+256) {return 0;}
    kdf_test_guard(out,64);
    return crypto_hmac_sha512(key,kn,msg,n,out) && kdf_test_hex(out,64,h512,w+256);
}

// Exercise the reusable keyed states directly. The third SHA context is
// disposable. Both saved contexts must survive many different splits.
fn kdf_test_reuse(w,d) {
    let s=cr_kdf_ctx_size(d);
    let size=cr_kdf_size(d);
    let saved=w+size;
    let key=saved+2*s;
    let msg=key+131;
    let out=msg+257;
    let expected=out+d;
    kdf_test_ramp(key,131,0);
    kdf_test_ramp(msg,257,17);
    if !cr_hmac(d,key,131,msg,257,expected) || !cr_hmac_seed(w,d,key,131) {return 0;}
    cr_copy(saved,w,2*s);
    let i=0;
    while i<2*d {
        if load8(w+3*s+i) {return 0;}
        i=i+1;
    }
    let cut=0;
    while cut<=128 {
        if !cr_hmac_run(w,d,msg,cut,msg+cut,257-2*cut,msg+257-cut,cut,out) {return 0;}
        if !crypto_equal(out,expected,d) || !crypto_equal(saved,w,2*s) {return 0;}
        i=0;
        while i<s {
            if load8(w+2*s+i) {return 0;}
            i=i+1;
        }
        cut=cut+1;
    }
    return 1;
}

fn kdf_test_hmac_vectors(w) {
    let key=w+512;
    let msg=w+768;
    // RFC 4231 cases 1 through 7. Check the full digest also for case 5.
    cr_fill(key,0x0b,20);
    if !kdf_test_hmac(w,key,20,"Hi There",8,
        "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7",
        "87aa7cdea5ef619d4ff0b4241a1d6cb02379f4e2ce4ec2787ad0b30545e17cdedaa833b7d6b8a702038b274eaea3f4e4be9d914eeb61f1702e696c203a126854") {return 1;}
    if !kdf_test_hmac(w,"Jefe",4,"what do ya want for nothing?",28,
        "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843",
        "164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737") {return 2;}
    cr_fill(key,0xaa,20);
    cr_fill(msg,0xdd,50);
    if !kdf_test_hmac(w,key,20,msg,50,
        "773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe",
        "fa73b0089d56a284efb0f0756c890be9b1b5dbdd8ee81a3655f83e33b2279d39bf3e848279a722c806b485a47e67c807b946a337bee8942674278859e13292fb") {return 3;}
    kdf_test_ramp(key,25,1);
    cr_fill(msg,0xcd,50);
    if !kdf_test_hmac(w,key,25,msg,50,
        "82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b",
        "b0ba465637458c6990e5a8c5f61d4af7e576d97ff94b872de76f8050361ee3dba91ca5c11aa25eb4d679275cc5788063a5f19741120c4f2de2adebeb10a298dd") {return 4;}
    cr_fill(key,0x0c,20);
    if !kdf_test_hmac(w,key,20,"Test With Truncation",20,
        "a3b6167473100ee06e0c796c2955552bfa6f7c0a6a8aef8b93f860aab0cd20c5",
        "415fad6271580a531d4179bc891d87a650188707922a4fbb36663a1eb16da008711c5b50ddd0fc235084eb9d3364a1454fb2ef67cd1d29fe6773068ea266e96b") {return 5;}
    cr_fill(key,0xaa,131);
    if !kdf_test_hmac(w,key,131,"Test Using Larger Than Block-Size Key - Hash Key First",54,
        "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54",
        "80b24263c7c1a3ebb71493c1dd7be8b49b46d1f41b4aeec1121b013783f8f3526b56d037e05f2598bd0fd2215d6a1e5295e64f73f63f0aec8b915a985d786598") {return 6;}
    let longmsg="This is a test using a larger than block-size key and a larger than block-size data. The key needs to be hashed before being used by the HMAC algorithm.";
    if !kdf_test_hmac(w,key,131,longmsg,152,
        "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2",
        "e37b6a775dc87dbaa4dfa9f96e5e3ffddebd71f8867289865df5a32d20cdc944b6022cac3c4982b10d5eeb55c3e4de15134676fb6de0446065c97440fa8c6a58") {return 7;}
    if !kdf_test_hmac(w,0,0,0,0,
        "b613679a0814d9ec772f95d778c35fc5ff1697c493715653c6c712144292c5ad",
        "b936cee86c9f87aa5d3c6f2e84cb5a4239a5fe50480a6ec66b70ab5b1f4ac6730c6c515421b327ec1d69402e53dfb49ad7381eb067b338fd7b0cb22247225d47") {return 8;}
    kdf_test_ramp(key,128,0);
    if !kdf_test_hmac(w,key,64,"abc",3,
        "6ab541b4869dca71c4ca11d8bb1b02533b789a557583161429292c7404bc21f6",
        "6676a206912b5136ef92d5345fb1d39848bdce03485cc2ec0761505d0659ba2f32445f2e2783096f004e4960e4ab9b35faf57d6041f7604526d5f94cf75021bd") {return 9;}
    if !kdf_test_hmac(w,key,128,"abc",3,
        "ec0edebcc363f162af8143dcac685ff8cc3a43b35274c4b726d7e8c85a9389cc",
        "b63d28cd593ad7e8f0e3168367471441d9668b5fb970a620994e8e1c7b02d0d2b17f55eb1bf5916465ae8bfcafad706e29cbe258ac4a2d4014190ec0b3abe827") {return 10;}
    return 0;
}

// Exercise the split and combined operations against the same vectors.
fn kdf_test_hkdf(w,d,salt,sn,ikm,inlen,info,infolen,n,hexprk,hexout) {
    let out=w+1;
    let prk=w+161;
    let expected=w+256;
    kdf_test_guard(prk,d);
    kdf_test_guard(out,n);
    if d==32 {
        if !crypto_hkdf_extract_sha256(salt,sn,ikm,inlen,prk) {return 0;}
        if !crypto_hkdf_expand_sha256(prk,d,info,infolen,out,n) {return 0;}
    } else {
        if !crypto_hkdf_extract_sha512(salt,sn,ikm,inlen,prk) {return 0;}
        if !crypto_hkdf_expand_sha512(prk,d,info,infolen,out,n) {return 0;}
    }
    if !kdf_test_hex(prk,d,hexprk,expected) || !kdf_test_hex(out,n,hexout,expected) {return 0;}
    kdf_test_guard(out,n);
    if d==32 {
        if !crypto_hkdf_sha256(salt,sn,ikm,inlen,info,infolen,out,n) {return 0;}
    } else {
        if !crypto_hkdf_sha512(salt,sn,ikm,inlen,info,infolen,out,n) {return 0;}
    }
    return kdf_test_hex(out,n,hexout,expected);
}

fn kdf_test_hkdf_vectors(w) {
    let ikm=w+512;
    let salt=w+768;
    let info=w+896;
    cr_fill(ikm,0x0b,22);
    kdf_test_ramp(salt,13,0);
    kdf_test_ramp(info,10,0xf0);
    // RFC 5869 A.1, A.3 and A.2, plus SHA-512 on the same inputs.
    if !kdf_test_hkdf(w,32,salt,13,ikm,22,info,10,42,
        "077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5",
        "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865") {return 11;}
    if !kdf_test_hkdf(w,64,salt,13,ikm,22,info,10,99,
        "665799823737ded04a88e47e54a5890bb2c3d247c7a4254a8e61350723590a26c36238127d8661b88cf80ef802d57e2f7cebcf1e00e083848be19929c61b4237",
        "832390086cda71fb47625bb5ceb168e4c8e26a1a16ed34d9fc7fe92c1481579338da362cb8d9f925d7cbcce0dff7098769cf15959867d571c1715450cb530137be3fb62f3cf32b84feba8f1eb1b563e20d9749b8640b8264c4b69b14ad5199115e1d60") {return 12;}
    if !kdf_test_hkdf(w,32,0,0,ikm,22,0,0,42,
        "19ef24a32c717b167f33a91d6f648bdf96596776afdb6377ac434c1c293ccb04",
        "8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8") {return 13;}
    if !kdf_test_hkdf(w,64,0,0,ikm,22,0,0,99,
        "fd200c4987ac491313bd4a2a13287121247239e11c9ef82802044b66ef357e5b194498d0682611382348572a7b1611de54764094286320578a863f36562b0df6",
        "f5fa02b18298a72a8c23898a8703472c6eb179dc204c03425c970e3b164bf90fff22d04836d0e2343bacc4e7cb6045faaa698e0e3b3eb91331306def1db8319e8a699b5ee45ab993847dc4df75bde023692c8c0710a67a55123f10a8b2d8327f9eb138") {return 14;}
    kdf_test_ramp(ikm,80,0);
    kdf_test_ramp(salt,80,0x60);
    kdf_test_ramp(info,80,0xb0);
    if !kdf_test_hkdf(w,32,salt,80,ikm,80,info,80,82,
        "06a6b88c5853361a06104c9ceb35b45cef760014904671014a193f40c15fc244",
        "b11e398dc80327a1c8e7f78c596a49344f012eda2d4efad8a050cc4c19afa97c59045a99cac7827271cb41c65e590e09da3275600c2f09b8367793a9aca3db71cc30c58179ec3e87c14c01d5c1f3434f1d87") {return 15;}
    if !kdf_test_hkdf(w,64,salt,80,ikm,80,info,80,137,
        "35672542907d4e142c00e84499e74e1de08be86535f924e022804ad775dde27ec86cd1e5b7d178c74489bdbeb30712beb82d4f97416c5a94ea81ebdf3e629e4a",
        "ce6c97192805b346e6161e821ed165673b84f400a2b514b2fe23d84cd189ddf1b695b48cbd1c8388441137b3ce28f16aa64ba33ba466b24df6cfcb021ecff235f6a2056ce3af1de44d572097a8505d9e7a9354e5796284151c2dd39c39b3cd3d8e50fcc383ebdec37476e03b721ef5efef873c281f018b8ca42e1245b2271f871ba6585ee6b7c47ddf") {return 16;}
    // Expand also accepts PRKs longer than the HMAC block.
    kdf_test_ramp(ikm,131,0);
    kdf_test_guard(w+1,33);
    if !crypto_hkdf_expand_sha256(ikm,131,"info",4,w+1,33)
        || !kdf_test_hex(w+1,33,"66d82e2610ee68e68ba5a21f9132519b7ca9517ef76b45cc3ffdb0061fca035513",w+256) {return 17;}
    kdf_test_guard(w+1,65);
    if !crypto_hkdf_expand_sha512(ikm,131,"info",4,w+1,65)
        || !kdf_test_hex(w+1,65,"1cff4b98725e176f1410312d6a4f54710c7425cc447c153ff2f5e1dd537e6e7839af43092841353b16ca69cd43e7c965afb92befef0728748776d428734aeafdcd",w+256) {return 18;}
    return 0;
}

fn kdf_test_pbkdf2(w,p,pn,s,sn,it,n256,n512,h256,h512) {
    let out=w+1;
    kdf_test_guard(out,n256);
    if !crypto_pbkdf2_sha256(p,pn,s,sn,it,out,n256) || !kdf_test_hex(out,n256,h256,w+256) {return 0;}
    kdf_test_guard(out,n512);
    return crypto_pbkdf2_sha512(p,pn,s,sn,it,out,n512) && kdf_test_hex(out,n512,h512,w+256);
}

fn kdf_test_pbkdf2_vectors(w) {
    // RFC 7914 section 11 first SHA-256 case and its SHA-512 counterpart.
    if !kdf_test_pbkdf2(w,"passwd",6,"salt",4,1,64,64,
        "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783",
        "c74319d99499fc3e9013acff597c23c5baf0a0bec5634c46b8352b793e324723d55caa76b2b25c43402dcfdc06cdcf66f95b7d0429420b39520006749c51a04e") {return 21;}
    if !kdf_test_pbkdf2(w,"password",8,"salt",4,1,32,64,
        "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b",
        "867f70cf1ade02cff3752599a3a53dc4af34c7a669815ae5d513554e1c8cf252c02d470a285a0501bad999bfe943c08f050235d7d68b1da55e63f73b60a57fce") {return 22;}
    if !kdf_test_pbkdf2(w,"password",8,"salt",4,2,32,64,
        "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43",
        "e1d9c16aa681708a45f5c7c4e215ceb66e011a2e9f0040713f18aefdb866d53cf76cab2868a39b9f7840edce4fef5a82be67335c77a6068e04112754f27ccf4e") {return 23;}
    if !kdf_test_pbkdf2(w,"password",8,"salt",4,4096,32,64,
        "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a",
        "d197b1b33db0143e018b12f3d1d1479e6cdebdcc97c5c0f87f6902e072f457b5143f30602641b3d55cd335988cb36b84376060ecd532e039b742a239434af2d5") {return 24;}
    if !kdf_test_pbkdf2(w,"pass\0word",9,"sa\0lt",5,17,67,131,
        "07b57f0732cd59bba4c8fdbfc38cb693f2a2f552f66bdfd6114a8596f8beeb35106b2057931403dea8bd469f6e9b32dc7ccbd641efe225235246458d7cf83eca98db93",
        "6158886d54e397408fc34654dff82a13254c5c504267f8c83202801434d6d2d58daea2bed94858e259740fe755168270d06f2a4540c9433555157b616707f94690e40c485559a6d8df2d6fa6e39da32ab7eace281ebbefc24f611d83b7b9f7f31f568afb612ca39d2cd2ce8d64a958da86d82ebee5c932a64b9b22d79bc2f598d1a572") {return 25;}
    if !kdf_test_pbkdf2(w,0,0,0,0,2,33,65,
        "97398411d6aea43a77acef92226ab8278d4db0668bd1d7a76a725f7680ac45c504",
        "a422663fda8609a1e2fd53541260edf886ec636605814c2e17b4c78d8f9e233266f223f65cb2b7440b12c099ce1aa3279e29aa848e29825103d2bc5a5f4f4ad373") {return 26;}
    let long=kdf_test_ramp(w+512,180,0);
    if !kdf_test_pbkdf2(w,long,131,long,180,3,41,73,
        "ed922321f6d26538deb20bffd849d84f244b88ef00429133fe4bd8a555f219eaa5bbbf9fe595eccb77",
        "aa46fdf908b606faf6a26e67c2012aa3f032522c9f8992f86406fe9e17af107511004e86f30e870133b8df29b0606f3f5fbed3d8fece8aeb564abbd93f30c8b312b33143c6f208f76d") {return 27;}
    // RFC 7914 section 11 second vector. Two 80,000-iteration blocks.
    kdf_test_guard(w+1,64);
    if !crypto_pbkdf2_sha256("Password",8,"NaCl",4,80000,w+1,64)
        || !kdf_test_hex(w+1,64,
        "4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56a1d425a1225833549adb841b51c9b3176a272bdebba1d078478f62b397f33c8d",w+256) {return 28;}
    return 0;
}

// Compare the SHA-256 digest of every byte of these long reference outputs.
fn kdf_test_long_result(w,n,hex) {
    let out=w+1;
    let hash=w+16501;
    if load8(out-1)!=0xa5 || load8(out+n)!=0xa5 {return 0;}
    kdf_test_guard(hash,32);
    return crypto_sha256(out,n,hash) && kdf_test_hex(hash,32,hex,w+16600);
}

fn kdf_test_counters(w) {
    let out=w+1;
    // The full HKDF limits use every byte counter, including 255.
    kdf_test_guard(out,8160);
    if !crypto_hkdf_sha256("salt",4,"ikm",3,"info",4,out,8160)
        || !kdf_test_long_result(w,8160,"e3963f0e8b66c425fb6879cf9bdaf9aac0ffdbac3093b9857871bb35b0056dce") {return 31;}
    kdf_test_guard(out,16320);
    if !crypto_hkdf_sha512("salt",4,"ikm",3,"info",4,out,16320)
        || !kdf_test_long_result(w,16320,"b6fa35bf8c3a5541ef3ec6b72f7b8bd01f808831463a299bc92fdae205623015") {return 32;}
    // PBKDF2 indices cross 255, 256, and part of 257.
    kdf_test_guard(out,8193);
    if !crypto_pbkdf2_sha256("p",1,"s",1,1,out,8193)
        || !kdf_test_long_result(w,8193,"4cc49c32a39e9b3ac5781c4109e7ef26ee4e6cef79b44fe45ef8ed6cf81556ca") {return 33;}
    kdf_test_guard(out,16385);
    if !crypto_pbkdf2_sha512("p",1,"s",1,1,out,16385)
        || !kdf_test_long_result(w,16385,"de6f30a1dfb711354cf7fe03d199a561f5f486d892f9c1e8fb205b9ee79a477f") {return 34;}
    return 0;
}

fn kdf_test_rejections(w) {
    let out=w+128;
    cr_fill(w,0x6e,512);
    if crypto_hmac_sha256(0,1,w,1,out) || crypto_hmac_sha512(w,-1,w,1,out)
        || crypto_hmac_sha256(w,1,0,1,out) || crypto_hmac_sha512(w,1,w,1,0) {return 41;}
    if crypto_hmac_sha256(out-1,2,w,1,out) || crypto_hmac_sha512(w,1,out+63,1,out)
        || crypto_hkdf_extract_sha256(w,1,out,1,out) || crypto_hkdf_extract_sha512(out,1,w,1,out) {return 42;}
    if crypto_hkdf_expand_sha256(w,31,0,0,out,1) || crypto_hkdf_expand_sha512(w,63,0,0,out,1)
        || crypto_hkdf_expand_sha256(w,32,0,1,out,1) || crypto_hkdf_expand_sha512(0,64,w,1,out,1) {return 43;}
    if crypto_hkdf_expand_sha256(w,32,0,0,out,8161) || crypto_hkdf_expand_sha512(w,64,0,0,out,16321)
        || crypto_hkdf_sha256(0,0,w,1,0,0,out,-1) || crypto_hkdf_sha512(0,0,w,1,0,0,out,16321) {return 44;}
    if crypto_hkdf_sha256(out,1,w,1,0,0,out,1) || crypto_hkdf_sha512(0,0,out+9,1,0,0,out,10)
        || crypto_hkdf_sha256(0,0,w,1,out-1,2,out,1) || crypto_hkdf_expand_sha512(out-63,64,0,0,out,1) {return 45;}
    if crypto_pbkdf2_sha256(w,1,w,1,0,out,1) || crypto_pbkdf2_sha512(w,1,w,1,-1,out,1)
        || crypto_pbkdf2_sha256(w,1,w,1,1,out,0) || crypto_pbkdf2_sha512(w,1,w,1,1,out,-1) {return 46;}
    if crypto_pbkdf2_sha256(w,1,w,1,1,out,137438953441) || crypto_pbkdf2_sha512(w,1,w,1,1,out,274877906881)
        || crypto_pbkdf2_sha256(out-2,3,w,1,1,out,32) || crypto_pbkdf2_sha512(w,1,out+63,1,1,out,64) {return 47;}
    if crypto_hmac_sha512(w,1,0x7fffffffffffffff,1,out)
        || crypto_hkdf_sha256(0,0,w,1,0,0,0x7ffffffffffffff0,17)
        || crypto_pbkdf2_sha256(w,1,w,1,1,0,1) || crypto_pbkdf2_sha512(0,1,w,1,1,out,1) {return 48;}
    // Test the exact SHA-256 limit with disjoint arithmetic-only spans.
    let p=0x4000000000000000;
    let max=0x1fffffffffffffff;
    if !cr_kdf_inputs(32,w,1,p,max-64,0,out,32) || cr_kdf_inputs(32,w,1,p,max-63,0,out,32)
        || !cr_kdf_inputs(32,w,1,p,max-68,4,out,1) || cr_kdf_inputs(32,w,1,p,max-67,4,out,1)
        || !cr_hkdf_inputs(32,w,32,p,max-97,out,33) || cr_hkdf_inputs(32,w,32,p,max-96,out,33) {return 49;}
    if !crypto_hkdf_sha256(0,0,0,0,0,0,0,0) || !crypto_hkdf_expand_sha512(w,64,0,0,0,0)
        || crypto_hkdf_expand_sha256(w,31,0,0,0,0) || crypto_hkdf_sha512(0,1,w,1,0,0,0,0) {return 50;}
    let i=0;
    while i<512 {
        if load8(w+i)!=0x6e {return 51;}
        i=i+1;
    }
    return 0;
}

fn main() {
    let w=cr_alloc(16632);
    if !w {return 99;}
    let code=kdf_test_hmac_vectors(w);
    if !code && !kdf_test_reuse(w,32) {code=19;}
    if !code && !kdf_test_reuse(w,64) {code=20;}
    if !code {code=kdf_test_hkdf_vectors(w);}
    if !code {code=kdf_test_pbkdf2_vectors(w);}
    if !code {code=kdf_test_counters(w);}
    if !code {code=kdf_test_rejections(w);}
    cr_free(w,16632);
    return code;
}
