// Public test material only. The Ed25519 seed is 32 zero bytes and the
// P-256 secret is one. Python cryptography generated both certificates
// and the exact signatures of the eight bytes "TLS\0test". The separate
// identity.py peer creates fresh RSA and curve keys for every run.
import "../identity.flex";

fn idt_cert(p,kind) {
    if kind==4 {
        return crypto_unbase64("MIHcMIGPoAMCAQICAQEwBQYDK2VwMBgxFjAUBgNVBAMMDWlkZW50aXR5LnRlc3QwHhcNMjAwMTAxMDAwMDAwWhcNMzAwMTAxMDAwMDAwWjAYMRYwFAYDVQQDDA1pZGVudGl0eS50ZXN0MCowBQYDK2VwAyEAO2onvM62pC1io6jQKm8Nc2UyFXcd4kOmOsBIoYtZ2ikwBQYDK2VwA0EAKXqXVsJef7sYcBMaFb3XPN7xuSHuplsEAL3fpnEqdkqzIPhxpwwGCCBHZIC3JoQXhBApwg1qgdq2xC3nhwwVDw==",300,p,512);
    }
    return crypto_unbase64("MIIBCzCBvqADAgECAgEBMAUGAytlcDAYMRYwFAYDVQQDDA1pZGVudGl0eS50ZXN0MB4XDTIwMDEwMTAwMDAwMFoXDTMwMDEwMTAwMDAwMFowGDEWMBQGA1UEAwwNaWRlbnRpdHkudGVzdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABGsX0fLhLEJH+Lzm5WOkQPJ3A32BLeszoPShOUXYmMKWT+NC4v4af5uO5+tKfA+eFivOM1drMV7Oy7ZAaDe/UfUwBQYDK2VwA0EAD6HSmFxckqH5Rb7u6z1iyVGpegiKNQj6Y0fgrJYLkxy9CKpzABDN8tK4ZjwxsMxK8FeO+mTP0j6QIx29SDatAA==",364,p,512);
}
fn idt_expected(p,kind) {
    if kind==4 {
        return crypto_unhex("bdbb5e528c50c4117500ae523a6406185a60b16a014ed72fe4fddec871695a80e21f92a2f83b0edfd9f42b3955ba9b68c23469ed84b17a6b7f02865e9cb29b0d",128,p,72);
    }
    return crypto_unhex("3044022036842e6371f1a10c96df752dbfaeed7d25b5d08b3689902f4b22cb55a0cda0a50220253bd8adebfafae65023e60bfbb298f92bac11b9ca314330adb17231466d246d",140,p,72);
}
fn idt_key(p,kind) {
    if kind==4 {
        cr_store64be(p,0x302e020100300506);cr_store64be(p+8,0x032b657004220420);
        crypto_wipe(p+16,32);
        return 48;
    }
    // Standalone SEC1 with namedCurve and no optional public point.
    cr_store64be(p,0x3031020101042000);crypto_wipe(p+7,32);store8(p+38,1);
    cr_store32be(p+39,0xa00a0608);cr_store64be(p+43,0x2a8648ce3d030107);
    return 51;
}

fn idt_invalid() {
    if tls_identity_count(0) || tls_identity_chain(0) || tls_identity_kind(0) || tls_identity_free(0)
        || tls_identity_load(0,"x") || tls_identity_load("x",0) || tls_identity_sign(0,0x0401,0,0,1,1) {return 1;}
    if tls_identity_memory(0,1,1,1) || tls_identity_memory(1,1,0,1) || tls_identity_memory(1,0,1,1)
        || tls_identity_memory(1,1,1,-1) || tls_identity_memory(1,524289,1,1)
        || tls_identity_memory(1,1,1,65537) || tls_identity_memory(0x7ffffffffffffff0,16,1,1)
        || tls_identity_memory(1,1,0x7ffffffffffffff0,16) {return 2;}
    if tid_wire_size(1,262131)!=262144 || tid_wire_size(1,262132) || tid_wire_size(16,262057)
        || tid_wire_size(1,0) || tid_wire_size(1,0x7fffffffffffffff) {return 3;}
    if tid_minimum(1,0x0804,255) || tid_minimum(1,0x0804,1025) || tid_minimum(3,0x0503,0)
        || tid_minimum(5,0x0603,0) || tid_minimum(1,0x0809,256) || tid_minimum(1,0x0201,256) {return 4;}
    return 0;
}

