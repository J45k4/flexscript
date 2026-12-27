import "../blake3.flex";

fn test_b3_matches(out,want,n,hex) {
    return crypto_unhex(hex,2*n,want,n)==n && crypto_equal(out,want,n);
}

fn test_b3_feed(ctx,msg,n,step) {
    if !crypto_blake3_update(ctx,0,0) {return 0;}
    while n {
        if n<step {step=n;}
        if !crypto_blake3_update(ctx,msg,step) {return 0;}
        n=n-step;
        msg=msg+step;
    }
    return crypto_blake3_update(ctx,0,0);
}

fn test_b3_hash(ctx,msg,n,out,want,hex) {
    store8(out+32,0xad);
    if !crypto_blake3(msg,n,out) || !test_b3_matches(out,want,32,hex) {return 0;}
    // End updates at full blocks, full chunks and non-aligned offsets.
    let step=64;
    let pass=0;
    while pass<3 {
        cr_fill(out,0,32);
        if !crypto_blake3_init(ctx) || !test_b3_feed(ctx,msg,n,step)
            || !crypto_blake3_final(ctx,out) || !crypto_equal(out,want,32) {return 0;}
        step=1024;
        if pass==1 {
            step=71;
            if n<=1025 {step=1;}
        }
        pass=pass+1;
    }
    return load8(out-1)==0x5a && load8(out+32)==0xad;
}

fn test_b3_xof(ctx,msg,n,out,want,mode,hex) {
    let key="whats the Elvish word for friend";
    let context="BLAKE3 2019-12-27 16:29:52 test vectors context";
    store8(out+131,0xad);
    if mode==0 {
        if !crypto_blake3_xof(msg,n,out,131) || !crypto_blake3_init(ctx) {return 0;}
    } else if mode==1 {
        if !crypto_blake3_keyed_xof(key,msg,n,out,131) || !crypto_blake3_init_keyed(ctx,key) {return 0;}
    } else {
        if !crypto_blake3_derive_key(context,47,msg,n,out,131)
            || !crypto_blake3_init_derive_key(ctx,context,47) {return 0;}
    }
    if !test_b3_matches(out,want,131,hex) {return 0;}
    if mode==1 {
        cr_fill(out,0,32);
        if !crypto_blake3_keyed(key,msg,n,out) || !crypto_equal(out,want,32) {return 0;}
    }
    cr_fill(out,0,131);
    if !test_b3_feed(ctx,msg,n,1023) || !crypto_blake3_squeeze(ctx,out,63)
        || !crypto_blake3_squeeze(ctx,out+63,1) || !crypto_blake3_squeeze(ctx,0,0)
        || !crypto_blake3_squeeze(ctx,out+64,1) || !crypto_blake3_final_xof(ctx,out+65,66)
        || !crypto_equal(out,want,131) {return 0;}
    return load8(out-1)==0x5a && load8(out+131)==0xad;
}

