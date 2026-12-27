// The hardware product is outside the source verifier. Exercise every pair
// of one-bit operands, then compare complete blocks to the portable GHASH.
import "../aes-x86.flex";
import "../sha3.flex";

fn ght_product(op,w) {
    let a=w+240;
    let b=w+272;
    let i=0;
    while i<128 {
        let j=0;
        while j<128 {
            cr_fill(a,0,16);
            cr_fill(b,0,32);
            store8(a+(i>>3),1<<(i&7));
            store8(b+(j>>3),1<<(j&7));
            if native_call1(op,a)!=1 {return 1;}
            let degree=i+j;
            let k=0;
            while k<4 {
                let v=0;
                if k==(degree>>6) {v=1<<(degree&63);}
                if load64(b+8*k)!=v {return 2;}
                k=k+1;
            }
            if load8(a+(i>>3))!=1<<(i&7) || load64(a+16) || load64(a+24) {return 3;}
            j=j+1;
        }
        i=i+1;
    }
    return 0;
}

fn ght_blocks(op,w) {
    let reference=w+304;
    let input=reference+304;
    let i=0;
    while i<1024 {
        // Independent, repeatable 16-byte H, accumulator and input block.
        store64(input+48,i);
        if !crypto_shake128(input+48,8,input,48) {return 4;}
        store64(w+240,cr_gcm_reflect(load64(input)));
        store64(w+248,cr_gcm_reflect(load64(input+8)));
        store64(w+272,cr_gcm_reflect(load64(input+16)));
        store64(w+280,cr_gcm_reflect(load64(input+24)));
        store64(reference+240,cr_load64be(input));
        store64(reference+248,cr_load64be(input+8));
        store64(reference+272,cr_load64be(input+16));
        store64(reference+280,cr_load64be(input+24));
        cr_gcm_x86_block(op,w,input+32);
        cr_gcm_block(reference,input+32);
        cr_store64be(input,load64(reference+272));
        cr_store64be(input+8,load64(reference+280));
        if cr_gcm_reflect(load64(w+272))!=load64(input) ||
            cr_gcm_reflect(load64(w+280))!=load64(input+8) {return 5;}
        i=i+1;
    }
    return 0;
}

// Explicitly select AES-NI with the portable authenticator even on CPUs
// supporting both features. Cover seal, failed open and in-place open.
fn ght_aes_only(code,key) {
    cr_fill(key,0,128);
    let nonce=key+16;
    let msg=key+28;
    let cipher=key+44;
    let tag=key+60;
    let expected=key+76;
    if crypto_unhex("0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf",64,expected,32)!=32 {return 6;}
    let w=cr_aes_gcm_start(key,16,nonce,0,0,msg,16,cipher,tag);
    if !w || !cr_aes_gcm_hw(code,0,w,nonce,0,0,msg,16,cipher,tag,0) || !crypto_equal(cipher,expected,32) {return 7;}
    store8(tag,load8(tag)^1);
    w=cr_aes_gcm_start(key,16,nonce,0,0,cipher,16,cipher,tag);
    if !w || cr_aes_gcm_hw(code,0,w,nonce,0,0,cipher,16,cipher,tag,1) || !crypto_equal(cipher,expected,16) {return 8;}
    store8(tag,load8(tag)^1);
    w=cr_aes_gcm_start(key,16,nonce,0,0,cipher,16,cipher,tag);
    if !w || !cr_aes_gcm_hw(code,0,w,nonce,0,0,cipher,16,cipher,tag,1) || !crypto_equal(cipher,msg,16) {return 9;}
    return 0;
}

fn main() {
    let p=cr_alloc(1024);
    if !p {return 10;}
    let code=cr_aes_x86_acquire(10,p);
    if !code {return cr_free(p,1024);}
    let w=p+17;
    let err=0;
    if load64(p)&2 {
        err=ght_product(code+1024,w);
        if !err {err=ght_blocks(code+1024,w);}
        if !err {syscall(1,1,"PCLMULQDQ + GHASH passed\n",25,0,0,0);}
    }
    if !err {err=ght_aes_only(code,w);}
    cr_aes_x86_release(code);
    cr_free(p,1024);
    return err;
}