fn idt_sign(id,kind,scheme,w) {
    let msg="TLS\0test";let sig=w+1;let expected=w+96;let guard=w+192;
    let sn=idt_expected(expected,kind);
    if (kind==2 && sn!=70) || (kind==4 && sn!=64) {return 5;}
    cr_fill(w,165,74);cr_fill(guard,165,74);
    let slot=tls_identity_chain(id);
    if tls_identity_sign(id,scheme,msg,8,sig,sn-1) || tls_identity_sign(id,scheme,0,8,sig,72)
        || tls_identity_sign(id,scheme,msg,-1,sig,72) || tls_identity_sign(id,scheme,msg,8,0,72)
        || tls_identity_sign(id,scheme,msg,8,sig,-1) || tls_identity_sign(id,scheme,sig,1,sig,72)
        || tls_identity_sign(id,scheme,msg,8,slot,72) || tls_identity_sign(id,scheme,msg,8,load64(slot),72)
        || tls_identity_sign(id,scheme,slot,1,sig,72) || tls_identity_sign(id,0x0804,msg,8,sig,72)
        || !crypto_equal(w,guard,74) {return 6;}
    // A corrupted private candidate must never reach the output.
    store8(expected+sn-1,load8(expected+sn-1)^1);
    if tid_publish(tid_public(id),scheme,msg,8,expected,sn,sig,72) || !crypto_equal(w,guard,74) {return 7;}
    store8(expected+sn-1,load8(expected+sn-1)^1);
    if tls_identity_sign(id,scheme,msg,8,sig,sn)!=sn || !crypto_equal(sig,expected,sn)
        || load8(w)!=165 || load8(sig+sn)!=165 {return 8;}
    let size=tls_identity_sign(id,scheme,0,0,sig,72);
    if !size || !tls_verify_signature(tid_public(id),scheme,0,0,sig,size) {return 9;}
    return 0;
}
fn idt_curve(w,kind,scheme) {
    let cert=w;let key=w+512;let ref=w+576;
    let cn=idt_cert(cert,kind);let kn=idt_key(key,kind);
    if cn<1 || idt_cert(ref,kind)!=cn {return 10;}
    if tls_identity_memory(cert,cn-1,key,kn) || tls_identity_memory(cert,cn,key,kn-1)
        || tls_identity_memory(cert,cn,key,kn+1) {return 11;}
    store8(key+kn-1,load8(key+kn-1)^1);
    if tls_identity_memory(cert,cn,key,kn) {return 12;}
    idt_key(key,kind);
    let id=tls_identity_memory(cert,cn,key,kn);
    if !id || tls_identity_count(id)!=1 || tls_identity_kind(id)!=kind || !crypto_equal(cert,ref,cn) {return 13;}
    crypto_wipe(cert,576);
    let chain=tls_identity_chain(id);
    if !chain || load64(chain+8)!=cn || !crypto_equal(load64(chain),ref,cn) {return 14;}
    let code=idt_sign(id,kind,scheme,w+1100);
    if tls_identity_free(id) {return 15;}
    return code;
}

// Cross-check all six encodings with the public decoder, including
// emLen=k-1 and an odd-bit-length modulus with a partial high byte.
fn idt_rsa(w) {
    let em=w+512;let i=0;
    while i<3 {
        let h=32+16*i;
        if !cr_rsa_hash(h,"message",7,w+8) || !tid_rsa_encode(em,256,255,0x0401+256*i,"message",7)
            || !cr_rsa_pkcs1(em,256,w+8,h) {return 16;}
        let first=1<<(3*i);
        if !tid_rsa_encode(em,257,first,0x0804+i,"message",7)
            || !cr_rsa_pss(w,em,257,first,h) {return 17;}
        i=i+1;
    }
    return 0;
}
fn main() {
    let code=idt_invalid();if code {return code;}
    let w=cr_alloc(2048);if !w {return 18;}
    code=idt_curve(w,4,0x0807);
    if !code {code=idt_curve(w,2,0x0403);}
    if !code {code=idt_rsa(w);}
    cr_free(w,2048);
    return code;
}
