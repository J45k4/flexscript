import "../chacha.flex";

fn test_chacha_hex(dst,n,hex) {
    return crypto_unhex(hex,2*n,dst,n)==n;
}

fn test_chacha_pattern(dst,n,step,bias) {
    let i=0;
    while i<n {
        store8(dst+i,step*i+bias);
        i=i+1;
    }
    return dst;
}

fn test_chacha_stream(buf,msg) {
    let key=buf;
    let nonce=buf+32;
    let out=buf+49;
    let want=buf+177;
    // RFC 8439 sections 2.1.1, 2.3.2 and 2.4.2.
    cr_store32le(out,0x11111111);
    cr_store32le(out+4,0x01020304);
    cr_store32le(out+8,0x9b8d6f43);
    cr_store32le(out+12,0x01234567);
    cr_chacha_quarter(out,out+4,out+8,out+12);
    if cr_load32le(out)!=0xea2a92f4 || cr_load32le(out+4)!=0xcb1cf8ce {return 1;}
    if cr_load32le(out+8)!=0x4581472e || cr_load32le(out+12)!=0x5881c4bb {return 2;}
    test_chacha_pattern(key,32,1,0);
    if !test_chacha_hex(nonce,12,"000000090000004a00000000") {return 3;}
    if !test_chacha_hex(want,64,"10f1e7e4d13b5915500fdd1fa32071c4c7d1f4c733c068030422aa9ac3d46c4ed2826446079faa0914c2d705d98b02a2b5129cd1de164eb9cbd083e8a2503c4e") {return 4;}
    cr_fill(out,0,64);
    if !crypto_chacha20_xor(key,nonce,1,out,64,out) || !crypto_equal(out,want,64) {return 5;}
    store8(nonce+3,0);
    if !test_chacha_hex(want,114,"6e2e359a2568f98041ba0728dd0d6981e97e7aec1d4360c20a27afccfd9fae0bf91b65c5524733ab8f593dabcd62b3571639d624e65152ab8f530c359f0861d807ca0dbf500d6a6156a38e088a22b65e52bc514d16ccf806818ce91ab77937365af90bbf74a35be6b40b8eedf2785e42874d") {return 6;}
    if !crypto_chacha20_xor(key,nonce,1,msg,114,out) || !crypto_equal(out,want,114) {return 7;}
    if !crypto_chacha20_xor(key,nonce,1,out,114,out) || !crypto_equal(out,msg,114) {return 8;}
    // Last block at the largest counter, from libsodium's IETF stream API.
    cr_fill(key,0,44);
    cr_fill(out,0,65);
    if !test_chacha_hex(want,64,"ace4cd09e294d1912d4ad205d06f95d9c2f2bfcf453e8753f128765b62215f4d92c74f2f626c6a640c0b1284d839ec81f1696281dafc3e684593937023b58b1d") {return 9;}
    if !crypto_chacha20_xor(key,nonce,0xffffffff,out,64,out) || !crypto_equal(out,want,64) {return 10;}
    if crypto_chacha20_xor(key,nonce,0xffffffff,out,65,out) || !crypto_equal(out,want,64) {return 11;}
    if !crypto_chacha20_xor(key,nonce,0xffffffff,0,0,0) {return 12;}
    if crypto_chacha20_xor(key,nonce,0x100000000,0,0,0) || crypto_chacha20_xor(key,nonce,-1,0,0,0) {return 13;}
    if !cr_chacha_fits(1,274877906880) || cr_chacha_fits(1,274877906881) {return 14;}
    if !cr_chacha_fits(0,274877906944) || cr_chacha_fits(0,274877906945) {return 15;}
    return 0;
}

