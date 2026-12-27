import "../base64.flex";

fn test_b64(buf,text,n,encoded,m) {
    cr_fill(buf,170,64);
    if crypto_base64(text,n,buf,m)!=m || !crypto_equal(buf,encoded,m) || load8(buf+m)!=170 {return 0;}
    return crypto_unbase64(buf,m,buf,n)==n && crypto_equal(text,buf,n);
}
fn test_bad_b64(buf,text,n) {
    cr_fill(buf,170,64);
    return crypto_unbase64(text,n,buf,64)== -1 && load64(buf)==0xaaaaaaaaaaaaaaaa;
}
fn test_sensitive_buffers(p,q) {
    // Include unaligned tags, exact aliases, word boundaries and byte tails.
    let n=0;
    while n<=129 {
        cr_fill(p,0xab,n+2);
        cr_copy(q,p,n+2);
        if !crypto_equal(p+1,q+1,n) || !crypto_equal(p+1,p+1,n) {return 0;}
        let i=0;
        while i<n {
            store8(q+i+1,0x2b);
            if crypto_equal(p+1,q+1,n) {return 0;}
            store8(q+i+1,0xab);
            i=i+1;
        }
        if !crypto_wipe(q+1,n) || load8(q)!=0xab || load8(q+n+1)!=0xab {return 0;}
        i=0;
        while i<n {
            if load8(q+1+i)!=0 {return 0;}
            i=i+1;
        }
        n=n+1;
    }
    return 1;
}
fn main() {
    let buf=cr_alloc(4096);
    if !buf {return 1;}
    if !test_b64(buf,"",0,"",0) || !test_b64(buf,"f",1,"Zg==",4) {return 2;}
    if !test_b64(buf,"fo",2,"Zm8=",4) || !test_b64(buf,"foo",3,"Zm9v",4) {return 3;}
    if !test_b64(buf,"foob",4,"Zm9vYg==",8) || !test_b64(buf,"fooba",5,"Zm9vYmE=",8) {return 4;}
    if !test_b64(buf,"foobar",6,"Zm9vYmFy",8) {return 5;}
    if !test_bad_b64(buf,"Zg",2) || !test_bad_b64(buf,"Zh==",4) || !test_bad_b64(buf,"Zm9=",4) {return 6;}
    if !test_bad_b64(buf,"====",4) || !test_bad_b64(buf,"Z=g=",4) || !test_bad_b64(buf,"Zg==Zg==",8) {return 7;}
    if !test_bad_b64(buf,"Zm9vZm~v",8) || !test_bad_b64(buf,"Zm9 ",4) {return 8;}
    if crypto_base64("abc",3,buf,3)!= -1 || crypto_unbase64("Zm9v",4,buf,2)!= -1 {return 9;}
    if crypto_base64_size(-1)!= -1 || crypto_base64_size(0x5ffffffffffffffe)!= -1 {return 10;}
    if crypto_base64_size(0x5ffffffffffffffd)!=0x7ffffffffffffffc {return 11;}
    if crypto_hex("abc",3,buf,6)!=6 || !crypto_equal(buf,"616263",6) {return 12;}
    if crypto_unhex("0aFf00",6,buf,3)!=3 || load8(buf)!=10 || load8(buf+1)!=255 || load8(buf+2)!=0 {return 13;}
    if crypto_unhex("ee0z",4,buf,2)!= -1 || crypto_unhex("0",1,buf,1)!= -1 || load8(buf)!=10 {return 14;}
    if crypto_unhex("ab",2,buf,0)!= -1 || crypto_hex(buf,2,buf+1,4)!= -1 {return 15;}
    if crypto_hex(buf,0x4000000000000000,buf,12)!= -1 || cr_span(0x7fffffffffffffff,1) {return 16;}
    let i=0;
    while i<512 {store8(buf+i,i);i=i+1;}
    i=0;
    while i<=512 {
        let n=crypto_base64(buf,i,buf+512,1024);
        if n!=crypto_base64_size(i) || crypto_unbase64(buf+512,n,buf+1536,i)!=i {return 17;}
        if !crypto_equal(buf,buf+1536,i) {return 18;}
        if crypto_hex(buf,i,buf+512,1024)!=2*i || crypto_unhex(buf+512,2*i,buf+512,i)!=i {return 19;}
        if !crypto_equal(buf,buf+512,i) {return 20;}
        i=i+1;
    }
    if !crypto_equal(0,0,0) || crypto_equal(0,buf,1) || crypto_equal(buf,buf,-1) {return 21;}
    if crypto_wipe(0,1) || !crypto_wipe(0,0) || crypto_random(0,1) || !crypto_random(0,0) {return 22;}
    if !crypto_wipe(buf+1,510) || load8(buf+511)!=255 {return 23;}
    i=1;
    while i<511 {if load8(buf+i) {return 24;}i=i+1;}
    // Exercise both a full chunk and the short final request.
    let p=cr_alloc(262177);
    if !p || !crypto_random(p,262177) {return 25;}
    if crypto_equal(p,p+262144,33) {return 26;}
    cr_free(p,262177);
    if !test_sensitive_buffers(buf,buf+200) {return 27;}
    if cr_random_advance(3,-4)!=0 || cr_random_advance(3,1)!=1
        || cr_random_advance(3,3)!=3 || cr_random_advance(3,4)!= -1
        || cr_random_advance(3,0)!= -1 || cr_random_advance(3,-1)!= -1 {return 28;}
    return cr_free(buf,4096);
}
