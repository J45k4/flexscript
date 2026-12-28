// Binary interface for p384.py. The ordinary request is x||y||digest||r||s
// and the response holds the validation and verification results.
import "../../libs/crypto/p384.flex";

fn p384_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!=-4 {return 0;}
    }
    return 1;
}
fn p384_request(b) {
    let pub=b+3;
    if !p384_io(0,pub,240) {return 2;}
    store8(b,crypto_p384_validate(pub));
    store8(b+1,crypto_p384_verify(pub,pub+96,pub+144));
    return !p384_io(1,b,2);
}

// Check every high half before converting an internal result to bytes.
fn p384_result(dst,v) {
    let i=0;
    while i<12 {
        let word=load64(v+8*i);
        if word<0 || word>0xffffffff {return 0;}
        cr_store32be(dst+44-i*4,word);
        i=i+1;
    }
    return 1;
}

// Public field/order arithmetic only. A big-endian count precedes
// fixed 97-byte records containing the modulus selector and two operands.
fn p384_arithmetic(p) {
    cp384_init(p);
    let a=p+1920;let b=a+96;let c=b+96;let d=c+96;
    let input=d+96;let out=input+97;
    if !p384_io(0,input,4) {return 3;}
    let n=cr_load32be(input);
    while n>0 {
        if !p384_io(0,input,97) || load8(input)>1 {return 4;}
        let m=p+768*load8(input);
        cp384_unpack(a,input+1);
        cp384_unpack(b,input+49);
        cp384_add(c,a,b,m);
        if !p384_result(out,c) {return 5;}
        cp384_sub(c,a,b,m);
        if !p384_result(out+48,c) {return 6;}
        cp384_mul(c,a,b,m);
        if !p384_result(out+96,c) {return 7;}
        cr_copy(d,a,96);
        cp384_mul(d,d,b,m);
        if !cp384_equal(d,c) {return 8;}
        cr_copy(d,b,96);
        cp384_mul(d,a,d,m);
        if !cp384_equal(d,c) {return 9;}
        cp384_mul(a,a,a,m);
        if !p384_result(out+144,a) {return 10;}
        cp384_mul(b,b,m+96,m);
        if !p384_result(out+192,b) || !p384_io(1,out,240) {return 11;}
        n=n-1;
    }
    return 0;
}
fn main(argc,argv) {
    let p=cr_alloc(2641);
    if !p {return 12;}
    let rc=13;
    if argc==1 {rc=p384_request(p);}
    else if argc==2 {
        let arg=load64(argv+8);let n=0;
        while load8(arg+n) {n=n+1;}
        if n==12 && crypto_equal(arg,"--arithmetic",12) {rc=p384_arithmetic(p);}
    }
    cr_free(p,2641);
    return rc;
}