fn test_chacha_poly(buf) {
    let key=buf;
    let msg=buf+33;
    let tag=buf+1060;
    let want=buf+1076;
    // RFC 8439 section 2.5.2.
    if !test_chacha_hex(key,32,"85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b") {return 16;}
    if !test_chacha_hex(want,16,"a8061dc1305136c6c22b8baf0c0127a9") {return 17;}
    if !crypto_poly1305(key,"Cryptographic Forum Research Group",34,tag) || !crypto_equal(tag,want,16) {return 18;}
    if !crypto_poly1305(key,0,0,tag) || !crypto_equal(tag,key+16,16) {return 19;}
    // For r=1, s=0 the two full blocks sum to p-1, p, p+1 respectively.
    cr_fill(key,0,32);
    store8(key,1);
    cr_fill(msg,255,32);
    store8(msg+16,251);
    cr_fill(want,255,16);
    store8(want,250);
    if !crypto_poly1305(key,msg,32,tag) || !crypto_equal(tag,want,16) {return 20;}
    store8(msg+16,252);
    cr_fill(want,0,16);
    if !crypto_poly1305(key,msg,32,tag) || !crypto_equal(tag,want,16) {return 21;}
    store8(msg+16,253);
    store8(want,1);
    if !crypto_poly1305(key,msg,32,tag) || !crypto_equal(tag,want,16) {return 22;}
    // All-ones input stresses clamping, carries and a wrapping 128-bit pad.
    cr_fill(key,255,32);
    cr_fill(msg,255,1024);
    if !test_chacha_hex(want,16,"25d4926a53bb480da228ec61e0a31a38") {return 23;}
    if !crypto_poly1305(key,msg,1024,tag) || !crypto_equal(tag,want,16) {return 24;}
    return 0;
}

// Check each corrupted input with a separate output buffer and in place.
fn test_chacha_reject(key,nonce,aad,an,cipher,n,tag,scratch) {
    let save=scratch+128;
    let guard=scratch+256;
    cr_copy(save,cipher,n);
    cr_fill(guard,0xa5,n);
    cr_fill(scratch,0xa5,n);
    if crypto_chacha20poly1305_open(key,nonce,aad,an,cipher,n,tag,scratch) {return 0;}
    if !crypto_equal(scratch,guard,n) || !crypto_equal(cipher,save,n) {return 0;}
    if crypto_chacha20poly1305_open(key,nonce,aad,an,cipher,n,tag,cipher) {return 0;}
    return crypto_equal(cipher,save,n);
}

fn test_chacha_aead(buf,msg) {
    let key=buf;
    let nonce=buf+32;
    let aad=buf+44;
    let cipher=buf+57;
    let tag=cipher+114;
    let want=buf+200;
    let out=buf+337;
    // RFC 8439 section 2.8.2, with adjacent ciphertext and detached tag.
    test_chacha_pattern(key,32,1,0x80);
    if !test_chacha_hex(nonce,12,"070000004041424344454647") {return 25;}
    if !test_chacha_hex(aad,12,"50515253c0c1c2c3c4c5c6c7") {return 26;}
    if !test_chacha_hex(want,130,"d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc3ff4def08e4b7a9de576d26586cec64b61161ae10b594f09e26a7e902ecbd0600691") {return 27;}
    if !crypto_chacha20poly1305_seal(key,nonce,aad,12,msg,114,cipher,tag) || !crypto_equal(cipher,want,130) {return 28;}
    if !crypto_chacha20poly1305_open(key,nonce,aad,12,cipher,114,tag,out) || !crypto_equal(out,msg,114) {return 29;}
    let i=0;
    while i<16 {
        store8(tag+i,load8(tag+i)^1);
        if !test_chacha_reject(key,nonce,aad,12,cipher,114,tag,out) {return 30;}
        store8(tag+i,load8(tag+i)^1);
        i=i+1;
    }
    i=0;
    while i<4 {
        let changed=key;
        if i==1 {changed=nonce+11;}
        if i==2 {changed=aad+11;}
        if i==3 {changed=cipher+113;}
        store8(changed,load8(changed)^128);
        if !test_chacha_reject(key,nonce,aad,12,cipher,114,tag,out) {return 31;}
        store8(changed,load8(changed)^128);
        i=i+1;
    }
    if !test_chacha_reject(key,nonce,aad,11,cipher,114,tag,out) {return 32;}
    if !test_chacha_reject(key,nonce,aad,12,cipher,113,tag,out) {return 33;}
    if !crypto_chacha20poly1305_open(key,nonce,aad,12,cipher,114,tag,cipher) || !crypto_equal(cipher,msg,114) {return 34;}
    if !crypto_chacha20poly1305_seal(key,nonce,aad,12,cipher,114,cipher,tag) || !crypto_equal(cipher,want,130) {return 35;}
    cr_fill(key,0,44);
    if !test_chacha_hex(want,16,"4eb972c9a8fb3a1b382bb4d36f5ffad1") {return 36;}
    if !crypto_chacha20poly1305_seal(key,nonce,0,0,0,0,0,tag) || !crypto_equal(tag,want,16) {return 37;}
    if !crypto_chacha20poly1305_open(key,nonce,0,0,0,0,tag,0) {return 38;}
    store8(tag,load8(tag)^1);
    if crypto_chacha20poly1305_open(key,nonce,0,0,0,0,tag,0) {return 39;}
    return 0;
}

