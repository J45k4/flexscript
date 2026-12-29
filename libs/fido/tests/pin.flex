// Offline CTAP 2.1 vectors. The reference generator in tests/fido uses
// Python cryptography for ECDH, HKDF and AES and hashlib/hmac for the MACs.
import "../pin.flex";

fn fpt_check(ok,message) {
    if !ok {
        syscall(1,2,message,fc_strlen(message,255),0,0,0);
        syscall(60,1,0,0,0,0,0);
    }
    return 0;
}
fn fpt_hex(dst,n,text) {
    fpt_check(fc_strlen(text,256)==2*n && crypto_unhex(text,2*n,dst,n)==n,"PIN fixture hex\n");
    return dst;
}
fn fpt_match(actual,n,text,tmp) {return crypto_equal(actual,fpt_hex(tmp,n,text),n);}

// SP 800-38A F.2.6, the first two blocks of CBC-AES256.Decrypt.
fn fpt_cbc(p) {
    let key=p;let rk=key+32;let wire=rk+240;let token=wire+49;let tmp=token+33;
    fpt_hex(key,32,"603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4");
    fpt_hex(wire,48,"000102030405060708090a0b0c0d0e0ff58c4c04d6e5f1ba779eabfb5f7bfbd69cfc4e967edb808d679f777bc6702c7d");
    cr_fill(token-1,165,34);
    cr_aes_expand(rk,key,32);
    fpt_check(fpin_open_token(2,rk,wire,48,token)==32 && load8(token-1)==165 && load8(token+32)==165
        && fpt_match(token,32,"6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51",tmp),
        "PIN NIST AES-256-CBC\n");
    // Every S-box value in every lane, with differing neighboring bytes.
    let i=0;
    while i<256 {
        let j=0;let x=0;
        while j<8 {x=x|(((i+37*j)&255)<<(8*j));j=j+1;}
        fpt_check(fpin_inv_sub(cr_aes_sub(x))==x && fpin_inv_mix(cr_aes_mix(x))==x,"PIN AES inverse\n");
        i=i+1;
    }
    return 0;
}

fn fpt_token(p,protocol,rk,client_hash,n,hex,expected) {
    let wire=p+24;let reply=wire+48;let out=reply+65;let scratch=out+33;let tmp=scratch+64;
    fc_writer(p,reply,64);
    fc_map(p,1);fc_int(p,2);fc_bytes(p,fpt_hex(wire,n,hex),n);
    fpt_check(fc_canonical(reply,fc_size(p)),"PIN token response\n");
    cr_fill(out-1,90,34);
    fpt_check(fpin_finish(protocol,rk,reply,reply+fc_size(p),client_hash,out,scratch)==protocol
        && fpt_match(out,32,expected,tmp) && load8(out-1)==90 && load8(out+32)==90,"PIN auth parameter\n");
    // The test token is an increasing sequence starting at 80 hex.
    let i=0;
    while i<n-16*(protocol-1) {
        fpt_check(load8(scratch+i)==128+i,"PIN decrypted token\n");
        i=i+1;
    }
    return 0;
}

// For every malformed token size the implementation must reject before
// reading any key or token material, and leave the destination untouched.
fn fpt_reject_tokens(p) {
    let reply=p;let out=p+64;let snapshot=p+96;
    cr_fill(out,173,64);
    let protocol=0;
    while protocol<=3 {
        let n= -1;
        while n<=65 {
            let valid=(protocol==1 && (n==16 || n==32)) || (protocol==2 && n==48);
            if !valid {
                fpt_check(!fpin_auth_param(protocol,0,0,n,0,out,0),"PIN wrong token length\n");
            }
            n=n+1;
        }
        protocol=protocol+1;
    }
    fpt_hex(reply,3,"a10270");
    cr_fill(reply+3,65,16);
    fpt_check(fc_canonical(reply,19) && !fpin_finish(1,0,reply,reply+19,0,out,0),"PIN text token\n");
    store8(reply+1,1);store8(reply+2,0x50);
    fpt_check(fc_canonical(reply,19) && !fpin_finish(1,0,reply,reply+19,0,out,0),"PIN missing token\n");
    store8(reply+1,2);
    fpt_check(!fpin_finish(1,0,reply,reply+18,0,out,0) && crypto_equal(out,snapshot,32),
        "PIN truncated token or modified output\n");
    return 0;
}

