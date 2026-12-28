// Standalone memory tests. The public throwaway CA is x509_test_root from
// crypto/tests/x509.flex in Base64. File and directory cases use trust.py.
import "../trust.flex";

fn tt_test_root() {
    return "MIIBfTCCAS+gAwIBAgIBATAFBgMrZXAwMzELMAkGA1UEBhMCRkkxEDAOBgNVBAoMB1Rlc3QgQ0ExEjAQBgNVBAMMCVRlc3QgUm9vdDAgFw0yNDAxMDEwMDAwMDBaGA8yMDU1MDEwMTAwMDAwMFowMzELMAkGA1UEBhMCRkkxEDAOBgNVBAoMB1Rlc3QgQ0ExEjAQBgNVBAMMCVRlc3QgUm9vdDAqMAUGAytlcAMhAJL/ffdwAxKzPKnoIrKnxPdEF9bX4KiFYVxQXARhLcrao2YwZDASBgNVHRMBAf8ECDAGAQH/AgEBMA4GA1UdDwEB/wQEAwIBBjAdBgNVHQ4EFgQUQxx57GtIw5yNOg4w63fRONbnRTowHwYDVR0jBBgwFoAUQxx57GtIw5yNOg4w63fRONbnRTowBQYDK2VwA0EALfj2evdX4ADxzXazUtDScn8smciuJQVIfTM+Fxn6+4ukKqqtDdclkc9Ihka1jNwJjqcf5l+FO74jz5858fGHAQ==";
}
fn tt_test_pem(p) {
    cr_copy(p,"# CA\r\n\t -----BEGIN CERTIFICATE----- \n\r\n",39);
    cr_copy(p+39,tt_test_root(),65);
    cr_copy(p+104," \t\r\n",4);
    cr_copy(p+108,tt_test_root()+65,451);
    cr_copy(p+559,"\n-----END CERTIFICATE-----",26);
    return 585;
}
fn tt_test_entry(t,i,ref) {
    let data=tls_trust_data(t,i);
    return data && data!=ref && tls_trust_size(t,i)==385 && crypto_equal(data,ref,385);
}
fn tt_test_empty(t,i) {return !tls_trust_data(t,i) && !tls_trust_size(t,i);}
fn tt_test_invalid() {
    if tls_trust_free(0) || tls_trust_count(0) || !tt_test_empty(0,0) {return 1;}
    if tls_trust_file(0) || tls_trust_file("") || tls_trust_der(0,128) || tls_trust_pem(0,16) {return 2;}
    if tls_trust_der(1,0) || tls_trust_pem(1,-1) || tls_trust_der(1,1048577)
        || tls_trust_pem(1,8388609) || tls_trust_der(0x7ffffffffffffff0,16)
        || tls_trust_pem(0x7ffffffffffffff0,16) {return 3;}
    if tls_trust_pem("# Empty\n",8) || tls_trust_pem("\r\n\t",3) || tls_trust_der("0\0",2) {return 4;}
    return 0;
}
fn tt_test_der(ref,p) {
    cr_copy(p,ref,385);
    let t=tls_trust_der(p,385);
    if !t {return 5;}
    let good=crypto_equal(p,ref,385);
    cr_fill(p,0,385);
    good=good && tls_trust_count(t)==1 && tt_test_entry(t,0,ref)
        && tt_test_empty(t,1) && tt_test_empty(t,-1)
        && tt_test_empty(t,0x7fffffffffffffff) && tt_test_empty(t,0x8000000000000000);
    if tls_trust_free(t) || !good {return 6;}
    cr_copy(p,ref,385);
    if tls_trust_der(p,384) || tls_trust_der(p,386) || tls_trust_pem(p,385) {return 7;}
    store8(p,49);
    if tls_trust_der(p,385) {return 8;}
    store8(p,48);store8(p+1,128); // indefinite
    if tls_trust_der(p,385) {return 9;}
    cr_copy(p,ref,385);store8(p+4,2); // first nested field must be a sequence
    if tls_trust_der(p,385) {return 10;}
    cr_copy(p,ref,385);store8(p+320,1); // nonzero unused signature bits
    if tls_trust_der(p,385) {return 11;}
    return 0;
}
fn tt_test_bundle(ref,p) {
    let n=tt_test_pem(p);
    store8(p+n,10);
    let total=n+1+tt_test_pem(p+n+1);
    let t=tls_trust_pem(p,total);
    if !t {return 12;}
    let good=crypto_equal(p,p+n+1,n) && crypto_equal(p+39,tt_test_root(),65);
    cr_fill(p,165,total);
    good=good && tls_trust_count(t)==2 && tt_test_entry(t,0,ref) && tt_test_entry(t,1,ref)
        && tt_test_empty(t,2) && tt_test_empty(t,-1);
    if tls_trust_free(t) || !good {return 13;}
    n=tt_test_pem(p);store8(p+n,10);tt_test_pem(p+n+1);
    // No prefix lacking a complete END line can publish an anchor.
    let i=0;
    while i<n {
        if tls_trust_pem(p,i) {return 14;}
        i=i+1;
    }
    if tls_trust_pem(p,total-1) || tls_trust_der(p,n) {return 15;}
    store8(p+total,0);
    if tls_trust_pem(p,total+1) {return 16;}
    store8(p+n+1+556,82); // Q -> R changes only the unused low bits
    if tls_trust_pem(p,total) {return 17;}
    store8(p+n+1+556,81);store8(p+39,42);
    if tls_trust_pem(p,total) {return 18;}
    store8(p+39,77);store8(p+2,0); // NUL in a comment
    if tls_trust_pem(p,total) {return 19;}
    return 0;
}
fn tt_test_names() {
    if !tt_select("cert.cRt",8,0) || !tt_select("cert.PEM",8,0) || !tt_select("c.Der",5,0)
        || !tt_select("f.cer",5,0) || !tt_select("fAa0B234.19",11,1) {return 20;}
    if tt_select("cert.pem",8,1) || tt_select("aaaaaaaa.r0",11,1) || tt_select("bad0000g.0",10,0)
        || tt_select("aaaaaaaa.",9,1) || tt_select(".hidden.pem",11,0) || tt_select("p.crt~",6,0) {return 21;}
    if tt_name("foo/bar",8) || tt_name("a",1) || tt_name("",1) || tt_name("a",2)!=1 {return 22;}
    return 0;
}
fn main() {
    let code=tt_test_invalid();
    if code {return code;}
    let ref=cr_alloc(385);let p=cr_alloc(1172);
    if !ref || !p || crypto_unbase64(tt_test_root(),516,ref,385)!=385 {code=23;}
    if !code {code=tt_test_der(ref,p);}
    if !code {code=tt_test_bundle(ref,p);}
    if !code {code=tt_test_names();}
    cr_free(ref,385);cr_free(p,1172);
    return code;
}
