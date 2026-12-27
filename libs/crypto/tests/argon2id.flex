import "../argon2id.flex";

// Keep expected and actual bytes separate. The unaligned output also
// checks that tags use exactly the requested number of bytes.
fn check_argon2id(buf,p,pn,s,sn,m,t,lanes,n,hex) {
    let out=buf+129;
    if crypto_unhex(hex,2*n,buf,128)!=n {return 0;}
    cr_fill(out-1,0x5a,n+2);
    if !crypto_argon2id(p,pn,s,sn,m,t,lanes,out,n) {return 0;}
    return crypto_equal(out,buf,n) && load8(out-1)==0x5a && load8(out+n)==0x5a;
}

fn test_argon2id(buf) {
    // RFC 9106 section 5.3, both the pre-hashing digest and final tag.
    let out=buf+129;
    let p=buf+272;
    let s=p+256;
    let k=s+64;
    let ad=k+8;
    cr_fill(p,1,32);
    cr_fill(s,2,16);
    cr_fill(k,3,8);
    cr_fill(ad,4,12);
    cr_argon2_initial(buf+640,p,32,s,16,k,8,ad,12,32,3,4,32,out);
    if crypto_unhex("2889de487eb42ae500c0007ed9252f1069eadec40d5765b485de6dc2437a67b8546a2f0acc1a0882db8fcf74714b472e94df421a5da1112ffa11434370a1e997",128,buf,64)!=64 {return 1;}
    if !crypto_equal(out,buf,64) {return 2;}
    if !crypto_argon2id_ext(p,32,s,16,k,8,ad,12,32,3,4,out,32) {return 3;}
    if crypto_unhex("0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659",64,buf,32)!=32 {return 4;}
    if !crypto_equal(out,buf,32) {return 5;}
    let i=0;
    while i<32 {
        if load8(p+i)!=1 || (i<16 && load8(s+i)!=2) {return 17;}
        if (i<8 && load8(k+i)!=3) || (i<12 && load8(ad+i)!=4) {return 17;}
        i=i+1;
    }

    // Independent libargon2 v1.3 results. Include minimum memory and tag,
    // embedded zeros, non-power-of-two lanes, and unrounded memory costs.
    if !check_argon2id(buf,"password",8,"somesalt",8,8,1,1,32,"f137f8e186a403a679ccd0606e5ab5dcdafe43c1640855ac8c6e33e9bd63eeb3") {return 6;}
    if !check_argon2id(buf,0,0,"12345678",8,8,2,1,4,"7ba67c26") {return 7;}
    if !check_argon2id(buf,"password",8,"somesalt",8,32,3,4,32,"bb0cc80a3e671149526915418c6eefe761bb19d5d2d567a017703e0cea6ab05c") {return 8;}
    if !check_argon2id(buf,"pa\0ss",5,"\0abc\0def",8,37,2,3,17,"6c9c2f409189c010d11eca72dddeaac2fd") {return 9;}

    // H' changes its output schedule at lengths 65 and 97.
    if !check_argon2id(buf,"password",8,"somesalt",8,32,2,2,64,"fbed49c49d17a4860c6fd211beced1fa6de48eb5357143955a751dfde2fdb7eaef390f6eb57722f2f2abeaf1ff232b28847b99ea2210120d27d445aeb0f04596") {return 10;}
    if !check_argon2id(buf,"password",8,"somesalt",8,33,2,2,65,"2ef78aa5c4f065404c5de87187ddeb22307e48278c47799a3973f1f8e9d788e97ac480fe41af5a8ba892b171394cd31c6b273200e930934b6511a16cca39c9c866") {return 11;}
    if !check_argon2id(buf,"password",8,"somesalt",8,35,1,3,96,"13a86c2a47834d7121dd92dfea4b90d0c922b9fe98443d9a0849767fc0a2ee80c81c3518aca379b4e19455dbb65095762eb9b9bc087f686a40d38b9d62adc02d917d39c7020ea125d25567bd620b88197fa039ef5dfbfc232f5facbb2df635a8") {return 12;}
    if !check_argon2id(buf,"password",8,"somesalt",8,1024,3,1,97,"a9b44cde150db97f31123649105081ca4f902590aa347c0d5da026ffbc9bf4d84d5646b70833e7e22a8879a2c82d4b290830c788f9de58491c1a2f82a0890a7e03d930b8fb91457e623d0a0bac75c5545315260d4693459f7b4cee5ea61fa268ed") {return 13;}

    // 129 blocks per segment forces the second address page. Both the
    // password and H0 input cross BLAKE2b's 128-byte block boundary.
    i=0;
    while i<256 {store8(p+i,i);i=i+1;}
    cr_copy(s,p,64);
    if !check_argon2id(buf,p,256,s,64,1548,2,3,32,"8b1da9489f8795290346d0997d79467b267350e323dc9b804e9e55746169787d") {return 14;}
    i=0;
    while i<256 {if load8(p+i)!=i {return 15;}i=i+1;}
    if !crypto_equal(p,s,64) {return 16;}

    // Both lane/pass limits at minimum memory, then the second recommended
    // parameter set in RFC 9106 section 7.4 (64 MiB, t=3, p=4).
    if !check_argon2id(buf,"password",8,"0123456789abcdef",16,512,16,64,32,"73f3517fd8e8325fe0aa428032714c4328e850b3607bdcf2ee0af78dc2aedc16") {return 18;}
    if !check_argon2id(buf,"password",8,"0123456789abcdef",16,65536,3,4,32,"b8a64b68dea6b88ca8c8862be706aac37cbecda0db7bd68b48f8fa2e7feb6f3e") {return 19;}
    return 0;
}