// BLAKE3 official test-vector input, key and context. Digests (including
// the extra boundary lengths) checked with the reference implementation.
// Cases around powers of two exercise carries into a new tree level. The
// non-powers of two also need an ordered final fold of unequal subtrees.
fn test_b3_vectors(ctx,msg,out,want) {
    if !crypto_blake3("abc",3,out) || !test_b3_matches(out,want,32,"6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85") {return 1;}
    if !test_b3_hash(ctx,msg,0,out,want,"af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262") {return 2;}
    if !test_b3_hash(ctx,msg,1,out,want,"2d3adedff11b61f14c886e35afa036736dcd87a74d27b5c1510225d0f592e213") {return 3;}
    if !test_b3_hash(ctx,msg,63,out,want,"e9bc37a594daad83be9470df7f7b3798297c3d834ce80ba85d6e207627b7db7b") {return 4;}
    if !test_b3_hash(ctx,msg,64,out,want,"4eed7141ea4a5cd4b788606bd23f46e212af9cacebacdc7d1f4c6dc7f2511b98") {return 5;}
    if !test_b3_hash(ctx,msg,65,out,want,"de1e5fa0be70df6d2be8fffd0e99ceaa8eb6e8c93a63f2d8d1c30ecb6b263dee") {return 6;}
    if !test_b3_hash(ctx,msg,127,out,want,"d81293fda863f008c09e92fc382a81f5a0b4a1251cba1634016a0f86a6bd640d") {return 7;}
    if !test_b3_hash(ctx,msg,128,out,want,"f17e570564b26578c33bb7f44643f539624b05df1a76c81f30acd548c44b45ef") {return 8;}
    if !test_b3_hash(ctx,msg,129,out,want,"683aaae9f3c5ba37eaaf072aed0f9e30bac0865137bae68b1fde4ca2aebdcb12") {return 9;}
    if !test_b3_hash(ctx,msg,1023,out,want,"10108970eeda3eb932baac1428c7a2163b0e924c9a9e25b35bba72b28f70bd11") {return 10;}
    if !test_b3_hash(ctx,msg,1024,out,want,"42214739f095a406f3fc83deb889744ac00df831c10daa55189b5d121c855af7") {return 11;}
    if !test_b3_hash(ctx,msg,1025,out,want,"d00278ae47eb27b34faecf67b4fe263f82d5412916c1ffd97c8cb7fb814b8444") {return 12;}
    if !test_b3_hash(ctx,msg,2047,out,want,"58830fbf51a4423c573b164471690570e544cfe793bead46225664796b4b1467") {return 13;}
    if !test_b3_hash(ctx,msg,2048,out,want,"e776b6028c7cd22a4d0ba182a8bf62205d2ef576467e838ed6f2529b85fba24a") {return 14;}
    if !test_b3_hash(ctx,msg,2049,out,want,"5f4d72f40d7a5f82b15ca2b2e44b1de3c2ef86c426c95c1af0b6879522563030") {return 15;}
    if !test_b3_hash(ctx,msg,3071,out,want,"38955dc63aa8e2f7af9e3abf3be7435d91814bb0a511df7f0dd465dfcc6d7275") {return 16;}
    if !test_b3_hash(ctx,msg,3072,out,want,"b98cb0ff3623be03326b373de6b9095218513e64f1ee2edd2525c7ad1e5cffd2") {return 17;}
    if !test_b3_hash(ctx,msg,3073,out,want,"7124b49501012f81cc7f11ca069ec9226cecb8a2c850cfe644e327d22d3e1cd3") {return 18;}
    if !test_b3_hash(ctx,msg,4095,out,want,"0cdbdde4d038f0509412a5d1c3b1fb767d5e8c8a0eb2aae963fd36d1f544791a") {return 19;}
    if !test_b3_hash(ctx,msg,4096,out,want,"015094013f57a5277b59d8475c0501042c0b642e531b0a1c8f58d2163229e969") {return 20;}
    if !test_b3_hash(ctx,msg,4097,out,want,"9b4052b38f1c5fc8b1f9ff7ac7b27cd242487b3d890d15c96a1c25b8aa0fb995") {return 21;}
    if !test_b3_hash(ctx,msg,5120,out,want,"9cadc15fed8b5d854562b26a9536d9707cadeda9b143978f319ab34230535833") {return 22;}
    if !test_b3_hash(ctx,msg,6144,out,want,"3e2e5b74e048f3add6d21faab3f83aa44d3b2278afb83b80b3c35164ebeca205") {return 23;}
    if !test_b3_hash(ctx,msg,7168,out,want,"61da957ec2499a95d6b8023e2b0e604ec7f6b50e80a9678b89d2628e99ada77a") {return 24;}
    if !test_b3_hash(ctx,msg,8191,out,want,"bae8dc916e8643c6cf024097237cde1cba35c05b5d84c02834cb6b886edb76d9") {return 25;}
    if !test_b3_hash(ctx,msg,8192,out,want,"aae792484c8efe4f19e2ca7d371d8c467ffb10748d8a5a1ae579948f718a2a63") {return 26;}
    if !test_b3_hash(ctx,msg,8193,out,want,"bab6c09cb8ce8cf459261398d2e7aef35700bf488116ceb94a36d0f5f1b7bc3b") {return 27;}
    if !test_b3_hash(ctx,msg,16384,out,want,"f875d6646de28985646f34ee13be9a576fd515f76b5b0a26bb324735041ddde4") {return 28;}
    if !test_b3_hash(ctx,msg,16385,out,want,"1dabe216be2578830263b049de1639f39f05a4da616b9b78c7a5e4e41662fd1f") {return 29;}
    if !test_b3_hash(ctx,msg,31744,out,want,"62b6960e1a44bcc1eb1a611a8d6235b6b4b78f32e7abc4fb4c6cdcce94895c47") {return 30;}
    if !test_b3_hash(ctx,msg,31745,out,want,"5c80ce0c3bbe9a6f432a1c6c2ccbde45923d23249386988a30f512d23919eb98") {return 31;}
    if !test_b3_hash(ctx,msg,65535,out,want,"de7d0f4c044c56f56e0c5f7ab247be9491c4520e8688f0f0d25406f46fdfbd03") {return 32;}
    if !test_b3_hash(ctx,msg,65536,out,want,"68d647e619a930e7b1082f74f334b0c65a315725569bdc123f0ee11881717bfe") {return 33;}
    if !test_b3_hash(ctx,msg,65537,out,want,"7c99f9840a73dfcb6e5bfe4ff6d1558acab7e015640790c26411818bdbe17eca") {return 34;}
    if !test_b3_hash(ctx,msg,102400,out,want,"bc3e3d41a1146b069abffad3c0d44860cf664390afce4d9661f7902e7943e085") {return 35;}
    return 0;
}