fn fpt_key_response(p,peer) {
    let parsed=p+128;
    fpt_hex(p,13,"a101a501020338182001215820");
    cr_copy(p+13,peer,32);
    fpt_hex(p+45,3,"225820");
    cr_copy(p+48,peer+32,32);
    fpt_check(fc_canonical(p,80) && fpin_read_key(p,p+80,parsed) && crypto_equal(peer,parsed,64),
        "PIN keyAgreement response\n");
    store8(p+4,3);
    fpt_check(!fpin_read_key(p,p+80,parsed),"PIN wrong kty\n");
    store8(p+4,2);store8(p+7,25);
    fpt_check(!fpin_read_key(p,p+80,parsed),"PIN wrong alg\n");
    store8(p+7,24);store8(p+9,2);
    fpt_check(!fpin_read_key(p,p+80,parsed),"PIN wrong curve\n");
    store8(p+9,1);store8(p+47,31);
    fpt_check(fc_canonical(p,79) && !fpin_read_key(p,p+79,parsed),"PIN short y\n");
    store8(p+47,32);store8(p+46,0x78);cr_fill(p+48,65,32);
    fpt_check(fc_canonical(p,80) && !fpin_read_key(p,p+80,parsed),"PIN text coordinate\n");
    store8(p+46,0x58);store8(p+2,0xa6);store8(p+80,0x23);store8(p+81,0);
    fpt_check(fc_canonical(p,82) && !fpin_read_key(p,p+82,parsed),"PIN extra COSE key field\n");
    // Structurally correct COSE with an off-curve (0,0). Never reach the
    // PIN hash encryption step or issue a token request for this key.
    store8(p+2,0xa5);cr_fill(p+13,0,32);cr_fill(p+48,0,32);
    let enc=p+512;
    cr_fill(enc,165,32);
    fpt_check(fpin_read_key(p,p+80,parsed) && !fpin_prepare(2,parsed,p+192,p+256,"1234",4,enc,p+544)
        && load8(enc)==165 && load8(enc+31)==165,"PIN bad P-256 point\n");
    return 0;
}

// Compare all 24 request bodies to the independent byte corpus. Exercise
// both command types under each protocol and the preference for v2.
fn fpt_requests(w,pub,enc1,enc2) {
    let start=w+24;let at=start;let mask=1;
    while mask<=7 {
        if mask!=4 {
            let permission=1;
            while permission<=2 {
                let protocol=fpin_protocol(mask);
                fc_writer(w,at,512);
                let n=fpin_key_request(w,protocol);
                fpt_check(n==5 && fc_canonical(at,n),"PIN getKeyAgreement\n");
                at=at+n;
                let enc=enc1;
                if protocol==2 {enc=enc2;}
                fc_writer(w,at,512);
                n=fpin_token_request(w,mask,permission,"example.org",pub,enc,16*protocol);
                fpt_check(n>0 && n<=134 && fc_canonical(at,n),"PIN token request\n");
                at=at+n;
                permission=permission+1;
            }
        }
        mask=mask+1;
    }
    fpt_check(at-start==1510 && crypto_sha256(start,1510,at)
        && fpt_match(at,32,"b27dd33f2e89bb9dfaa23b7e27ad330b53ae6659b743a2f2f150b2a57ee46777",at+32),
        "PIN request corpus\n");
    fc_writer(w,start,4);
    fpt_check(fpin_key_request(w,1)<0,"PIN short agreement writer\n");
    fc_writer(w,start,64);
    fpt_check(fpin_token_request(w,7,2,"example.org",pub,enc2,32)<0,"PIN short token writer\n");
    fc_writer(w,start,512);
    fpt_check(fpin_key_request(w,3)<0 && fpin_token_request(w,7,2,"example.org",pub,enc1,16)<0
        && fpin_token_request(w,5,3,"example.org",pub,enc1,16)<0 && fc_size(w)==0,"PIN bad requests\n");
    return 0;
}