// AEAD and standalone Poly1305 tags from Python cryptography, independently
// checked with libsodium. Vary both lengths around the padding boundaries.
fn test_chacha_case(buf,index,an,n,aead_hex,poly_hex) {
    let key=test_chacha_pattern(buf+1,32,17,11+index);
    let nonce=test_chacha_pattern(buf+33,12,3,7);
    let aad=test_chacha_pattern(buf+65,an,29,131);
    let msg=test_chacha_pattern(buf+321,n,37,241);
    let out=buf+4609;
    let tag=buf+8731;
    let want=buf+8768;
    cr_fill(out-1,0x5a,n+2);
    cr_fill(tag-1,0x96,18);
    if !test_chacha_hex(want,16,aead_hex) {return 0;}
    if !crypto_chacha20poly1305_seal(key,nonce,aad,an,msg,n,out,tag) || !crypto_equal(tag,want,16) {return 0;}
    if load8(out-1)!=0x5a || load8(out+n)!=0x5a || load8(tag-1)!=0x96 || load8(tag+16)!=0x96 {return 0;}
    if !crypto_chacha20poly1305_open(key,nonce,aad,an,out,n,tag,out) || !crypto_equal(out,msg,n) {return 0;}
    if load8(out-1)!=0x5a || load8(out+n)!=0x5a {return 0;}
    if !test_chacha_hex(want,16,poly_hex) || !crypto_poly1305(key,msg,n,tag) {return 0;}
    return crypto_equal(tag,want,16) && load8(tag-1)==0x96 && load8(tag+16)==0x96;
}

fn test_chacha_boundaries(buf) {
    if !test_chacha_case(buf,0,0,0,"5e3eac15996f93fec53febf5196985dd","1b2c3d4e5f708192a3b4c5d6e7f8091a") {return 40;}
    if !test_chacha_case(buf,1,0,1,"a88ec7abcbd5b491ed256c045eb14685","8191c4c7cd5d9144ff295ed14ff62a5d") {return 41;}
    if !test_chacha_case(buf,2,1,0,"ba97a8394e9767e1e806b94ecd51c87e","1d2e3f5061728394a5b6c7d8e9fa0b1c") {return 42;}
    if !test_chacha_case(buf,3,15,15,"7460789f86782ef1555742d79d435478","1a11938e2d55b1951deef3d6d1bd9591") {return 43;}
    if !test_chacha_case(buf,4,16,16,"6382484212a6b851272f4088c0a2798b","b6f27f418217341ac0611c7d12f535b4") {return 44;}
    if !test_chacha_case(buf,5,17,17,"42d8e426f6341eb771a62d0defe91f46","24bc70011125d7f2bf61e905bd290f42") {return 45;}
    if !test_chacha_case(buf,6,31,63,"3722932beec0c47094c88beaab3b0766","83e1321e95d170c746459f2dd4bd1d56") {return 46;}
    if !test_chacha_case(buf,7,32,64,"b47e8540836243c70db2d49c5cb63f98","99a04e8d2a8fc5cbf7189e41d70c7f3e") {return 47;}
    if !test_chacha_case(buf,8,33,65,"37aa1c12167600922d6dd9eed93c8224","608b75028c034f9be3fa6fd219ff7e38") {return 48;}
    if !test_chacha_case(buf,9,65,127,"4253fc356895c697d8c7266e5b6e24aa","6f219d9cb5235b98d1be2e44cf33e3e3") {return 49;}
    if !test_chacha_case(buf,10,127,128,"62b3ab065a7c28f61053f0020ac4431f","5a61ce8d8a62cd2fbe5767ede466dd8f") {return 50;}
    if !test_chacha_case(buf,11,128,129,"fc653ef9f0058051ce3b9513d949bba7","10461f20d890c8934cd1c6d18404909a") {return 51;}
    if !test_chacha_case(buf,12,129,257,"f89cf224099aa2ec873af2d8fab25f47","ea9fcd37ada35d81a17c45153f417a4a") {return 52;}
    if !test_chacha_case(buf,13,256,1024,"6e7ee3239a5e09336c65177acd6d4b4a","aa36c17159bc4c7b433509e4c0b6cb74") {return 53;}
    if !test_chacha_case(buf,14,17,4097,"a828d9dbf63c15d0d8df334f87a19abb","5b527c55d1b08b725d4f829a90580b9b") {return 54;}
    return 0;
}

