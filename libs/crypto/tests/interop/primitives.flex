// Test-only binary interface. One request on stdin contains six little-endian
// sizes followed by msg, key, salt and info. Emit raw results in a fixed order.
import "../../../crypto.flex";

fn ref_io(write,p,n) {
    while n>0 {
        let done=syscall(write,write,p,n,0,0,0);
        if done>0 {p=p+done;n=n-done;}
        else if done!=-4 {return 0;}
    }
    return 1;
}

fn ref_run(p) {
    if !ref_io(0,p,24) {return 1;}
    let n=cr_load32le(p);
    let kn=cr_load32le(p+4);
    let sn=cr_load32le(p+8);
    let inlen=cr_load32le(p+12);
    let size=cr_load32le(p+16);
    let rounds=cr_load32le(p+20);
    if n>8193 || kn>257 || sn>129 || inlen>129 || size>1024 || rounds<1 || rounds>32 {return 2;}
    if !ref_io(0,p,n+kn+sn+inlen) {return 3;}
    let key=p+n;
    let salt=key+kn;
    let info=salt+sn;
    let out=p+9001;
    if !crypto_sha256(p,n,out) || !ref_io(1,out,32) {return 4;}
    if !crypto_sha512(p,n,out) || !ref_io(1,out,64) {return 5;}
    if !crypto_sha3_224(p,n,out) || !ref_io(1,out,28) {return 6;}
    if !crypto_sha3_256(p,n,out) || !ref_io(1,out,32) {return 7;}
    if !crypto_sha3_384(p,n,out) || !ref_io(1,out,48) {return 8;}
    if !crypto_sha3_512(p,n,out) || !ref_io(1,out,64) {return 9;}
    if !crypto_shake128(p,n,out,size) || !ref_io(1,out,size) {return 10;}
    if !crypto_shake256(p,n,out,size) || !ref_io(1,out,size) {return 11;}
    let digest=1+(size&63);
    if !crypto_blake2b(p,n,out,digest) || !ref_io(1,out,digest) {return 12;}
    if !crypto_hmac_sha256(key,kn,p,n,out) || !ref_io(1,out,32) {return 13;}
    if !crypto_hmac_sha512(key,kn,p,n,out) || !ref_io(1,out,64) {return 14;}
    if !crypto_hkdf_sha256(salt,sn,key,kn,info,inlen,out,size) || !ref_io(1,out,size) {return 15;}
    if !crypto_hkdf_sha512(salt,sn,key,kn,info,inlen,out,size) || !ref_io(1,out,size) {return 16;}
    let dk=size;
    if !dk {dk=1;}
    if !crypto_pbkdf2_sha256(key,kn,salt,sn,rounds,out,dk) || !ref_io(1,out,dk) {return 17;}
    if !crypto_pbkdf2_sha512(key,kn,salt,sn,rounds,out,dk) || !ref_io(1,out,dk) {return 18;}
    if crypto_hex(p,n,out,16386)!=2*n || !ref_io(1,out,2*n) {return 19;}
    let m=crypto_base64(p,n,out,16386);
    if m<0 || !ref_io(1,out,m) {return 20;}
    return 0;
}
fn main() {
    let p=cr_alloc(25600);
    if !p {return 21;}
    let code=ref_run(p+1);
    cr_free(p,25600);
    return code;
}