fn fpt_vectors(p) {
    let scalar=p;let client_hash=p+32;let peer=p+64;let pub=p+128;
    let z=p+192;let key=p+224;let rk=p+256;let hash=p+496;
    let enc1=p+528;let enc2=p+544;let tmp=p+576;let work=p+640;
    let i=0;
    while i<32 {
        store8(scalar+i,i+1);store8(client_hash+i,i);
        i=i+1;
    }
    fpt_hex(peer,64,"21e184d5162d8a4d59f7d99fa819f84f0b6b162339ec1859c78f77362e37c28ff9289adbfe3f2a462e1043cd661a56bc7ded65a454b1c9e3f88bc47e2d1e8bf1");
    fpt_check(crypto_p256_public(scalar,pub) && crypto_p256(scalar,peer,z)
        && fpt_match(z,32,"05bb1941beb312e60eb1a8e2372db6fc0e2ea985e71238f521643ae32bbf3c86",tmp),"PIN ECDH\n");
    fpt_check(fpin_valid_pin("密碼á7",9) && crypto_sha256("密碼á7",9,hash),"PIN UTF-8 bytes\n");
    fpt_check(fpin_aes_key(1,z,key)
        && fpt_match(key,32,"97ffbcc970af56b316a7e2b8055f3f405ee09009146fed64cb61dec2777cfd3f",tmp),"PIN v1 KDF\n");
    cr_aes_expand(rk,key,32);
    store8(enc1+16,77);
    fpt_check(fpin_seal_hash(1,rk,hash,enc1)==16 && load8(enc1+16)==77
        && fpt_match(enc1,16,"d59f62ad3bd8aadeb96238814442be59",tmp),"PIN v1 pinHashEnc\n");
    fpt_token(work,1,rk,client_hash,16,"181046141b452fb06ebcac07c204c573",
        "99f9f371428a14b5b9cf2d226331567d00000000000000000000000000000000");
    fpt_token(work,1,rk,client_hash,32,"181046141b452fb06ebcac07c204c573f46a0124f40ebd7212f555cc080a8dae",
        "377cecd4e2dd0d5415a841e899b7eea500000000000000000000000000000000");
    fpt_check(fpin_aes_key(2,z,key)
        && fpt_match(key,32,"6aa300cdd1ec8fc267cd711d953dda47cf489a79f7d5803574086def3db5a772",tmp),"PIN v2 KDF\n");
    cr_aes_expand(rk,key,32);
    cr_copy16(enc2,client_hash);
    fpt_check(fpin_seal_hash(2,rk,hash,enc2)==32
        && fpt_match(enc2,32,"000102030405060708090a0b0c0d0e0f1847f5360a212c24ca00b31d017f5e0a",tmp),"PIN v2 pinHashEnc\n");
    fpt_token(work,2,rk,client_hash,48,"a0a1a2a3a4a5a6a7a8a9aaabacadaeafa4187d11a0c56e728043b42ebdff20bed1bc51e976cb82cd84fc8068a5ccc754",
        "377cecd4e2dd0d5415a841e899b7eea582b2377723459c88a52b482d96aa9254");
    fpt_key_response(work,peer);
    return fpt_requests(work,pub,enc1,enc2);
}

