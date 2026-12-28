// NIST CAVP RSA, 186-3rsatestvectors.zip. First 2048-bit SHA-256,
// SHA-384 and SHA-512 entries from SigGen15_186-3.rsp and the first
// passing entries for those hashes from SigVerPSS_186-3.rsp. Only the
// unsigned public key, original message and signature are used.
import "../../crypto/rsa.flex";

fn trsa_load128(p,a,b) {
    return crypto_unhex(a,128,p,64)==64 && crypto_unhex(b,128,p+64,64)==64;
}
fn trsa_load256(p,a,b,c,d) {
    return trsa_load128(p,a,b) && trsa_load128(p+128,c,d);
}
fn trsa_fixture(m,msg,sig,scheme) {
    if scheme==0x0401 || scheme==0x0501 || scheme==0x0601 {
        if !trsa_load256(m,
            "cea80475324c1dc8347827818da58bac069d3419c614a6ea1ac6a3b510dcd72cc516954905e9fef908d45e13006adf27d467a7d83c111d1a5df15ef293771aef",
            "b920032a5bb989f8e4f5e1b05093d3f130f984c07a772a3683f4dc6fb28a96815b32123ccdd13954f19d5b8b24a103e771a34c328755c65ed64e1924ffd04d30",
            "b2142cc262f6e0048fef6dbc652f21479ea1c4b1d66d28f4d46ef7185e390cbfa2e02380582f3188bb94ebbf05d31487a09aff01fcbb4cd4bfd1f0a833b38c11",
            "813c84360bb53c7d4481031c40bad8713bb6b835cb08098ed15ba31ee4ba728a8c8e10f7294e1b4163b7aee57277bfd881a6f9d43e02c6925aa3a043fb7fb78d") {return 0;}
    }
    if scheme==0x0401 {
        if !trsa_load128(msg,
            "5af283b1b76ab2a695d794c23b35ca7371fc779e92ebf589e304c7f923d8cf976304c19818fcd89d6f07c8d8e08bf371068bdf28ae6ee83b2e02328af8c0e2f9",
            "6e528e16f852f1fc5455e4772e288a68f159ca6bdcf902b858a1f94789b3163823e2d0717ff56689eec7d0e54d93f520d96e1eb04515abc70ae90578ff38d31b") {return 0;}
        if !trsa_load256(sig,
            "6b8be97d9e518a2ede746ff4a7d91a84a1fc665b52f154a927650db6e7348c69f8c8881f7bcf9b1a6d3366eed30c3aed4e93c203c43f5528a45de791895747ad",
            "e9c5fa5eee81427edee02082147aa311712a6ad5fb1732e93b3d6cd23ffd46a0b3caf62a8b69957cc68ae39f9993c1a779599cdda949bdaababb77f248fcfeaa",
            "44059be5459fb9b899278e929528ee130facd53372ecbc42f3e8de2998425860406440f248d817432de687112e504d734028e6c5620fa282ca07647006cf0a2f",
            "f83e19a916554cc61810c2e855305db4e5cf893a6a96767365794556ff033359084d7e38a8456e68e21155b76151314a29875feee09557161cbc654541e89e42") {return 0;}
        return 0x260445;
    }
    if scheme==0x0501 {
        if !trsa_load128(msg,
            "6cd59fdd3efd893d091afdc3155d354f10d6d88167427a2cf7246207e51791a6ca6200a914cd2834a9b3c79fcd59e26e457e0683bc33d49267edbdd6e5d90902",
            "696f1e7b1a4affc4ba371339868c28015ebbb73e262669866c35db974ba69e468f2583b9191d15d686cd66fb0b9e0ff0a3b4721a6dc342f14f2446b4e028595b") {return 0;}
        if !trsa_load256(sig,
            "3974900bec3fcb081f0e5a299adf30d087aabaa633911410e87a4979bbe3fa80c3abcf221686399a49bc2f1e5ac40c35df1700e4b9cb7c805a896646573f4a57",
            "0a9704d2a2e6baee4b43d916906884ad3cf283529ea265e8fcb5cc1bdf7b7dee85941e4b4fb25c1fc7b951fb129ab393cb069be271c1d954da3c43674309f1d2",
            "12826fabb8e812de2d53d12597de040d32cb28c9f813159cb18c1b51f7a874cbf229cc222caeb98e35ec5e4bf5c5e22cc8528631f15117e8c2be6eac91f4070e",
            "ecdd07ecc6db6c46eaa65f472f2006988efef0b51c538c6e04d7519c8e3da4b172b1e2761089ed3ad1197992ef37c168dc881c8b5f8bbfee919f7c7afd25b8fc") {return 0;}
        return 0x260445;
    }
    if scheme==0x0601 {
        if !trsa_load128(msg,
            "a7c309d44a57188bbd7b726b98b98ce12582228e1415864870a23961d2afb82cd5bc98bec922d5f2ac4168b056da176ef3ba91f6b699ba6acc4144868ff37f26",
            "fd06720868d12ad26ecb52572cf10416af68df03ab645a8b704857d2190ffc3f07eabe3a8e2abe34ed6159e884c4fae141d4333d5c3e0db044ff9cccd9cbd67f") {return 0;}
        if !trsa_load256(sig,
            "148af61ed5ea8a87a08b3f403929bf8031db4fd3999b64409ba489f97a3ee5208ea4202d2ec18734f615003a51f77441085be6ac0f11810ffa2dad58f0e186d5",
            "520ac2b8a5d3966e8d2abb8074e13b50a4e7de83be10a66fdc7ca18118c5774f781212de9efebc6376fcdddc65a3b1b8f1ab31492fe478259ce719b3db587498",
            "d879a01dec96e8eabeb07ff7073f3f3eb446084955ca26329a791315a2c259d225e26b2154b2047b21faba68115bfd962e5e24ec52d7c5d231e3044cbcd8c880",
            "4855703cbaa622b15b6ef78c7421a367166f1b02576c87360593da75b7189efafd1082bd59f6857f1701f646c24d70c95273c49d5b11e6afe258821b55c1680c") {return 0;}
        return 0x260445;
    }
    if scheme==0x0804 {
        if !trsa_load256(m,
            "a47d04e7cacdba4ea26eca8a4c6e14563c2ce03b623b768c0d49868a57121301dbf783d82f4c055e73960e70550187d0af62ac3496f0a3d9103c2eb7919a7275",
            "2fa7ce8c688d81e3aee99468887a15288afbb7acb845b7c522b5c64e678fcd3d22feb84b44272700be527d2b2025a3f83c2383bf6a39cf5b4e48b3cf2f56eef0",
            "dfff18555e31037b915248694876f3047814415164f2c660881e694b58c28038a032ad25634aad7b39171dee368e3d59bfb7299e4601d4587e68caaf8db457b7",
            "5af42fc0cf1ae7caced286d77fac6cedb03ad94f1433d2c94d08e60bc1fdef0543cd2951e765b38230fdd18de5d2ca627ddc032fe05bbd2ff21e2db1c2f94d8b") {return 0;}
        if !trsa_load128(msg,
            "e002377affb04f0fe4598de9d92d31d6c786040d5776976556a2cfc55e54a1dcb3cb1b126bd6a4bed2a184990ccea773fcc79d246553e6c64f686d21ad415267",
            "3cafec22aeb40f6a084e8a5b4991f4c64cf8a927effd0fd775e71e8329e41fdd4457b3911173187b4f09a817d79ea2397fc12dfe3d9c9a0290c8ead31b6690a6") {return 0;}
        if !trsa_load256(sig,
            "4f9b425c2058460e4ab2f5c96384da2327fd29150f01955a76b4efe956af06dc08779a374ee4607eab61a93adc5608f4ec36e47f2a0f754e8ff839a8a19b1db1",
            "e884ea4cf348cd455069eb87afd53645b44e28a0a56808f5031da5ba9112768dfbfca44ebe63a0c0572b731d66122fb71609be1480faa4e4f75e43955159d70f",
            "081e2a32fbb19a48b9f162cf6b2fb445d2d6994bc58910a26b5943477803cdaaa1bd74b0da0a5d053d8b1dc593091db5388383c26079f344e2aea600d0e32416",
            "4b450f7b9b465111b7265f3b1b063089ae7e2623fc0fda8052cf4bf3379102fbf71d7c98e8258664ceed637d20f95ff0111881e650ce61f251d9c3a629ef222d") {return 0;}
        return 0x10e43f;
    }
    if scheme==0x0805 {
        if !trsa_load256(m,
            "cb59aae30883db678ea7b2a5e7009799066f060757525166030714a25e808482e752f04f78611b3509d6005b411530c9ada4d8fbddc85f9db3d209eccc6cf0ca",
            "e9aeb902e96688d2547974b7eb3323eeaa2257cf8d5c7c97f5176e2cfd29e19d0487380e3e64338c73bd592d52e9dbcc9606ed5835758c1a112c6a004256b5c4",
            "338322695df2ba573be0e79a7b9f9afd497dd38eed39f05f88d7d399d1e984d048067596ad1847ce51221babf51873bad2d81fa91cf3d9fd307e3ebd41fc49a8",
            "b3252ed7a71fd2357330bef2f1f89f2c80f740567e2ae8d168e56f007e8fefa33d2eb92b7d830a4f978ffe842ef0697db50602b19642afc50ac1f837e476c0fd") {return 0;}
        if !trsa_load128(msg,
            "f991a40a6c3cda01f1a2fed01ca0cf425588a071205eb997a147fa205f3ec10448090e53f56be512309cf445b3f6764d33f157749d5199c7a09ef6246bd5c793",
            "b85d24d9093c4d4b318b48e11727cc8bb7aa5ec8699aba7466e074e1887bdf2a51752ec42f16d956fe5943cbcf9c99a5e89bfd940c9fe447fcf3bc823d98d371") {return 0;}
        if !trsa_load256(sig,
            "6b42514e88d93079d158336897dc34b450e424d61f6ddcf86fe8c9a368ae8a22c4ee4084c978b5169379da10ae6a6ae8cd80028e198cd0a8db532cd78a409f53",
            "baf7d231b545835b0dc06d594d76868d986889419a959268fd321bbc8bad5e800e452fe1a1a2a5a851d542494473deb425171a2f37ffc4cf0600a8d561b20f77",
            "7407bbef1b596f92e518c0929e8bd52b015c2718d14443a56056f65015515673deef32ae5399ae71f97873ec1508f8c41d6a66a13017685134e5425c4b580a7f",
            "6986c26fb272f0ed215d6698dcec9e7c5258173b295b3611869254a538945de952dedf291837df0d7a205e1b76b01140df4edce3afe7245d46ee3b292bb117b1") {return 0;}
        return 0x24f1bf;
    }
    if scheme==0x0806 {
        if !trsa_load256(m,
            "a677525e1a69546a96dc7b112350d5e4864f0f82e999a714fa9f43ac681517d3975910c2d806bb3ee6dbf5dba1d969b38889e113c2da76eef4412a60cbd89faf",
            "35b2bdcb0de36a2cb762cd8f2f29aed9982a9ab60886cc8fbfee9b2ae09c88161e9159d4fc833adc4f80e4bf629d5a9551acce7a3938630c2bf9956097642e3b",
            "c60ac6522017841b65c7a25197865e697753b08169853681911443a2b25f1b7c4696f946155b2664b67b40878d3b45c3e0d7034d5b5ee6f5ba8fb3cae7797e85",
            "789902cf8f9f86ed3ef25ae0736178aae260fe875bfef5bcde9ec05f11e18fc7375edcd4a5533618e6f991dd48aa3062e6031e291dfcdc6e7fc14ec60e539fcb") {return 0;}
        if !trsa_load128(msg,
            "7811a407fe653ad2343d83c0499fc11e2951ef0a4791a3cd9a06396be5f72e783cbbca2cc47002babaf09cdeb70194b532ccbfd24691ae8eb598d59f2e6beced",
            "cb4296a1debf417eeddb4d74fb217072091a597ddd0893ff02d6ad61105098db2e90508bd4b8bec5d6e7deab9e651dfdb8210532955e1bc788a908d7150ef8ec") {return 0;}
        if !trsa_load256(sig,
            "3ad1f0faa9a36586154a382a1f2c10e819dc318a68be35f54f95401b0ef2ba5cc895f0d6bde28c8d3b364f60de03ce75a7af29e5807c1eec4cd70624756e2631",
            "eb46af010ca8cf93ee7d86a4af3ced5dd2a8a41c1feee6b4572070873939ae7a2ce75193945937461d0064eeba07760c495c5c70bdb04d89951de3f96525f8e4",
            "4612493d490731e7ef7679a24b0b1e2b24c8003c2f94114e4193d6e54c0af9e870530b008530210ac0b0e4c7c79f379384e1bb319b5f2a0b622517ae5d27f0ea",
            "af7958cb0b41849126075092e86e7e7be5eeacef9a8e3ec595432ef619858fe0d0517871b8b495c01af6f18d4e6d250dbd19280ef4f8a37d1b59a48fa41b831d") {return 0;}
        return 0x8d8853;
    }
    return 0;
}

