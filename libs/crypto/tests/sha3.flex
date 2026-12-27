import "../sha3.flex";

fn test_sha3_matches(p,n,hex) {
    let want=cr_alloc(n);
    if !want {return 0;}
    let ok=crypto_unhex(hex,2*n,want,n)==n && crypto_equal(p,want,n);
    cr_free(want,n);
    return ok;
}

// FIPS 202 sample messages (empty, "abc", 1600 bits of 0xa3), with
// independent hashlib vectors for pattern[i] = i mod 256 near each rate.
// SHAKE samples span the first and second output blocks.
fn test_sha3_vectors(msg,out) {
    cr_fill(msg,0xa3,200);
    if !crypto_sha3_224(0,0,out)
        || !test_sha3_matches(out,28,"6b4e03423667dbb73b6e15454f0eb1abd4597f9a1b078e3f5b5a6bc7") {return 1;}
    if !crypto_sha3_224("abc",3,out)
        || !test_sha3_matches(out,28,"e642824c3f8cf24ad09234ee7d3c766fc9a3a5168d0c94ad73b46fdf") {return 2;}
    if !crypto_sha3_224(msg,200,out)
        || !test_sha3_matches(out,28,"9376816aba503f72f96ce7eb65ac095deee3be4bf9bbc2a1cb7e11e0") {return 3;}
    if !crypto_sha3_256(0,0,out)
        || !test_sha3_matches(out,32,"a7ffc6f8bf1ed76651c14756a061d662f580ff4de43b49fa82d80a4b80f8434a") {return 4;}
    if !crypto_sha3_256("abc",3,out)
        || !test_sha3_matches(out,32,"3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532") {return 5;}
    if !crypto_sha3_256(msg,200,out)
        || !test_sha3_matches(out,32,"79f38adec5c20307a98ef76e8324afbfd46cfd81b22e3973c65fa1bd9de31787") {return 6;}
    if !crypto_sha3_384(0,0,out)
        || !test_sha3_matches(out,48,"0c63a75b845e4f7d01107d852e4c2485c51a50aaaa94fc61995e71bbee983a2ac3713831264adb47fb6bd1e058d5f004") {return 7;}
    if !crypto_sha3_384("abc",3,out)
        || !test_sha3_matches(out,48,"ec01498288516fc926459f58e2c6ad8df9b473cb0fc08c2596da7cf0e49be4b298d88cea927ac7f539f1edf228376d25") {return 8;}
    if !crypto_sha3_384(msg,200,out)
        || !test_sha3_matches(out,48,"1881de2ca7e41ef95dc4732b8f5f002b189cc1e42b74168ed1732649ce1dbcdd76197a31fd55ee989f2d7050dd473e8f") {return 9;}
    if !crypto_sha3_512(0,0,out)
        || !test_sha3_matches(out,64,"a69f73cca23a9ac5c8b567dc185a756e97c982164fe25859e0d1dcc1475c80a615b2123af1f5f94c11e3e9402c3ac558f500199d95b6d3e301758586281dcd26") {return 10;}
    if !crypto_sha3_512("abc",3,out)
        || !test_sha3_matches(out,64,"b751850b1a57168a5693cd924b6b096e08f621827444f70d884f5d0240d2712e10e116e9192af3c91a7ec57647e3934057340b4cf408d5a56592f8274eec53f0") {return 11;}
    if !crypto_sha3_512(msg,200,out)
        || !test_sha3_matches(out,64,"e76dfad22084a8b1467fcf2ffa58361bec7628edf5f3fdc0e4805dc48caeeca81b7c13c30adf52a3659584739a2df46be589c51ca1a4a8416df6545a1ce8ba00") {return 12;}
    if !crypto_shake128(0,0,out,200)
        || !test_sha3_matches(out,200,"7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef263cb1eea988004b93103cfb0aeefd2a686e01fa4a58e8a3639ca8a1e3f9ae57e235b8cc873c23dc62b8d260169afa2f75ab916a58d974918835d25e6a435085b2badfd6dfaac359a5efbb7bcc4b59d538df9a04302e10c8bc1cbf1a0b3a5120ea17cda7cfad765f5623474d368ccca8af0007cd9f5e4c849f167a580b14aabdefaee7eef47cb0fca9767be1fda69419dfb927e9df07348b196691abaeb580b32def58538b8d23f877") {return 13;}
    if !crypto_shake128("abc",3,out,64)
        || !test_sha3_matches(out,64,"5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc844c50af32acd3f2cdd066568706f509bc1bdde58295dae3f891a9a0fca578378") {return 14;}
    if !crypto_shake128(msg,200,out,64)
        || !test_sha3_matches(out,64,"131ab8d2b594946b9c81333f9bb6e0ce75c3b93104fa3469d3917457385da037cf232ef7164a6d1eb448c8908186ad852d3f85a5cf28da1ab6fe343817197846") {return 15;}
    if !crypto_shake256(0,0,out,200)
        || !test_sha3_matches(out,200,"46b9dd2b0ba88d13233b3feb743eeb243fcd52ea62b81b82b50c27646ed5762fd75dc4ddd8c0f200cb05019d67b592f6fc821c49479ab48640292eacb3b7c4be141e96616fb13957692cc7edd0b45ae3dc07223c8e92937bef84bc0eab862853349ec75546f58fb7c2775c38462c5010d846c185c15111e595522a6bcd16cf86f3d122109e3b1fdd943b6aec468a2d621a7c06c6a957c62b54dafc3be87567d677231395f6147293b68ceab7a9e0c58d864e8efde4e1b9a46cbe854713672f5caaae314ed9083dab") {return 16;}
    if !crypto_shake256("abc",3,out,64)
        || !test_sha3_matches(out,64,"483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4") {return 17;}
    if !crypto_shake256(msg,200,out,64)
        || !test_sha3_matches(out,64,"cd8a920ed141aa0407a22d59288652e9d9f1a7ee0c1e7c1ca699424da84a904d2d700caae7396ece96604440577da4f3aa22aeb8857f961c4cd8e06f0ae6610b") {return 18;}
    let i=0;
    while i<350 {store8(msg+i,i);i=i+1;}
    if !crypto_sha3_224(msg,143,out)
        || !test_sha3_matches(out,28,"64d0e8a1be3cf30ef6727b30a6e428f7f068d44634c943d277ad8e7f") {return 19;}
    if !crypto_sha3_224(msg,144,out)
        || !test_sha3_matches(out,28,"5be75e6a08f19913a1d8036c056cc4556b98dc90aeca3f2a0664dedc") {return 20;}
    if !crypto_sha3_224(msg,145,out)
        || !test_sha3_matches(out,28,"90b861ac1b1598459ad8337afa9933ce2f1a6f972c57daf8fc2737e4") {return 21;}
    if !crypto_sha3_256(msg,135,out)
        || !test_sha3_matches(out,32,"fded8fd9d6551c601eeb3b7c6bc5e5cfd8aad1d015b7e9aaa9c9b9475231d5e2") {return 22;}
    if !crypto_sha3_256(msg,136,out)
        || !test_sha3_matches(out,32,"cf3ccff92480a29160c2d38317c430e14749bfee1788106957dfe73f8c4930e5") {return 23;}
    if !crypto_sha3_256(msg,137,out)
        || !test_sha3_matches(out,32,"ce9d7dc90913ee5d92745019479a5352c6d6279bef18ed07dc0a83ee8084daca") {return 24;}
    if !crypto_sha3_384(msg,103,out)
        || !test_sha3_matches(out,48,"1f91ee551ad18f268876d1fc262f137fe196580216c5193819a95ec5222537d2a658dd129c3d8080e65ec7460f1f4704") {return 25;}
    if !crypto_sha3_384(msg,104,out)
        || !test_sha3_matches(out,48,"5b8d0d5cf8b41be507be8fcbfcbdbac3a28eb368d430fed6780aaa78a93a8da4a6c50485949ca344f228be91a96005a3") {return 26;}
    if !crypto_sha3_384(msg,105,out)
        || !test_sha3_matches(out,48,"4a2f0a8f2f1f4cc4605cc2537e0be28cf8b465c30f0a54b494a7128ec54ee4e85706b5e47a5697344d15cbf85680cd40") {return 27;}
    if !crypto_sha3_512(msg,71,out)
        || !test_sha3_matches(out,64,"3ccc850d53a1287af7b4560b2ef0d43eb5d9a80d62a0e9cf1dbc040135921104d4395168e90bfc871773ebb34bca1bd67056e1cc7dc7a48ff7c3167d389f117c") {return 28;}
    if !crypto_sha3_512(msg,72,out)
        || !test_sha3_matches(out,64,"5d63f2bbe971a983ac6847480106e4e1264ee3a0befd79954914e1d86e795b2e18238f12fc5e46cb9cc78efdec610a93647cc04e1c23d8caaa6a58c21dd26c07") {return 29;}
    if !crypto_sha3_512(msg,73,out)
        || !test_sha3_matches(out,64,"921d9b7b2b0f3066a1646dbb058c979cb3925dec0f8c269faaa7f9648e73465ae55ec527257d5d5e1cfdbf5d6799bea1004b6186f5108c74e3b92fe924166558") {return 30;}
    if !crypto_shake128(msg,167,out,32)
        || !test_sha3_matches(out,32,"1e552791cc4e93a0d4a8dc47ae49228c2faa869e40e628f6ace477aec3f1ca7a") {return 31;}
    if !crypto_shake128(msg,168,out,32)
        || !test_sha3_matches(out,32,"f15277eb61c4908d44a2853f3cde071ae2ed7a23461fbe162a1a98cf6875059c") {return 32;}
    if !crypto_shake128(msg,169,out,32)
        || !test_sha3_matches(out,32,"015be3338c986d9846affa0f94b4afc2a76bc289c709e1a596ec9eccf090a773") {return 33;}
    if !crypto_shake256(msg,135,out,32)
        || !test_sha3_matches(out,32,"c45dae624ad8a2f5aa7bac9d7557737fd91c96eedb70a6be5574d57a844eade0") {return 34;}
    if !crypto_shake256(msg,136,out,32)
        || !test_sha3_matches(out,32,"b7ff4073b3f5a8eabd6e17705ca7f6761a31058f9df781a6a47e3a3063b9d67a") {return 35;}
    if !crypto_shake256(msg,137,out,32)
        || !test_sha3_matches(out,32,"01d90952c642a5eb2a8fc9d713f843a45d7ac05132dddcb2efc9bebc27e37bcb") {return 36;}
    return 0;
}

