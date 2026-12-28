// Offline comparison peer for p521.py. Stdin and stdout only.
import "../../libs/crypto/p521.flex";

fn p521_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!=-4 {return 0;}
    }
    return 1;
}

// Keep the three wire inputs in separate exact-size checked objects.
// The request is x||y||digest||r||s, the response two result bytes.
fn p521_request() {
    let pub=cr_alloc(132);let hash=cr_alloc(64);let sig=cr_alloc(132);let out=cr_alloc(2);
    if !pub || !hash || !sig || !out {return 1;}
    let rc=2;
    if p521_io(0,pub,132) && p521_io(0,hash,64) && p521_io(0,sig,132) {
        store8(out,crypto_p521_validate(pub));
        store8(out+1,crypto_p521_verify(pub,hash,sig));
        if p521_io(1,out,2) {rc=0;}
    }
    cr_free(pub,132);cr_free(hash,64);cr_free(sig,132);cr_free(out,2);
    return rc;
}

// Check every high half and the nine-bit leading digit before converting
// a field/order element to a 66-byte big-endian integer.
fn p521_result(dst,v) {
    let hi=load64(v+128);
    if hi<0 || hi>0x1ff {return 0;}
    store8(dst,hi>>8);store8(dst+1,hi);
    let i=0;
    while i<16 {
        let word=load64(v+8*i);
        if word<0 || word>0xffffffff {return 0;}
        cr_store32be(dst+62-i*4,word);
        i=i+1;
    }
    return 1;
}

// A big-endian count precedes records of selector || a || b.
// For each pair return sum, difference, Montgomery product, in-place
// square and conversion. Check both aliases of every product.
fn p521_arithmetic(p) {
    cp521_init(p);
    let a=p+2720;let b=a+136;let c=b+136;let d=c+136;
    let input=d+136;let out=input+133;
    if !p521_io(0,input,4) {return 3;}
    let n=cr_load32be(input);
    while n>0 {
        if !p521_io(0,input,133) || load8(input)>1 {return 4;}
        let m=p+1088*load8(input);
        cp521_unpack(a,input+1);
        cp521_unpack(b,input+67);
        if !cp521_less(a,m) || !cp521_less(b,m) {return 5;}
        cp521_add(c,a,b,m);
        if !p521_result(out,c) {return 6;}
        cp521_sub(c,a,b,m);
        if !p521_result(out+66,c) {return 7;}
        cp521_mul(c,a,b,m);
        if !p521_result(out+132,c) {return 8;}
        cr_copy(d,a,136);
        cp521_mul(d,d,b,m);
        if !cp521_equal(d,c) {return 9;}
        cr_copy(d,b,136);
        cp521_mul(d,a,d,m);
        if !cp521_equal(d,c) {return 10;}
        cp521_mul(a,a,a,m);
        if !p521_result(out+198,a) {return 11;}
        cp521_mul(b,b,m+136,m);
        if !p521_result(out+264,b) || !p521_io(1,out,330) {return 12;}
        n=n-1;
    }
    return 0;
}
fn main(argc,argv) {
    if argc==1 {return p521_request();}
    if argc!=2 {return 13;}
    let arg=load64(argv+8);let n=0;
    while load8(arg+n) {n=n+1;}
    if n!=12 || !crypto_equal(arg,"--arithmetic",12) {return 14;}
    let p=cr_alloc(3727);
    if !p {return 15;}
    let rc=p521_arithmetic(p);
    cr_free(p,3727);
    return rc;
}