// Check every octet of the published recovered encoding. MGF1 writes
// into the verifier's own copy, so restore the encoding before each call.
fn trsa_encoding(w,m,e,msg,sig,scheme) {
    let em=shk_rsa_recover(w,m,256,e,sig,256);
    let h=cr_rsa_digest_size(scheme);
    if !em || !cr_rsa_hash(h,msg,128,w+8) {return 10;}
    let trial=w+2560;
    let i=0;
    while i<256 {
        cr_copy(trial,em,256);
        store8(trial+i,load8(trial+i)^1);
        if scheme>=0x0804 {
            if cr_rsa_pss(w,trial,256,load8(m),h) {return 11;}
        } else if cr_rsa_pkcs1(trial,256,w+8,h) {return 12;}
        i=i+1;
    }
    if scheme>=0x0804 {
        cr_copy(trial,em,256);
        store8(trial,load8(trial)|128);
        if cr_rsa_pss(w,trial,256,load8(m),h) {return 13;}
    }
    return 0;
}

fn trsa_vector(m,scheme,other) {
    let msg=m+256;let sig=msg+128;let saved=sig+256;
    let e=trsa_fixture(m,msg,sig,scheme);
    if !e || !crypto_rsa_public_valid(m,256,e) {return 2;}
    cr_copy(saved,m,640);
    if crypto_rsa_verify(m,256,e,scheme,msg,128,sig,256)!=1 || !crypto_equal(m,saved,640) {return 3;}
    if crypto_rsa_verify(m,256,e,other,msg,128,sig,256) {return 4;}
    if crypto_rsa_verify(m,256,e,scheme,msg,128,sig+1,255) ||
        crypto_rsa_verify(m,256,e,scheme,msg,128,sig,257) {return 5;}
    store8(msg+127,load8(msg+127)^1);
    if crypto_rsa_verify(m,256,e,scheme,msg,128,sig,256) {return 6;}
    store8(msg+127,load8(msg+127)^1);
    store8(sig+255,load8(sig+255)^1);
    if crypto_rsa_verify(m,256,e,scheme,msg,128,sig,256) {return 7;}
    store8(sig+255,load8(sig+255)^1);
    if crypto_rsa_verify(m,256,e,scheme,msg,128,m,256) {return 8;}
    return trsa_encoding(saved+640,m,e,msg,sig,scheme);
}