// Exercise every split of a message longer than twice the largest rate.
// For SHAKE, vary both the absorb and squeeze split, including zero and
// exact-rate requests. Guard both sides of the output and use unaligned data.
fn test_sha3_stream(ctx,msg,out,want) {
    let ref224=want;
    let ref256=ref224+28;
    let ref384=ref256+32;
    let ref512=ref384+48;
    let ref128x=ref512+64;
    let ref256x=ref128x+350;
    if !crypto_sha3_224(msg,350,ref224) || !crypto_sha3_256(msg,350,ref256)
        || !crypto_sha3_384(msg,350,ref384) || !crypto_sha3_512(msg,350,ref512)
        || !crypto_shake128(msg,350,ref128x,350) || !crypto_shake256(msg,350,ref256x,350) {return 40;}
    let cut=0;
    while cut<=350 {
        let rest=350-cut;
        if !crypto_sha3_224_init(ctx)
            || !crypto_sha3_224_update(ctx,msg,cut) || !crypto_sha3_224_update(ctx,msg+cut,rest)
            || !crypto_sha3_224_final(ctx,out) || !crypto_equal(out,ref224,28) {return 41;}
        if !crypto_sha3_256_init(ctx)
            || !crypto_sha3_256_update(ctx,msg,cut) || !crypto_sha3_256_update(ctx,msg+cut,rest)
            || !crypto_sha3_256_final(ctx,out) || !crypto_equal(out,ref256,32) {return 42;}
        if !crypto_sha3_384_init(ctx)
            || !crypto_sha3_384_update(ctx,msg,cut) || !crypto_sha3_384_update(ctx,msg+cut,rest)
            || !crypto_sha3_384_final(ctx,out) || !crypto_equal(out,ref384,48) {return 43;}
        if !crypto_sha3_512_init(ctx)
            || !crypto_sha3_512_update(ctx,msg,cut) || !crypto_sha3_512_update(ctx,msg+cut,rest)
            || !crypto_sha3_512_final(ctx,out) || !crypto_equal(out,ref512,64) {return 44;}
        if !crypto_shake128_init(ctx)
            || !crypto_shake128_update(ctx,msg,cut) || !crypto_shake128_update(ctx,msg+cut,rest)
            || !crypto_shake128_squeeze(ctx,out,cut) || !crypto_shake128_final(ctx,out+cut,rest)
            || !crypto_equal(out,ref128x,350) {return 45;}
        if !crypto_shake256_init(ctx)
            || !crypto_shake256_update(ctx,msg,cut) || !crypto_shake256_update(ctx,msg+cut,rest)
            || !crypto_shake256_squeeze(ctx,out,cut) || !crypto_shake256_squeeze(ctx,out+cut,rest)
            || !crypto_shake256_final(ctx,0,0) || !crypto_equal(out,ref256x,350) {return 46;}
        if load8(out-1)!=0x5a || load8(out+350)!=0x5a {return 47;}
        cut=cut+1;
    }
    // The million-'a' vector with only 200 bytes of reusable input.
    cr_fill(msg,97,200);
    if !crypto_sha3_256_init(ctx) {return 48;}
    let i=0;
    while i<5000 {
        if !crypto_sha3_256_update(ctx,msg,200) {return 48;}
        i=i+1;
    }
    if !crypto_sha3_256_final(ctx,out)
        || !test_sha3_matches(out,32,"5c8875ae474a3634ba4fd55ec85bffd661f32aca75c6d699d0cdcb6c115891c1") {return 49;}
    return 0;
}