// 131 output bytes require a partial third ROOT block.
fn test_b3_xof_vectors(ctx,msg,out,want) {
    if !test_b3_xof(ctx,msg,0,out,want,0,
        "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262e00f03e7b69af26b7faaf09fcd333050338ddfe085b8cc869ca98b206c08243a26f5487789e8f660afe6c99ef9e0c52b92e7393024a80459cf91f476f9ffdbda7001c22e159b402631f277ca96f2defdf1078282314e763699a31c5363165421cce14d") {return 40;}
    if !test_b3_xof(ctx,msg,0,out,want,1,
        "92b2b75604ed3c761f9d6f62392c8a9227ad0ea3f09573e783f1498a4ed60d26b18171a2f22a4b94822c701f107153dba24918c4bae4d2945c20ece13387627d3b73cbf97b797d5e59948c7ef788f54372df45e45e4293c7dc18c1d41144a9758be58960856be1eabbe22c2653190de560ca3b2ac4aa692a9210694254c371e851bc8f") {return 41;}
    if !test_b3_xof(ctx,msg,0,out,want,2,
        "2cc39783c223154fea8dfb7c1b1660f2ac2dcbd1c1de8277b0b0dd39b7e50d7d905630c8be290dfcf3e6842f13bddd573c098c3f17361f1f206b8cad9d088aa4a3f746752c6b0ce6a83b0da81d59649257cdf8eb3e9f7d4998e41021fac119deefb896224ac99f860011f73609e6e0e4540f93b273e56547dfd3aa1a035ba6689d89a0") {return 42;}
    if !test_b3_xof(ctx,msg,1024,out,want,0,
        "42214739f095a406f3fc83deb889744ac00df831c10daa55189b5d121c855af71cf8107265ecdaf8505b95d8fcec83a98a6a96ea5109d2c179c47a387ffbb404756f6eeae7883b446b70ebb144527c2075ab8ab204c0086bb22b7c93d465efc57f8d917f0b385c6df265e77003b85102967486ed57db5c5ca170ba441427ed9afa684e") {return 43;}
    if !test_b3_xof(ctx,msg,1024,out,want,1,
        "75c46f6f3d9eb4f55ecaaee480db732e6c2105546f1e675003687c31719c7ba4a78bc838c72852d4f49c864acb7adafe2478e824afe51c8919d06168414c265f298a8094b1ad813a9b8614acabac321f24ce61c5a5346eb519520d38ecc43e89b5000236df0597243e4d2493fd626730e2ba17ac4d8824d09d1a4a8f57b8227778e2de") {return 44;}
    if !test_b3_xof(ctx,msg,1024,out,want,2,
        "7356cd7720d5b66b6d0697eb3177d9f8d73a4a5c5e968896eb6a6896843027066c23b601d3ddfb391e90d5c8eccdef4ae2a264bce9e612ba15e2bc9d654af1481b2e75dbabe615974f1070bba84d56853265a34330b4766f8e75edd1f4a1650476c10802f22b64bd3919d246ba20a17558bc51c199efdec67e80a227251808d8ce5bad") {return 45;}
    if !test_b3_xof(ctx,msg,1025,out,want,0,
        "d00278ae47eb27b34faecf67b4fe263f82d5412916c1ffd97c8cb7fb814b8444f4c4a22b4b399155358a994e52bf255de60035742ec71bd08ac275a1b51cc6bfe332b0ef84b409108cda080e6269ed4b3e2c3f7d722aa4cdc98d16deb554e5627be8f955c98e1d5f9565a9194cad0c4285f93700062d9595adb992ae68ff12800ab67a") {return 46;}
    if !test_b3_xof(ctx,msg,1025,out,want,1,
        "357dc55de0c7e382c900fd6e320acc04146be01db6a8ce7210b7189bd664ea69362396b77fdc0d2634a552970843722066c3c15902ae5097e00ff53f1e116f1cd5352720113a837ab2452cafbde4d54085d9cf5d21ca613071551b25d52e69d6c81123872b6f19cd3bc1333edf0c52b94de23ba772cf82636cff4542540a7738d5b930") {return 47;}
    if !test_b3_xof(ctx,msg,1025,out,want,2,
        "effaa245f065fbf82ac186839a249707c3bddf6d3fdda22d1b95a3c970379bcb5d31013a167509e9066273ab6e2123bc835b408b067d88f96addb550d96b6852dad38e320b9d940f86db74d398c770f462118b35d2724efa13da97194491d96dd37c3c09cbef665953f2ee85ec83d88b88d11547a6f911c8217cca46defa2751e7f3ad") {return 48;}
    if !test_b3_xof(ctx,msg,7169,out,want,0,
        "a003fc7a51754a9b3c7fae0367ab3d782dccf28855a03d435f8cfe74605e781798a8b20534be1ca9eb2ae2df3fae2ea60e48c6fb0b850b1385b5de0fe460dbe9d9f9b0d8db4435da75c601156df9d047f4ede008732eb17adc05d96180f8a73548522840779e6062d643b79478a6e8dbce68927f36ebf676ffa7d72d5f68f050b119c8") {return 49;}
    if !test_b3_xof(ctx,msg,7169,out,want,1,
        "ed9b1a922c046fdb3d423ae34e143b05ca1bf28b710432857bf738bcedbfa5113c9e28d72fcbfc020814ce3f5d4fc867f01c8f5b6caf305b3ea8a8ba2da3ab69fabcb438f19ff11f5378ad4484d75c478de425fb8e6ee809b54eec9bdb184315dc856617c09f5340451bf42fd3270a7b0b6566169f242e533777604c118a6358250f54") {return 50;}
    if !test_b3_xof(ctx,msg,7169,out,want,2,
        "554b0a5efea9ef183f2f9b931b7497995d9eb26f5c5c6dad2b97d62fc5ac31d99b20652c016d88ba2a611bbd761668d5eda3e568e940faae24b0d9991c3bd25a65f770b89fdcadabcb3d1a9c1cb63e69721cacf1ae69fefdcef1e3ef41bc5312ccc17222199e47a26552c6adc460cf47a72319cb5039369d0060eaea59d6c65130f1dd") {return 51;}
    if !test_b3_xof(ctx,msg,31744,out,want,0,
        "62b6960e1a44bcc1eb1a611a8d6235b6b4b78f32e7abc4fb4c6cdcce94895c47860cc51f2b0c28a7b77304bd55fe73af663c02d3f52ea053ba43431ca5bab7bfea2f5e9d7121770d88f70ae9649ea713087d1914f7f312147e247f87eb2d4ffef0ac978bf7b6579d57d533355aa20b8b77b13fd09748728a5cc327a8ec470f4013226f") {return 52;}
    if !test_b3_xof(ctx,msg,31744,out,want,1,
        "efa53b389ab67c593dba624d898d0f7353ab99e4ac9d42302ee64cbf9939a4193a7258db2d9cd32a7a3ecfce46144114b15c2fcb68a618a976bd74515d47be08b628be420b5e830fade7c080e351a076fbc38641ad80c736c8a18fe3c66ce12f95c61c2462a9770d60d0f77115bbcd3782b593016a4e728d4c06cee4505cb0c08a42ec") {return 53;}
    if !test_b3_xof(ctx,msg,31744,out,want,2,
        "39772aef80e0ebe60596361e45b061e8f417429d529171b6764468c22928e28e9759adeb797a3fbf771b1bcea30150a020e317982bf0d6e7d14dd9f064bc11025c25f31e81bd78a921db0174f03dd481d30e93fd8e90f8b2fee209f849f2d2a52f31719a490fb0ba7aea1e09814ee912eba111a9fde9d5c274185f7bae8ba85d300a2b") {return 54;}
    if !crypto_blake3_derive_key(msg,1025,msg+1025,1536,out,64)
        || !test_b3_matches(out,want,64,"f9785754c6ae88894789e700ef86024fa255784e8665d092643259ae651ce30cb30af28b2a8fdf4faf87a1b3d6a700b2cf3be6d23b7950a6d6713482cca7367d") {return 55;}
    return 0;
}