fn trsa_limits(m) {
    let end=0x7ffffffffffffff0;
    cr_fill(m,255,1025);
    if crypto_rsa_public_valid(0,256,3) || crypto_rsa_public_valid(-1,256,3) ||
        crypto_rsa_public_valid(end,256,3) || crypto_rsa_public_valid(m,-1,3) ||
        crypto_rsa_public_valid(m,255,3) || crypto_rsa_public_valid(m,1025,3) {return 14;}
    let n=256;
    while n<=1024 {
        if !crypto_rsa_public_valid(m,n,3) || !crypto_rsa_public_valid(m,n,0xffffffff) ||
            crypto_rsa_public_valid(m,n,1) || crypto_rsa_public_valid(m,n,4) ||
            crypto_rsa_public_valid(m,n,0x100000001) {return 15;}
        store8(m+n-1,254);
        if crypto_rsa_public_valid(m,n,65537) {return 16;}
        store8(m+n-1,255);
        n=n+1;
    }
    store8(m,0);
    if crypto_rsa_public_valid(m,257,65537) {return 17;}
    store8(m,127);
    if crypto_rsa_public_valid(m,256,65537) || !crypto_rsa_public_valid(m,257,65537) {return 18;}
    let msg=m+256;let sig=msg+128;
    let e=trsa_fixture(m,msg,sig,0x0401);
    if !e || crypto_rsa_verify(0,256,e,0x0401,msg,128,sig,256) ||
        crypto_rsa_verify(end,256,e,0x0401,msg,128,sig,256) ||
        crypto_rsa_verify(m,256,e,0x0401,0,128,sig,256) ||
        crypto_rsa_verify(m,256,e,0x0401,end,128,sig,256) ||
        crypto_rsa_verify(m,256,e,0x0401,msg,-1,sig,256) ||
        crypto_rsa_verify(m,256,e,0x0401,msg,128,0,256) ||
        crypto_rsa_verify(m,256,e,0x0401,msg,128,end,256) {return 19;}
    if crypto_rsa_verify(m,256,e,0x0201,msg,128,sig,256) ||
        crypto_rsa_verify(m,256,e,0x0809,msg,128,sig,256) ||
        crypto_rsa_verify(m,256,e,0x10401,msg,128,sig,256) {return 20;}
    return 0;
}