fn reject_argon2id(buf) {
    let out=buf+32;
    let p=buf+128;
    let s=buf+192;
    cr_fill(buf,0x5a,256);
    if crypto_argon2id(p,8,s,8,15,1,2,out,32) {return 20;}
    if crypto_argon2id(p,8,s,8,8,0,1,out,32) {return 21;}
    if crypto_argon2id(p,8,s,8,8,1,0,out,32) {return 22;}
    if crypto_argon2id(p,8,s,7,8,1,1,out,32) {return 23;}
    if crypto_argon2id(p,8,s,8,8,1,1,out,3) {return 24;}
    if crypto_argon2id(p,-1,s,8,8,1,1,out,32) {return 25;}
    if crypto_argon2id(0,8,s,8,8,1,1,out,32) {return 26;}
    if crypto_argon2id(p,8,0,8,8,1,1,out,32) {return 27;}
    if crypto_argon2id(p,8,s,8,8,1,1,0,32) {return 28;}
    if crypto_argon2id(p,8,s,8,8,1,1,p+7,32) {return 29;}
    if crypto_argon2id(p,8,s,8,8,1,1,s-31,32) {return 30;}
    if crypto_argon2id_ext(p,8,s,8,out,1,0,0,8,1,1,out,32) {return 31;}
    if crypto_argon2id_ext(p,8,s,8,0,0,out+31,1,8,1,1,out,32) {return 32;}
    if crypto_argon2id_ext(p,8,s,8,0,1,0,0,8,1,1,out,32) {return 33;}
    if crypto_argon2id_ext(p,8,s,8,0,0,0,-1,8,1,1,out,32) {return 34;}
    if crypto_argon2id(0x7ffffffffffffffc,8,s,8,8,1,1,out,32) {return 35;}
    if crypto_argon2id(p,8,s,8,8,1,1,0x7ffffffffffffffc,32) {return 36;}
    if crypto_argon2id(p,1048577,s,8,8,1,1,out,32) {return 37;}
    if crypto_argon2id(p,8,s,8,262145,1,1,out,32) {return 38;}
    if crypto_argon2id(p,8,s,8,262144,5,1,out,32) {return 39;}
    if crypto_argon2id(p,8,s,8,8,17,1,out,32) {return 40;}
    if crypto_argon2id(p,8,s,8,520,1,65,out,32) {return 41;}
    if crypto_argon2id(p,8,s,8,8,1,1,out,65537) {return 42;}
    if !cr_argon2_costs(262144,4,64,65536) || !cr_argon2_costs(65536,16,1,4) {return 43;}
    let i=0;
    while i<256 {if load8(buf+i)!=0x5a {return 44;}i=i+1;}
    return 0;
}

fn main() {
    let buf=cr_alloc(1024);
    if !buf {return 100;}
    let rc=test_argon2id(buf);
    if rc==0 {rc=reject_argon2id(buf);}
    cr_free(buf,1024);
    return rc;
}