fn fpt_inputs(p) {
    let pin=p;let rp=p+128;let hash=p+416;let out=p+448;
    cr_fill(pin,49,64);cr_fill(rp,97,256);store8(rp+256,0);
    fpt_check(fpin_valid_pin(pin,4) && fpin_valid_pin(pin,63) && !fpin_valid_pin(pin,64)
        && !fpin_valid_pin(pin,3) && !fpin_valid_pin(pin,-1) && !fpin_valid_pin(0,4)
        && !fpin_valid_pin(0x7ffffffffffffffd,4),"PIN byte count\n");
    store8(pin+4,0);
    fpt_check(!fpin_valid_pin(pin,5) && fpin_valid_pin(pin,6),"PIN explicit length and trailing NUL\n");
    fpt_check(!fpin_valid_pin("密碼7",7) && !fpin_valid_pin("123密",5) && fpin_valid_pin("123密",6),
        "PIN truncated UTF-8 or insufficient code points\n");
    fpt_hex(pin,5,"313233c080");
    fpt_check(!fpin_valid_pin(pin,5),"PIN overlong UTF-8\n");
    cr_copy(pin,"1234",4);
    fpt_check(!fpin_inputs(rp,pin,4,1,hash,out) && !fpin_inputs("",pin,4,1,hash,out)
        && !fpin_inputs("bad rp",pin,4,1,hash,out),"PIN RP validation\n");
    store8(rp+255,0);
    fpt_check(fpin_inputs(rp,pin,4,1,hash,out) && fpin_inputs(rp,pin,4,2,hash,out)
        && !fpin_inputs(rp,pin,4,0,hash,out) && !fpin_inputs(rp,pin,4,3,hash,out)
        && !fpin_inputs(rp,pin,4,4,hash,out) && !fpin_inputs(rp,pin,4,-1,hash,out),"PIN permissions\n");
    fpt_check(!fpin_inputs(rp,pin,4,1,0,out) && !fpin_inputs(rp,pin,4,1,hash,0)
        && !fpin_inputs(rp,pin,4,1,hash,pin+3) && !fpin_inputs(rp,pin,4,1,hash,rp+255)
        && !fpin_inputs(rp,pin,4,1,hash,hash+31) && !fido_pin_auth(0,rp,pin,4,1,hash,out),
        "PIN caller buffers\n");
    return 0;
}

// Put each advertised span against a Linux PROT_NONE page. In particular,
// the implicit zero IV must never lead to a read past a single v1 block.
fn fpt_guard_pages(p) {
    let input=p+4096;let output=input+8192;let rk=output+8192-240;
    let i=0;
    while i<3 {
        fpt_check(syscall(10,input+i*8192,4096,0,0,0,0)==0,"PIN guard setup\n");
        i=i+1;
    }
    cr_fill(input-64,49,64);
    i=0;
    while i<=64 {
        fpt_check(fpin_valid_pin(input-i,i)==(i>=4 && i<64),"PIN bounded read\n");
        i=i+1;
    }
    cr_aes_expand(rk,input-32,32);
    cr_fill(output-32,0,32);
    fpt_check(fpin_seal_hash(1,rk,input-16,output-16)==16
        && fpin_seal_hash(2,rk,input-16,output-32)==32,"PIN bounded encryption\n");
    fpt_check(fpin_open_token(1,rk,input-16,16,output-16)==16
        && fpin_open_token(1,rk,input-32,32,output-32)==32
        && fpin_open_token(2,rk,input-48,48,output-32)==32,"PIN bounded decryption\n");
    i=0;
    while i<3 {
        fpt_check(syscall(10,input+i*8192,4096,3,0,0,0)==0,"PIN guard restore\n");
        i=i+1;
    }
    return 0;
}

fn main() {
    let p=cr_alloc(24576);
    if !p {return 1;}
    fpt_cbc(p+1);
    fpt_vectors(p+1);
    fpt_reject_tokens(p+1);
    fpt_inputs(p+1);
    fpt_guard_pages(p);
    return cr_free(p,24576);
}