// Exercise all last-block overlaps. Put a different byte immediately
// after PS and then change each byte inside the run in turn.
fn trsa_padding(p,value) {
    cr_fill(p,value,1025);
    let n=64;
    while n<=1024 {
        store8(p+n,value^1);
        if !cr_rsa_pad(p,n,value) {return 25;}
        let i=0;
        while i<n {
            store8(p+i,value^1);
            if cr_rsa_pad(p,n,value) {return 26;}
            store8(p+i,value);
            i=i+1;
        }
        store8(p+n,value);
        n=n+1;
    }
    return 0;
}

// Each read-only input ends at a separate guard page on Linux x86-64.
fn trsa_pages(p,scheme) {
    let m=p+4096-256;let msg=p+12288-128;let sig=p+20480-256;
    let e=trsa_fixture(m,msg,sig,scheme);
    if !e {return 21;}
    let i=0;
    while i<24576 {
        if syscall(10,p+i,4096,1,0,0,0) || syscall(10,p+i+4096,4096,0,0,0,0) {return 22;}
        i=i+8192;
    }
    let ok=crypto_rsa_verify(m,256,e,scheme,msg,128,sig,256);
    if syscall(10,p,24576,3,0,0,0) {return 23;}
    if !ok {return 24;}
    return 0;
}