// Set a block-aligned XOF position directly, then use ordinary streaming
// reads across the 32-bit block counter and signed byte count boundaries.
// Reference: blake3_hasher_finalize_seek for the message "abc".
fn test_b3_high_counters(ctx,out,want) {
    if !crypto_blake3_init(ctx) || !crypto_blake3_update(ctx,"abc",3)
        || !crypto_blake3_squeeze(ctx,0,0) {return 71;}
    store64(ctx+8,0x3fffffffc0);
    if !crypto_blake3_squeeze(ctx,out,80) || !test_b3_matches(out,want,80,
        "f81bb957bcfb76f31a97383b9af4068306311ad294c33754ae442d68a81554aee55cf0e53f3fa1879504d4f60157f11d5e59880e196946066300116a459bbbb227db0cdf9952a2ccff10e83701421d48") {return 72;}
    store64(ctx+8,0x7fffffffffffffc0);
    if !crypto_blake3_squeeze(ctx,out,80) || !test_b3_matches(out,want,80,
        "8c12b9330242c7066df1b80416378d7314705f5a27d15904d66c636a2a91f66ad4a71f25db1230d226c9fd6657f916a95099ab627e3c7d746fdf1e9aebb37b89dedbe30e3192edf00767b54585848deb") {return 73;}
    store64(ctx+8,0xffffffffffffffc0);
    if !crypto_blake3_squeeze(ctx,out,63) || !test_b3_matches(out,want,63,
        "3dfc72f21865e6ef618a817083191edd5a6733fadb5d3bd32746dbad71352754ecb26782fd462f4139a3779cede7f54282345591b595b66b52ef72f23a0258") {return 74;}
    if crypto_blake3_squeeze(ctx,out,1) || !crypto_blake3_final_xof(ctx,0,0) {return 75;}
    return 0;
}