fn test_chacha_malformed(buf) {
    let key=buf;
    let nonce=buf+32;
    let aad=buf+48;
    let msg=buf+80;
    let out=buf+160;
    let tag=buf+240;
    let save=buf+256;
    test_chacha_pattern(buf,256,71,9);
    cr_copy(save,buf,256);
    if crypto_chacha20poly1305_seal(0,nonce,aad,16,msg,64,out,tag) {return 55;}
    if crypto_chacha20poly1305_seal(key,0,aad,16,msg,64,out,tag) {return 56;}
    if crypto_chacha20poly1305_seal(key,nonce,0,16,msg,64,out,tag) {return 57;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,-1,msg,64,out,tag) {return 58;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,0,64,out,tag) {return 59;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,-1,out,tag) {return 60;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,0,tag) {return 61;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,out,0) {return 62;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,msg+1,tag) {return 63;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,msg-1,tag) {return 64;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,key,tag) {return 65;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,8,nonce,tag) {return 66;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,8,aad+15,tag) {return 67;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,out,out+63) {return 68;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,out,msg+63) {return 69;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,out,key) {return 70;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,out,aad) {return 71;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,64,out,nonce) {return 72;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,0x7fffffffffffffff,msg,64,out,tag) {return 73;}
    if crypto_chacha20poly1305_seal(key,nonce,aad,16,msg,274877906881,msg,buf+64) {return 74;}
    if crypto_chacha20poly1305_open(key,nonce,0,0,msg,274877906881,buf+64,msg) {return 75;}
    if crypto_chacha20poly1305_open(key,nonce,aad,16,msg,64,0,out) {return 76;}
    if crypto_chacha20poly1305_open(key,nonce,aad,16,msg,64,tag,msg+1) {return 77;}
    if crypto_chacha20poly1305_open(key,nonce,aad,16,msg,64,tag,0) {return 78;}
    if crypto_chacha20poly1305_open(key,nonce,aad,16,msg,64,0x7ffffffffffffff0,out) {return 79;}
    if crypto_poly1305(0,msg,64,tag) || crypto_poly1305(key,0,1,tag) || crypto_poly1305(key,msg,64,0) {return 80;}
    if crypto_poly1305(key,msg,-1,tag) || crypto_poly1305(key,msg,64,msg+1) || crypto_poly1305(key,msg,64,key+31) {return 81;}
    if crypto_chacha20_xor(key,nonce,0,msg,64,msg+1) || crypto_chacha20_xor(key,nonce,0,-1,1,out) {return 82;}
    if !crypto_equal(buf,save,256) {return 83;}
    return 0;
}

fn main() {
    let buf=cr_alloc(8800);
    if !buf {return 100;}
    let msg="Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
    let rc=test_chacha_stream(buf,msg);
    if !rc {rc=test_chacha_poly(buf);}
    if !rc {rc=test_chacha_aead(buf,msg);}
    if !rc {rc=test_chacha_boundaries(buf);}
    if !rc {rc=test_chacha_malformed(buf);}
    cr_free(buf,8800);
    return rc;
}
