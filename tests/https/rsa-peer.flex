// One binary request on stdin, one verdict byte on stdout. Mode zero
// calls the public verifier. Mode one tests RFC 8017 PSS encodings
// independently of RSA recovery, including non-byte-aligned key widths.
import "../../libs/crypto/rsa.flex";

fn trp_io(fd,p,n) {
    while n>0 {
        let done=syscall(fd,fd,p,n,0,0,0);
        if done>0 {p=p+done;n=n-done;}
        else if done!=-4 {return 0;}
    }
    return 1;
}

fn trp_request(w) {
    if !trp_io(0,w,24) {return 2;}
    let mode=cr_load32be(w);let e=cr_load32be(w+4);let scheme=cr_load32be(w+8);
    let mn=cr_load32be(w+12);let n=cr_load32be(w+16);let sn=cr_load32be(w+20);
    if mn>1025 || n>65536 || sn>1025 {return 3;}
    let m=w+512;let msg=m+mn;let sig=msg+n;
    if !trp_io(0,m,mn+n+sn) {return 4;}
    if !n {msg=0;}
    let ok=0;
    if !mode {
        ok=crypto_rsa_verify(m,mn,e,scheme,msg,n,sig,sn);
    } else {
        let h=cr_rsa_digest_size(scheme);
        if mode!=1 || !h || scheme<0x0804 || !crypto_rsa_public_valid(m,mn,e) ||
            sn!=mn || !cr_rsa_hash(h,msg,n,w+8) {return 5;}
        ok=cr_rsa_pss(w,sig,sn,load8(m),h);
    }
    store8(w,ok);
    if !trp_io(1,w,1) {return 6;}
    return 0;
}

fn main() {
    let size=512+1025+65536+1025;
    let w=cr_alloc(size);if !w {return 1;}
    let code=trp_request(w);
    cr_free(w,size);
    return code;
}