fn test_b3_contracts(ctx,msg,out,want) {
    let size=crypto_blake3_size();
    cr_fill(out,0x5a,160);
    cr_copy(want,out,160);
    if crypto_blake3(msg,-1,out) || crypto_blake3(0,1,out) || crypto_blake3(msg,1,0)
        || crypto_blake3(0x7fffffffffffffff,1,out) || crypto_blake3(out,32,out+31)
        || crypto_blake3_xof(msg,1,out,-1) || crypto_blake3_xof(out+1,1,out,2)
        || crypto_blake3_keyed(0,msg,1,out) || crypto_blake3_keyed(out+31,0,0,out)
        || crypto_blake3_derive_key(out+31,1,msg,1,out,32) || !crypto_equal(out,want,160) {return 60;}
    if !crypto_blake3_xof(0,0,0,0) || !crypto_blake3_derive_key(0,0,0,0,0,0) {return 61;}
    if crypto_blake3_init(0) || crypto_blake3_init(0x7fffffffffffffff)
        || !crypto_blake3_init(ctx) || !crypto_blake3_update(ctx,"abc",3) {return 62;}
    cr_copy(want,ctx,size);
    if crypto_blake3_init_keyed(ctx,0) || crypto_blake3_init_keyed(ctx,ctx+size-1)
        || crypto_blake3_init_derive_key(ctx,0,1) || crypto_blake3_init_derive_key(ctx,ctx,1)
        || crypto_blake3_update(ctx,ctx+size-1,2) || crypto_blake3_update(ctx,0,1)
        || crypto_blake3_update(ctx,msg,-1) || crypto_blake3_squeeze(ctx,ctx,1)
        || crypto_blake3_final(ctx,0) || crypto_blake3_final_xof(ctx,out,-1)
        || !crypto_equal(ctx,want,size) {return 63;}
    if !crypto_blake3_squeeze(ctx,0,0) || crypto_blake3_update(ctx,msg,1)
        || !crypto_blake3_final(ctx,out) || !test_b3_matches(out,want,32,
        "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85") {return 64;}
    cr_fill(want,0,size);
    if !crypto_equal(ctx,want,size) || crypto_blake3_update(ctx,0,0)
        || crypto_blake3_final(ctx,out) || crypto_blake3_squeeze(ctx,out,1) {return 65;}
    if !crypto_blake3_init_keyed(ctx,msg) || !crypto_blake3_update(ctx,msg+32,4097)
        || !crypto_blake3_final_xof(ctx,0,0) || !crypto_equal(ctx,want,size) {return 66;}

    // Synthetic unsigned count at the limit. Reject the next byte before
    // touching the chunk stack, output cache, or caller's output.
    if !crypto_blake3_init(ctx) {return 67;}
    store64(ctx+8,-1);
    cr_copy(want,ctx,size);
    if crypto_blake3_update(ctx,msg,1) || !crypto_equal(ctx,want,size) {return 68;}
    if !crypto_blake3_init(ctx) || !crypto_blake3_squeeze(ctx,0,0) {return 69;}
    store64(ctx+8,-1);
    store8(out,0x5a);
    cr_copy(want,ctx,size);
    if crypto_blake3_squeeze(ctx,out,1) || load8(out)!=0x5a || !crypto_equal(ctx,want,size) {return 70;}
    return 0;
}

fn main() {
    let size=crypto_blake3_size();
    let mem=cr_alloc(2*size+102600);
    if !mem {return 90;}
    cr_fill(mem,0x5a,2*size+102600);
    let ctx=mem+1;
    let msg=ctx+size+2;
    let out=msg+102402;
    let want=out+160;
    let i=0;
    while i<102400 {store8(msg+i,i%251);i=i+1;}
    let result=test_b3_vectors(ctx,msg,out,want);
    if !result {result=test_b3_xof_vectors(ctx,msg,out,want);}
    if !result {result=test_b3_high_counters(ctx,out,want);}
    if !result {result=test_b3_contracts(ctx,msg,out,want);}
    if load8(ctx-1)!=0x5a || load8(ctx+size)!=0x5a {result=91;}
    cr_free(mem,2*size+102600);
    return result;
}