// Checked native execution restricts mprotect. Give the runtime exact
// object bounds for the same three inputs instead.
fn trsa_objects(scheme) {
    let m=cr_alloc(256);let msg=cr_alloc(128);let sig=cr_alloc(256);
    let ok=0;
    if m && msg && sig {
        let e=trsa_fixture(m,msg,sig,scheme);
        ok=e && crypto_rsa_verify(m,256,e,scheme,msg,128,sig,256);
    }
    cr_free(m,256);cr_free(msg,128);cr_free(sig,256);
    if !ok {return 27;}
    return 0;
}

fn main(argc,argv) {
    let p=cr_alloc(24576);
    if !p {return 1;}
    let code=trsa_limits(p);
    if !code {code=trsa_padding(p+1,0);}
    if !code {code=trsa_padding(p+1,255);}
    let i=0;
    while !code && i<3 {
        let pkcs=0x0401+i*256;let pss=0x0804+i;
        code=trsa_vector(p+1,pkcs,pss);
        if !code {code=trsa_vector(p+1,pss,pkcs);}
        if argc==2 {
            if !code {code=trsa_objects(pkcs);}
            if !code {code=trsa_objects(pss);}
        } else {
            if !code {code=trsa_pages(p,pkcs);}
            if !code {code=trsa_pages(p,pss);}
        }
        i=i+1;
    }
    if !code {cr_free(p,24576);}
    return code;
}