fn test_sha3_contracts(ctx,msg,out,want) {
    let size=crypto_sha3_256_size();
    if size!=crypto_sha3_224_size() || size!=crypto_sha3_384_size() || size!=crypto_sha3_512_size()
        || size!=crypto_shake128_size() || size!=crypto_shake256_size() {return 50;}
    cr_fill(out,0xa5,350);
    cr_copy(want,out,350);
    if crypto_sha3_256(0,1,out) || crypto_sha3_256(msg,-1,out)
        || crypto_sha3_256(msg,1,0) || crypto_sha3_256(0x7fffffffffffffff,1,out)
        || crypto_sha3_256(out,32,out+31) || crypto_shake128(msg,1,out,-1)
        || crypto_shake256(out+30,10,out,31) || !crypto_equal(out,want,350) {return 51;}
    if !crypto_shake128(0,0,0,0) || !crypto_shake256(msg,5,0,0) {return 52;}

    if crypto_sha3_256_init(0) || crypto_sha3_256_init(0x7fffffffffffffff)
        || !crypto_sha3_256_init(ctx) || !crypto_sha3_256_update(ctx,0,0)
        || !crypto_sha3_256_update(ctx,"abc",3) {return 53;}
    cr_copy(want,ctx,size);
    if crypto_sha3_256_update(ctx,0,1) || crypto_sha3_256_update(ctx,msg,-1)
        || crypto_sha3_256_update(ctx,ctx+size-1,2) || crypto_sha3_256_final(ctx,ctx+size-1)
        || crypto_sha3_256_final(ctx,0) || crypto_shake256_update(ctx,msg,1)
        || crypto_sha3_224_final(ctx,out) || crypto_shake256_squeeze(ctx,out,2)
        || !crypto_equal(ctx,want,size) {return 54;}
    if !crypto_sha3_256_final(ctx,out)
        || !test_sha3_matches(out,32,"3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532")
        || load8(out+32)!=0xa5 {return 55;}
    cr_fill(want,0,size);
    if !crypto_equal(ctx,want,size) || crypto_sha3_256_final(ctx,out)
        || crypto_sha3_256_update(ctx,0,0) {return 56;}
    if !crypto_shake128_init(ctx) || !crypto_shake128_squeeze(ctx,0,0)
        || crypto_shake128_update(ctx,msg,1) || crypto_shake128_squeeze(ctx,ctx,1)
        || crypto_shake128_squeeze(ctx,out,-1) || !crypto_shake128_final(ctx,out,32)
        || !test_sha3_matches(out,32,"7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26")
        || !crypto_equal(ctx,want,size) {return 57;}
    if !crypto_shake256_init(ctx) {return 58;}
    store64(ctx+216,136);
    if crypto_shake256_squeeze(ctx,out,1) || crypto_shake256_update(ctx,msg,1) {return 59;}
    store64(ctx+216,-1);
    if crypto_shake256_final(ctx,out,1) {return 60;}
    return 0;
}

fn main() {
    let size=crypto_sha3_256_size();
    let mem=cr_alloc(size+1700);
    if !mem {return 90;}
    cr_fill(mem,0x5a,size+1700);
    let ctx=mem+1;
    let msg=ctx+size+2;
    let out=msg+400;
    let want=out+400;
    let result=test_sha3_vectors(msg,out);
    if !result {result=test_sha3_stream(ctx,msg,out,want);}
    if !result {result=test_sha3_contracts(ctx,msg,out,want);}
    if load8(ctx-1)!=0x5a || load8(ctx+size)!=0x5a {result=91;}
    cr_free(mem,size+1700);
    return result;
}
