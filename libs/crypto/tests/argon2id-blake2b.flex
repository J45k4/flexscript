import "../blake2b.flex";

// Test both the public hash and the incremental path used by Argon2.
fn check_b2b(buf,data,n,size,hex) {
    let expected=buf;
    let out=buf+65;
    let ctx=buf+136;
    if crypto_unhex(hex,2*size,expected,64)!=size {return 0;}
    cr_fill(out-1,0x5a,66);
    if !crypto_blake2b(data,n,out,size) || !crypto_equal(out,expected,size) {return 0;}
    if load8(out-1)!=0x5a || load8(out+size)!=0x5a {return 0;}
    cr_fill(out,0,size);
    cr_b2b_start(ctx,size);
    let i=0;
    while i<n {
        cr_b2b_update(ctx,data+i,1);
        i=i+1;
    }
    cr_b2b_update(ctx,0,0);
    cr_b2b_final(ctx,out);
    return crypto_equal(out,expected,size) && load8(out-1)==0x5a && load8(out+size)==0x5a;
}

fn test_b2b(buf) {
    // RFC 7693 Appendix A and unkeyed vectors checked against hashlib.blake2b.
    if !check_b2b(buf,"abc",3,64,"ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923") {return 1;}
    if !check_b2b(buf,0,0,64,"786a02f742015903c6c6fd852552d272912f4740e15847618a86e217f71f5419d25e1031afee585313896444934eb04b903a685b1448b755d56f701afe9be2ce") {return 2;}
    let data=buf+489;
    let i=0;
    while i<257 {store8(data+i,i);i=i+1;}
    if !check_b2b(buf,data,127,1,"86") {return 3;}
    if !check_b2b(buf,data,128,32,"c3582f71ebb2be66fa5dd750f80baae97554f3b015663c8be377cfcb2488c1d1") {return 4;}
    if !check_b2b(buf,data,129,48,"a95db6e5ccd191793ad20179bfd63e8c7aedf0cc1084549f73127e3fccc738b405ac2a93d692e76214320089121073e5") {return 5;}
    if !check_b2b(buf,data,255,63,"59f3360db97b9d55efe8b15f6cb38bbe9cbaa5a6bdd459b59ec6d9b7479ab7f5f9011f5e661d4967b9841044ef68860362c2477b9a43f1d5eea61521ffd97b") {return 6;}
    if !check_b2b(buf,data,256,64,"1ecc896f34d3f9cac484c73f75f6a5fb58ee6784be41b35f46067b9c65c63a6794d3d744112c653f73dd7deb6666204c5a9bfa5b46081fc10fdbe7884fa5cbf8") {return 7;}
    if !check_b2b(buf,data,257,32,"45f7f084c30bac7cbae2e1963bc6e6b0d8cb227a12927e97fb941d288fb1f9a3") {return 8;}
    if crypto_blake2b(data,1,data,1) || crypto_blake2b(data,2,data+1,32) {return 9;}
    if crypto_blake2b(data,1,data-1,2) || crypto_blake2b(data,-1,data,64) {return 10;}
    if crypto_blake2b(data,1,buf,0) || crypto_blake2b(data,1,buf,65) {return 11;}
    if crypto_blake2b(0,1,buf,64) || crypto_blake2b(data,2,0,64) {return 12;}
    if load8(data)!=0 || load8(data+1)!=1 {return 13;}
    return 0;
}

fn main() {
    let buf=cr_alloc(746);
    if !buf {return 100;}
    let rc=test_b2b(buf);
    cr_free(buf,746);
    return rc;
}
